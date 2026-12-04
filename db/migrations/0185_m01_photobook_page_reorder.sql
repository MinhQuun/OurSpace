CREATE OR REPLACE FUNCTION app_internal.read_photobook(p_session_hash text, p_book_id uuid)
RETURNS TABLE(
  id uuid,
  title text,description text,orientation text,status text,created_at timestamptz,
  updated_at timestamptz,version bigint,pages jsonb,can_edit boolean
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT b.id,
    CASE WHEN owner_or_editor.allowed THEN b.title ELSE publication.title END,
    CASE WHEN owner_or_editor.allowed THEN b.description ELSE publication.description END,
    CASE WHEN owner_or_editor.allowed THEN b.orientation ELSE publication.orientation END,
    CASE WHEN owner_or_editor.allowed THEN b.status ELSE 'published' END,
    CASE WHEN owner_or_editor.allowed THEN b.created_at ELSE publication.published_at END,
    CASE WHEN owner_or_editor.allowed THEN b.updated_at ELSE publication.published_at END,
    CASE WHEN owner_or_editor.allowed THEN b.version ELSE publication.publication_version END,
    CASE WHEN owner_or_editor.allowed THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id',p.id,'pageOrder',p.page_order,'title',p.title,'content',p.content,'version',p.version,
        'accessMode',p.access_mode,
        'canManage',r.owner_id=caller.actor OR p.access_mode='inherited' OR EXISTS (
          SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=p.id AND g.grantee_id=caller.actor AND g.role='editor'
            AND g.revoked_at IS NULL AND s.state='active'
        )
      ) ORDER BY p.page_order,p.id)
      FROM m01.pages p JOIN m10.resources r ON r.id=p.id
      WHERE p.book_id=b.id AND r.deleted_at IS NULL
        AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)
    ),'[]'::jsonb) ELSE coalesce((
      SELECT jsonb_agg(item.page ORDER BY item.ordinal)
      FROM jsonb_array_elements(publication.pages) WITH ORDINALITY AS item(page,ordinal)
      JOIN m01.pages p ON p.id=(item.page->>'id')::uuid
      WHERE p.book_id=b.id AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)
    ),'[]'::jsonb) END,
    coalesce(owner_or_editor.allowed,false)
  FROM m01.photobooks b
  JOIN m10.resources r ON r.id=b.id
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
  LEFT JOIN LATERAL (
    SELECT true AS allowed WHERE r.owner_id=caller.actor OR EXISTS (
      SELECT 1 FROM m10.resource_grants g WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
        AND g.role='editor' AND g.revoked_at IS NULL
    )
  ) owner_or_editor ON true
  LEFT JOIN m01.photobook_publications publication
    ON publication.id=b.published_publication_id AND publication.book_id=b.id
  WHERE b.id=p_book_id AND caller.actor IS NOT NULL AND r.deleted_at IS NULL
    AND app_internal.can_read_resource(p_session_hash,b.id)
    AND ((owner_or_editor.allowed AND b.status NOT IN ('archived','trashed')) OR
      (publication.id IS NOT NULL AND b.status<>'trashed' AND EXISTS (
        SELECT 1 FROM m10.resource_grants g WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
          AND g.role IN ('viewer','commenter') AND g.revoked_at IS NULL
      )));
$function$;

