-- M01 PB-01 §5.3: authorized discovery metadata and an atomic private Book copy.
DROP FUNCTION app_internal.list_photobook_library(text);

CREATE FUNCTION app_internal.list_photobook_library(p_session_hash text)
RETURNS TABLE(
  id uuid,title text,description text,orientation text,status text,created_at timestamptz,
  updated_at timestamptz,version bigint,opening_page_id uuid,can_manage_lifecycle boolean,
  can_duplicate boolean,owner_display_name text,readable_page_count integer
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
    (SELECT (item.page->>'id')::uuid
       FROM jsonb_array_elements(CASE WHEN owner_or_editor.allowed THEN
         coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'pageOrder',p.page_order)
           ORDER BY p.page_order,p.id) FROM photobooks.pages p WHERE p.book_id=b.id
             AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)),'[]'::jsonb)
         ELSE publication.pages END) WITH ORDINALITY AS item(page,ordinal)
       WHERE EXISTS (SELECT 1 FROM photobooks.pages p WHERE p.id=(item.page->>'id')::uuid
         AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id))
       ORDER BY item.ordinal LIMIT 1),
    r.owner_id=caller.actor AND b.status IN ('draft','published','archived'),
    coalesce(owner_or_editor.allowed,false) AND b.status IN ('draft','published','archived'),
    coalesce(owner_profile.display_name,'Người dùng OurSpace'),
    CASE WHEN owner_or_editor.allowed THEN
      (SELECT count(*)::integer FROM photobooks.pages p WHERE p.book_id=b.id
        AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id))
    ELSE (SELECT count(*)::integer FROM jsonb_array_elements(publication.pages) item(page)
      WHERE EXISTS (SELECT 1 FROM photobooks.pages p WHERE p.id=(item.page->>'id')::uuid
        AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id))) END
  FROM photobooks.photobooks b JOIN account_platform.resources r ON r.id=b.id
  LEFT JOIN account_platform.profiles owner_profile ON owner_profile.user_id=r.owner_id
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
  LEFT JOIN LATERAL (
    SELECT true AS allowed WHERE r.owner_id=caller.actor OR EXISTS (
      SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=b.id AND g.grantee_id=caller.actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active')
  ) owner_or_editor ON true
  LEFT JOIN photobooks.photobook_publications publication
    ON publication.id=b.published_publication_id AND publication.book_id=b.id
  WHERE caller.actor IS NOT NULL AND r.deleted_at IS NULL
    AND app_internal.can_read_resource(p_session_hash,b.id)
    AND ((owner_or_editor.allowed AND b.status NOT IN ('archived','trashed')) OR
      (r.owner_id=caller.actor AND b.status='archived') OR
      (b.status<>'trashed' AND publication.id IS NOT NULL AND EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
          AND g.role IN ('viewer','commenter') AND g.revoked_at IS NULL AND s.state='active')))
  ORDER BY b.updated_at DESC,b.id DESC;
$function$;

