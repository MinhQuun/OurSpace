-- A Diary snapshot must not place an M02 object on a Page readable by users
-- who do not currently have read access to that object.
CREATE FUNCTION app_internal.resource_actor_can_read(p_actor uuid,p_resource uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT EXISTS (
    SELECT 1 FROM m10.accounts a
    JOIN m10.resources r ON r.id=p_resource
    WHERE a.id=p_actor AND a.state='active'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
      AND (r.owner_id=p_actor OR EXISTS (
        SELECT 1 FROM m10.resource_grants g
        JOIN m10.couple_spaces s ON s.id=g.space_id
        LEFT JOIN m10.space_disconnects d ON d.space_id=s.id
        WHERE g.resource_id=r.id AND g.grantee_id=p_actor AND g.revoked_at IS NULL
          AND g.role IN ('viewer','commenter','editor')
          AND (s.state='active' OR (s.state IN ('disconnecting','frozen')
            AND d.processing_until>statement_timestamp()))
      ))
  )
$function$;
REVOKE ALL ON FUNCTION app_internal.resource_actor_can_read(uuid,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.media_actor_can_read(p_actor uuid,p_media_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT EXISTS (
    SELECT 1 FROM m02.media m JOIN m10.resources r ON r.id=m.id
    WHERE m.id=p_media_id AND r.module='M02' AND r.kind='media'
      AND app_internal.resource_actor_can_read(p_actor,r.id)
  )
$function$;
REVOKE ALL ON FUNCTION app_internal.media_actor_can_read(uuid,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.photobook_actor_can_read_page(
  p_actor uuid,p_book_id uuid,p_page_id uuid
)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT EXISTS (
    SELECT 1 FROM m01.pages p JOIN m01.photobooks b ON b.id=p.book_id
    JOIN m10.resources br ON br.id=b.id
    WHERE p.id=p_page_id AND p.book_id=p_book_id
      AND b.status NOT IN ('archived','trashed')
      AND app_internal.resource_actor_can_read(p_actor,b.id)
      AND (p.access_mode='inherited' OR
        app_internal.resource_actor_can_read(p_actor,p.id))
  )
$function$;
REVOKE ALL ON FUNCTION app_internal.photobook_actor_can_read_page(uuid,uuid,uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.create_diary_photobook_snapshot(
  p_session_hash text,
  p_command uuid,
  p_entry_id uuid,
  p_expected_entry_version bigint,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_media_usage_ids uuid[],
  p_confirm_shared_snapshot boolean
)
RETURNS TABLE(snapshot_id uuid,page_version bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  source_entry m01.diary_entries%ROWTYPE;
  book m01.photobooks%ROWTYPE;
  page m01.pages%ROWTYPE;
  book_resource m10.resources%ROWTYPE;
  page_resource m10.resources%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  new_snapshot_id uuid;
  new_page_version bigint;
  book_revision bigint;
  audience_resource uuid;
  audience_is_shared boolean;
  selected_link record;
  selected_count integer;
  next_elements jsonb;
  copied_text text;
  text_element_id uuid;
  image_element_id uuid;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_entry_id IS NULL
    OR p_expected_entry_version IS NULL OR p_expected_entry_version<1
    OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version<1
    OR p_media_usage_ids IS NULL OR cardinality(p_media_usage_ids)>30
    OR p_confirm_shared_snapshot IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid Diary snapshot request' USING ERRCODE='22023';
  END IF;
  IF cardinality(p_media_usage_ids)<>(SELECT count(DISTINCT media_id) FROM unnest(p_media_usage_ids) AS media(media_id)) THEN
    RAISE EXCEPTION 'duplicate Diary snapshot media' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_entry_id,p_expected_entry_version,p_book_id,p_page_id,p_expected_page_version,
    p_media_usage_ids,p_confirm_shared_snapshot
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'diary.snapshot.create' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'Diary snapshot command conflict' USING ERRCODE='22023';
    END IF;
    SELECT p.version INTO new_page_version FROM m01.pages p WHERE p.id=p_page_id;
    RETURN QUERY SELECT prior.result_ref,coalesce(new_page_version,p_expected_page_version+1);
    RETURN;
  END IF;

  SELECT e.* INTO source_entry
    FROM m01.diary_entries e JOIN m10.resources r ON r.id=e.id
    WHERE e.id=p_entry_id AND e.owner_id=actor AND r.owner_id=actor
      AND r.module='M01' AND r.kind='diary_entry' AND r.deleted_at IS NULL
      AND e.status NOT IN ('archived','trashed')
    FOR SHARE OF e,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'Diary snapshot source denied' USING ERRCODE='42501'; END IF;
  IF source_entry.version<>p_expected_entry_version THEN
    RAISE EXCEPTION 'Diary snapshot source version conflict' USING ERRCODE='40001';
  END IF;

  SELECT r.* INTO book_resource FROM m10.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Photobook edit denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO book FROM m01.photobooks b
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Photobook edit denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
      AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'Photobook edit denied' USING ERRCODE='42501'; END IF;

  SELECT r.* INTO page_resource FROM m10.resources r
    WHERE r.id=p_page_id AND r.module='M01' AND r.kind='page'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Photobook Page edit denied' USING ERRCODE='42501'; END IF;
  SELECT p.* INTO page FROM m01.pages p
    WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Photobook Page edit denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_page_id AND g.grantee_id=actor AND g.role='editor'
      AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'Photobook Page edit denied' USING ERRCODE='42501'; END IF;
  IF page.version<>p_expected_page_version THEN
    RAISE EXCEPTION 'Photobook Page version conflict' USING ERRCODE='40001';
  END IF;

  audience_resource:=CASE WHEN page.access_mode='private' THEN p_page_id ELSE p_book_id END;
  SELECT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=audience_resource AND g.role IN ('viewer','commenter','editor')
      AND g.revoked_at IS NULL AND s.state='active'
  ) INTO audience_is_shared;
  IF audience_is_shared AND p_confirm_shared_snapshot IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'shared snapshot confirmation required' USING ERRCODE='42501';
  END IF;

  IF cardinality(p_media_usage_ids)>0 AND EXISTS (
    SELECT 1 FROM unnest(p_media_usage_ids) AS selected(id)
    WHERE NOT EXISTS (
      SELECT 1 FROM app_internal.read_diary_media_usage_links(p_session_hash,p_entry_id) u
      WHERE u.id=selected.id
    )
  ) THEN RAISE EXCEPTION 'Diary snapshot media unavailable' USING ERRCODE='42501'; END IF;

  -- Evaluate the actual Page audience rather than assuming that the actor's
  -- access to both objects implies access for the other Page readers.
  IF cardinality(p_media_usage_ids)>0 AND EXISTS (
    SELECT 1
    FROM unnest(p_media_usage_ids) AS selected(id)
    JOIN app_internal.read_diary_media_usage_links(p_session_hash,p_entry_id) usage_link
      ON usage_link.id=selected.id
    JOIN m10.accounts reader ON reader.state='active'
    WHERE app_internal.photobook_actor_can_read_page(reader.id,p_book_id,p_page_id)
      AND NOT app_internal.media_actor_can_read(reader.id,usage_link.media_id)
  ) THEN
    RAISE EXCEPTION 'Diary snapshot media is not readable by every Page reader' USING ERRCODE='42501';
  END IF;

  next_elements:=coalesce(page.content->'elements','[]'::jsonb);
  IF jsonb_typeof(next_elements)<>'array' THEN
    RAISE EXCEPTION 'invalid Photobook Page content' USING ERRCODE='22023';
  END IF;
  copied_text:=source_entry.event_date::text||E'\n'||coalesce(source_entry.title,'')||E'\n\n'||source_entry.body;
  text_element_id:=gen_random_uuid();
  next_elements:=next_elements||jsonb_build_array(jsonb_build_object(
    'id',text_element_id,'type','text','text',copied_text
  ));

  SELECT count(*) INTO selected_count FROM unnest(p_media_usage_ids);
  FOR selected_link IN
    SELECT u.id,u.media_id,u.variant_id
    FROM app_internal.read_diary_media_usage_links(p_session_hash,p_entry_id) u
    WHERE u.id=ANY(p_media_usage_ids)
    ORDER BY u.id
  LOOP
    image_element_id:=gen_random_uuid();
    PERFORM app_internal.register_media_usage_link(
      p_session_hash,gen_random_uuid(),selected_link.media_id,selected_link.variant_id,
      'M01',p_page_id,image_element_id,'photobook_page',true
    );
    next_elements:=next_elements||jsonb_build_array(jsonb_build_object(
      'id',image_element_id,'type','image','mediaId',selected_link.media_id,
      'variantId',selected_link.variant_id
    ));
  END LOOP;
  IF selected_count<>cardinality(p_media_usage_ids) THEN
    RAISE EXCEPTION 'Diary snapshot media unavailable' USING ERRCODE='42501';
  END IF;

  UPDATE m01.pages SET content=jsonb_set(page.content,'{elements}',next_elements,true),
    updated_at=clock_timestamp(),version=version+1
    WHERE id=p_page_id RETURNING version INTO new_page_version;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1,
    status=CASE WHEN published_publication_id IS NOT NULL THEN 'draft' ELSE status END
    WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;

  new_snapshot_id:=gen_random_uuid();
  INSERT INTO m01.diary_snapshot_provenance(
    id,page_id,source_entry_id,source_title,source_event_date,source_version,snapshot_by
  ) VALUES (
    new_snapshot_id,p_page_id,p_entry_id,source_entry.title,source_entry.event_date,
    source_entry.version,actor
  );
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','diary.snapshot.create',fingerprint,new_snapshot_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','diary.snapshot.create',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.diary.snapshot.created');
  RETURN QUERY SELECT new_snapshot_id,new_page_version;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.create_diary_photobook_snapshot(text,uuid,uuid,bigint,uuid,uuid,bigint,uuid[],boolean) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.create_diary_photobook_snapshot(text,uuid,uuid,bigint,uuid,uuid,bigint,uuid[],boolean)
      TO ourspace_runtime;
  END IF;
END;
$runtime$;