DROP FUNCTION app_internal.photobook_page_manager_state(text,uuid);
CREATE FUNCTION app_internal.photobook_page_manager_state(p_session_hash text,p_book_id uuid)
RETURNS TABLE(
  can_manage_pages boolean,
  can_manage_page_access boolean,
  page_access_modes jsonb,
  deleted_pages jsonb
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; can_manage boolean := false; owner_access boolean := false;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_book_id IS NULL THEN
    RETURN QUERY SELECT false,false,'[]'::jsonb,'[]'::jsonb; RETURN;
  END IF;
  SELECT EXISTS (
    SELECT 1 FROM m01.photobooks b JOIN m10.resources r ON r.id=b.id
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') AND r.deleted_at IS NULL AND r.owner_id=actor
  ) INTO owner_access;
  SELECT EXISTS (
    SELECT 1 FROM m01.photobooks b JOIN m10.resources r ON r.id=b.id
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') AND r.deleted_at IS NULL
      AND (r.owner_id=actor OR EXISTS (
        SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=b.id AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
      ))
  ) INTO can_manage;
  RETURN QUERY SELECT can_manage,owner_access,
    CASE WHEN can_manage THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id',p.id,'accessMode',p.access_mode) ORDER BY p.page_order,p.id)
      FROM m01.pages p JOIN m10.resources r ON r.id=p.id AND r.deleted_at IS NULL WHERE p.book_id=p_book_id
        AND (owner_access OR p.access_mode='inherited' OR EXISTS (
          SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=p.id AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
        ))
    ),'[]'::jsonb) ELSE '[]'::jsonb END,
    CASE WHEN can_manage THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id',p.id,'pageOrder',rec.original_page_order,'title',p.title,'version',p.version,'accessMode',p.access_mode)
        ORDER BY rec.deleted_at DESC,p.id)
      FROM m01.pages p JOIN m10.resources r ON r.id=p.id AND r.deleted_at IS NOT NULL
      JOIN m01.page_recoveries rec ON rec.page_id=p.id AND rec.restored_at IS NULL
      WHERE p.book_id=p_book_id AND (owner_access OR p.access_mode='inherited' OR EXISTS (
        SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=p.id AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
      ))
    ),'[]'::jsonb) ELSE '[]'::jsonb END;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.photobook_page_manager_state(text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.photobook_page_manager_state(text,uuid) TO ourspace_runtime;

CREATE FUNCTION app_internal.reorder_photobook_pages(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_expected_book_version bigint,
  p_pages jsonb
) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_owner uuid;
  current_book_version bigint;
  active_count bigint;
  manageable_count bigint;
  total_count bigint;
  maximum_order bigint;
  offset_order bigint;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  event_revision bigint;
  movable_slots jsonb;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_expected_book_version IS NULL
    OR p_expected_book_version<1 OR jsonb_typeof(p_pages)<>'array'
    OR jsonb_array_length(p_pages)<1 OR jsonb_array_length(p_pages)>1000
    OR EXISTS (
      SELECT 1 FROM jsonb_array_elements(p_pages) item
      WHERE jsonb_typeof(item)<>'object'
        OR (SELECT array_agg(key ORDER BY key) FROM jsonb_object_keys(item) key)<>ARRAY['id','version']::text[]
        OR item->>'id' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        OR item->>'version' !~ '^[1-9][0-9]*$'
    ) THEN
    RAISE EXCEPTION 'invalid photobook page order' USING ERRCODE='22023';
  END IF;

  IF (SELECT count(DISTINCT item->>'id') FROM jsonb_array_elements(p_pages) item)<>jsonb_array_length(p_pages) THEN
    RAISE EXCEPTION 'duplicate photobook page in order' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_expected_book_version,p_pages)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.reorder' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook page reorder command conflict' USING ERRCODE='22023';
    END IF;
    RETURN true;
  END IF;

  SELECT r.owner_id,b.version INTO book_owner,current_book_version
  FROM m01.photobooks b JOIN m10.resources r ON r.id=b.id
  WHERE b.id=p_book_id AND r.module='M01' AND r.kind='photobook'
    AND r.deleted_at IS NULL AND r.access_mode='standard'
    AND b.status NOT IN ('archived','trashed') AND app_internal.can_read_resource(p_session_hash,b.id)
    AND (r.owner_id=actor OR EXISTS (
      SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=b.id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
    ))
  FOR UPDATE OF b,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook page reorder denied' USING ERRCODE='42501'; END IF;
  IF current_book_version<>p_expected_book_version THEN
    RAISE EXCEPTION 'stale photobook version' USING ERRCODE='40001';
  END IF;

  PERFORM p.id FROM m01.pages p JOIN m10.resources r ON r.id=p.id
  WHERE p.book_id=p_book_id AND r.deleted_at IS NULL ORDER BY p.id FOR UPDATE OF p,r;
  SELECT count(*) INTO active_count FROM m01.pages p JOIN m10.resources r ON r.id=p.id
    WHERE p.book_id=p_book_id AND r.deleted_at IS NULL;
  SELECT count(*) INTO manageable_count FROM m01.pages p JOIN m10.resources r ON r.id=p.id
  WHERE p.book_id=p_book_id AND r.deleted_at IS NULL
    AND (book_owner=actor OR p.access_mode='inherited' OR EXISTS (
      SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p.id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
    ));
  IF manageable_count<>jsonb_array_length(p_pages) OR EXISTS (
    SELECT 1 FROM m01.pages p JOIN m10.resources r ON r.id=p.id
    WHERE p.book_id=p_book_id AND r.deleted_at IS NULL
      AND (book_owner=actor OR p.access_mode='inherited' OR EXISTS (
        SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=p.id AND g.grantee_id=actor AND g.role='editor'
          AND g.revoked_at IS NULL AND s.state='active'
      )) AND NOT EXISTS (
      SELECT 1 FROM jsonb_array_elements(p_pages) item WHERE (item->>'id')::uuid=p.id
        AND (item->>'version')::bigint=p.version
    )
  ) OR EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_pages) item
    WHERE NOT EXISTS (SELECT 1 FROM m01.pages p JOIN m10.resources r ON r.id=p.id
      WHERE p.id=(item->>'id')::uuid AND p.book_id=p_book_id AND r.deleted_at IS NULL
        AND p.version=(item->>'version')::bigint
        AND (book_owner=actor OR p.access_mode='inherited' OR EXISTS (
          SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=p.id AND g.grantee_id=actor AND g.role='editor'
            AND g.revoked_at IS NULL AND s.state='active'
        )))
  ) THEN
    RAISE EXCEPTION 'stale photobook page set' USING ERRCODE='40001';
  END IF;

  SELECT jsonb_agg(jsonb_build_object('position',p.page_order) ORDER BY p.page_order)
  INTO movable_slots FROM m01.pages p JOIN m10.resources r ON r.id=p.id
  WHERE p.book_id=p_book_id AND r.deleted_at IS NULL
    AND (book_owner=actor OR p.access_mode='inherited' OR EXISTS (
      SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p.id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
    ));

  SELECT count(*),coalesce(max(page_order),0) INTO total_count,maximum_order
  FROM m01.pages WHERE book_id=p_book_id;
  offset_order:=maximum_order+total_count+1;
  UPDATE m01.pages SET page_order=page_order+offset_order WHERE book_id=p_book_id;
  UPDATE m01.pages p SET page_order=p.page_order+offset_order
    FROM m10.resources r WHERE r.id=p.id AND p.book_id=p_book_id AND r.deleted_at IS NOT NULL;
  UPDATE m01.pages p SET page_order=p.page_order-offset_order
    FROM m10.resources r WHERE r.id=p.id AND p.book_id=p_book_id AND r.deleted_at IS NULL
      AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p_pages) item WHERE (item->>'id')::uuid=p.id);
  UPDATE m01.pages p SET page_order=ordered.position
    FROM (
      SELECT (requested.item->>'id')::uuid AS id,(slot.item->>'position')::bigint AS position
      FROM jsonb_array_elements(p_pages) WITH ORDINALITY AS requested(item,ordinality)
      JOIN jsonb_array_elements(movable_slots) WITH ORDINALITY AS slot(item,ordinality)
        ON requested.ordinality=slot.ordinality
    ) ordered
    WHERE p.id=ordered.id AND p.book_id=p_book_id;

  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1,
    status=CASE WHEN published_publication_id IS NOT NULL THEN 'draft' ELSE status END
    WHERE id=p_book_id RETURNING version INTO event_revision;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.reorder',fingerprint,p_book_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.reorder',p_book_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,event_revision,'photobook.pages.reordered');
  RETURN true;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.reorder_photobook_pages(text,uuid,uuid,bigint,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.reorder_photobook_pages(text,uuid,uuid,bigint,jsonb) TO ourspace_runtime;