CREATE FUNCTION app_internal.duplicate_photobook(
  p_session_hash text,p_command uuid,p_book_id uuid,p_expected_version bigint
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  v_actor uuid; v_session uuid; v_session_expiry timestamptz;
  v_source photobooks.photobooks%ROWTYPE; v_page photobooks.pages%ROWTYPE;
  v_prior app_internal.command_receipts%ROWTYPE; v_fingerprint text;
  v_book_id uuid; v_page_id uuid; v_element_id uuid; v_page_order bigint:=0;
  v_page_content jsonb; v_elements jsonb; v_item jsonb; v_media uuid; v_variant uuid;
  v_resource account_platform.resources%ROWTYPE; v_revision bigint;
BEGIN
  v_actor:=app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL OR p_command IS NULL OR p_book_id IS NULL
     OR p_expected_version IS NULL OR p_expected_version<1 THEN
    RAISE EXCEPTION 'invalid photobook duplicate' USING ERRCODE='22023';
  END IF;
  SELECT id,expires_at INTO v_session,v_session_expiry FROM account_platform.sessions
    WHERE token_hash=p_session_hash AND account_id=v_actor AND revoked_at IS NULL
      AND expires_at>clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook duplicate denied' USING ERRCODE='42501'; END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::text||':'||p_command::text,0));
  v_fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_expected_version)::text,'UTF8')),'hex');

  SELECT r.* INTO v_resource FROM account_platform.resources r
    JOIN photobooks.photobooks b ON b.id=r.id
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard' AND b.status<>'trashed'
      AND app_internal.can_read_resource(p_session_hash,r.id)
      AND (r.owner_id=v_actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=r.id AND g.grantee_id=v_actor AND g.role='editor'
          AND g.revoked_at IS NULL AND s.state='active'))
    FOR UPDATE OF r;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook duplicate denied' USING ERRCODE='42501'; END IF;

  SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id=v_actor AND command_id=p_command;
  IF FOUND THEN
    IF v_prior.module<>'M01' OR v_prior.action<>'photobook.duplicate'
       OR v_prior.request_hash<>v_fingerprint THEN
      RAISE EXCEPTION 'photobook duplicate command conflict' USING ERRCODE='22023';
    END IF;
    RETURN v_prior.result_ref;
  END IF;

  SELECT b.* INTO v_source FROM photobooks.photobooks b
    WHERE b.id=p_book_id AND b.status IN ('draft','published','archived') FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook duplicate denied' USING ERRCODE='42501'; END IF;
  IF v_source.version<>p_expected_version THEN
    RAISE EXCEPTION 'stale photobook version' USING ERRCODE='40001';
  END IF;
  IF v_session_expiry<=clock_timestamp() THEN
    RAISE EXCEPTION 'photobook duplicate session expired' USING ERRCODE='42501';
  END IF;

  v_book_id:=gen_random_uuid();
  INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
    VALUES(v_book_id,'M01','photobook',v_actor,'standard');
  INSERT INTO photobooks.photobooks(id,owner_id,title,description,orientation,status)
    VALUES(v_book_id,v_actor,left(v_source.title||' — bản sao',200),v_source.description,
      v_source.orientation,'draft');

  FOR v_page IN
    SELECT p.* FROM photobooks.pages p
    JOIN account_platform.resources pr ON pr.id=p.id
    WHERE p.book_id=p_book_id AND pr.deleted_at IS NULL AND pr.access_mode='standard'
      AND app_internal.can_read_photobook_page(p_session_hash,p_book_id,p.id)
    ORDER BY p.page_order,p.id FOR SHARE OF p,pr
  LOOP
    v_page_order:=v_page_order+1;
    v_elements:=coalesce(v_page.content->'elements','[]'::jsonb);
    IF jsonb_typeof(v_elements)<>'array' THEN
      RAISE EXCEPTION 'invalid photobook source content' USING ERRCODE='22023';
    END IF;
    v_page_content:=jsonb_set(v_page.content,'{elements}',
      coalesce((SELECT jsonb_agg(
        CASE WHEN jsonb_typeof(item.value)='object'
          THEN jsonb_set(item.value,'{id}',to_jsonb(gen_random_uuid()::text),true)
          ELSE item.value END ORDER BY item.ordinality)
        FROM jsonb_array_elements(v_elements) WITH ORDINALITY item(value,ordinality)),'[]'::jsonb),true);

    -- Lock and revalidate every referenced asset before any copy can commit.
    FOR v_item IN SELECT element FROM (
      SELECT element FROM jsonb_array_elements(v_elements) element
        WHERE element->>'type'='image'
      UNION ALL
      SELECT jsonb_build_object('type','background','mediaId',v_page.content#>>'{background,mediaId}')
        WHERE v_page.content#>>'{background,type}'='image'
    ) media_items(element)
    LOOP
      IF NOT coalesce(pg_input_is_valid(v_item->>'mediaId','uuid'),false) THEN
        RAISE EXCEPTION 'photobook source media denied' USING ERRCODE='42501';
      END IF;
      v_media:=(v_item->>'mediaId')::uuid;
      PERFORM 1 FROM account_platform.resources r
        JOIN media_library.media m ON m.id=r.id
        WHERE r.id=v_media AND r.module='M02' AND r.kind='media'
          AND r.deleted_at IS NULL AND r.access_mode='standard'
          AND app_internal.can_read_resource(p_session_hash,r.id) FOR SHARE OF r;
      IF NOT FOUND THEN RAISE EXCEPTION 'photobook source media denied' USING ERRCODE='42501'; END IF;
      IF nullif(v_item->>'variantId','') IS NOT NULL THEN
        IF NOT coalesce(pg_input_is_valid(v_item->>'variantId','uuid'),false) THEN
          RAISE EXCEPTION 'photobook source media denied' USING ERRCODE='42501';
        END IF;
        v_variant:=(v_item->>'variantId')::uuid;
        PERFORM 1 FROM media_library.media_variants variant
          WHERE variant.id=v_variant AND variant.media_id=v_media AND variant.state='ready' FOR SHARE;
        IF NOT FOUND THEN RAISE EXCEPTION 'photobook source media denied' USING ERRCODE='42501'; END IF;
      ELSE
        v_variant:=NULL;
      END IF;
    END LOOP;

    v_page_id:=gen_random_uuid();
    INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
      VALUES(v_page_id,'M01','page',v_actor,'standard');
    INSERT INTO photobooks.pages(id,book_id,owner_id,page_order,title,content,access_mode)
      VALUES(v_page_id,v_book_id,v_actor,v_page_order,v_page.title,v_page_content,'inherited');

    FOR v_item IN SELECT element FROM (
      SELECT element FROM jsonb_array_elements(v_page_content->'elements') element
        WHERE element->>'type'='image'
      UNION ALL
      SELECT jsonb_build_object('type','background','mediaId',v_page_content#>>'{background,mediaId}')
        WHERE v_page_content#>>'{background,type}'='image'
    ) media_items(element)
    LOOP
      v_media:=(v_item->>'mediaId')::uuid;
      v_variant:=CASE WHEN coalesce(pg_input_is_valid(v_item->>'variantId','uuid'),false)
        THEN (v_item->>'variantId')::uuid ELSE NULL END;
      IF v_item->>'type'='background' THEN
        v_element_id:=v_page_id;
      ELSE
        v_element_id:=(v_item->>'id')::uuid;
      END IF;
      PERFORM app_internal.register_media_usage_link(p_session_hash,gen_random_uuid(),v_media,
        v_variant,'M01',v_page_id,v_element_id,'photobook_page',true);
    END LOOP;
  END LOOP;

  UPDATE photobooks.photobooks SET updated_at=clock_timestamp(),version=version+1
    WHERE id=v_book_id RETURNING version INTO v_revision;
  UPDATE account_platform.resources SET version=version+1 WHERE id=v_book_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(v_actor,p_command,'M01','photobook.duplicate',v_fingerprint,v_book_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),v_actor,p_command,'M01','photobook.duplicate',v_book_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),v_actor,p_command,'M01',v_book_id,v_revision,'photobook.duplicated');
  RETURN v_book_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.list_photobook_library(text),
  app_internal.duplicate_photobook(text,uuid,uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.list_photobook_library(text),
  app_internal.duplicate_photobook(text,uuid,uuid,bigint) TO ourspace_runtime;
