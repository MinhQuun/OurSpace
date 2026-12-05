CREATE OR REPLACE FUNCTION app_internal.can_write_media_usage_consumer(
  p_session_hash text,
  p_consumer_module text,
  p_consumer_resource_id uuid
)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT CASE
    WHEN p_consumer_module='M01' THEN EXISTS (
      SELECT 1
      FROM m01.pages p
      JOIN m01.photobooks b ON b.id=p.book_id
      JOIN m10.resources r ON r.id=b.id
      CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
      WHERE p.id=p_consumer_resource_id
        AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)
        AND (
          r.owner_id=caller.actor
          OR EXISTS (
            SELECT 1 FROM m10.resource_grants g
            JOIN m10.couple_spaces s ON s.id=g.space_id
            WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
              AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
          )
          OR (p.access_mode='private' AND EXISTS (
            SELECT 1 FROM m10.resource_grants g
            JOIN m10.couple_spaces s ON s.id=g.space_id
            WHERE g.resource_id=p.id AND g.grantee_id=caller.actor
              AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
          ))
        )
    )
    ELSE EXISTS (
      SELECT 1 FROM m10.resources r
      CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
      WHERE r.id=p_consumer_resource_id AND r.module=p_consumer_module
        AND r.deleted_at IS NULL AND r.access_mode='standard'
        AND app_internal.can_read_resource(p_session_hash,r.id)
        AND (
          r.owner_id=caller.actor
          OR EXISTS (
            SELECT 1 FROM m10.resource_grants g
            JOIN m10.couple_spaces s ON s.id=g.space_id
            WHERE g.resource_id=r.id AND g.grantee_id=caller.actor
              AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
          )
        )
    )
  END
$function$;

CREATE FUNCTION app_internal.revoke_media_usage_link_by_consumer(
  p_session_hash text,
  p_command_id uuid,
  p_usage_id uuid,
  p_consumer_module text,
  p_consumer_resource_id uuid,
  p_placement_id uuid,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  usage_row m02.media_usage_links%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command_id IS NULL OR p_usage_id IS NULL
    OR p_consumer_module NOT IN ('M01','M03','M04','M05','M08','M10')
    OR p_consumer_resource_id IS NULL OR p_placement_id IS NULL
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid consumer media usage unlink' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command_id::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_usage_id,p_consumer_module,p_consumer_resource_id,p_placement_id,p_confirmed
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command_id;
  IF FOUND THEN
    IF prior.module<>'M02' OR prior.action<>'media.usage.consumer.unlink'
      OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'consumer media usage unlink conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT u.* INTO usage_row FROM m02.media_usage_links u
    WHERE u.id=p_usage_id AND u.consumer_module=p_consumer_module
      AND u.consumer_resource_id=p_consumer_resource_id AND u.placement_id=p_placement_id
      AND u.revoked_at IS NULL FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_write_media_usage_consumer(
    p_session_hash,p_consumer_module,p_consumer_resource_id
  ) THEN
    RAISE EXCEPTION 'consumer media usage unlink denied' USING ERRCODE='42501';
  END IF;

  UPDATE m02.media_usage_links SET revoked_at=clock_timestamp(),revoked_by=actor
    WHERE id=usage_row.id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command_id,'M02','media.usage.consumer.unlink',fingerprint,usage_row.id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command_id,'M02','media.usage.consumer.unlink',usage_row.media_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command_id,'M02',usage_row.id,1,'media.usage.unlinked');
  RETURN usage_row.id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.revoke_media_usage_link_by_consumer(text,uuid,uuid,text,uuid,uuid,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.revoke_media_usage_link_by_consumer(text,uuid,uuid,text,uuid,uuid,boolean)
  TO ourspace_runtime;

CREATE FUNCTION app_internal.unlink_photobook_page_media(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_element_id uuid,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_resource m10.resources%ROWTYPE;
  current_book m01.photobooks%ROWTYPE;
  current_page m01.pages%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  usage_id uuid;
  usage_command uuid;
  fingerprint text;
  elements jsonb;
  updated_elements jsonb;
  book_revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version<1 OR p_element_id IS NULL
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook page media unlink' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_book_id,p_page_id,p_expected_page_version,p_element_id,p_confirmed
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.media.unlink'
      OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook page media unlink conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT r.* INTO book_resource FROM m10.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook edit denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM m01.photobooks b
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook edit denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
      AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook edit denied' USING ERRCODE='42501'; END IF;

  SELECT p.* INTO current_page FROM m01.pages p
    JOIN m10.resources r ON r.id=p.id AND r.module='M01' AND r.kind='page'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
    WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE OF p,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND current_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_page_id AND g.grantee_id=actor AND g.role='editor'
      AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE='42501'; END IF;
  IF current_page.version<>p_expected_page_version THEN
    RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001';
  END IF;

  elements:=coalesce(current_page.content->'elements','[]'::jsonb);
  IF jsonb_typeof(elements)<>'array' THEN
    RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE='22023';
  END IF;
  SELECT u.id INTO usage_id FROM m02.media_usage_links u
    WHERE u.consumer_module='M01' AND u.consumer_resource_id=p_page_id
      AND u.placement_id=p_element_id AND u.usage_type='photobook_page'
      AND u.revoked_at IS NULL
      AND EXISTS (
        SELECT 1 FROM jsonb_array_elements(elements) e
        WHERE e->>'id'=p_element_id::text AND e->>'type'='image'
          AND e->>'mediaId'=u.media_id::text
          AND coalesce(e->>'variantId','')=coalesce(u.variant_id::text,'')
      )
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook page image not found' USING ERRCODE='42501'; END IF;

  usage_command:=md5(p_command::text||':m02-photobook-page-media-unlink')::uuid;
  PERFORM app_internal.revoke_media_usage_link_by_consumer(
    p_session_hash,usage_command,usage_id,'M01',p_page_id,p_element_id,true
  );
  SELECT coalesce(jsonb_agg(e ORDER BY ordinal),'[]'::jsonb) INTO updated_elements
    FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(e,ordinal)
    WHERE coalesce(e->>'id','')<>p_element_id::text;
  UPDATE m01.pages SET content=jsonb_set(current_page.content,'{elements}',updated_elements,true),
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_page_id;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1,
    status=CASE WHEN published_publication_id IS NOT NULL THEN 'draft' ELSE status END
    WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.media.unlink',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.media.unlink',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.media.unlinked');
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.unlink_photobook_page_media(text,uuid,uuid,uuid,bigint,uuid,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.unlink_photobook_page_media(text,uuid,uuid,uuid,bigint,uuid,boolean)
  TO ourspace_runtime;
