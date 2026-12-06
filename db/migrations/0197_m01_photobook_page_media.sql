CREATE FUNCTION app_internal.place_photobook_page_media(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_element_id uuid,
  p_media_id uuid,
  p_variant_id uuid,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_resource m10.resources%ROWTYPE;
  page_resource m10.resources%ROWTYPE;
  source_resource m10.resources%ROWTYPE;
  current_book m01.photobooks%ROWTYPE;
  current_page m01.pages%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  usage_command uuid;
  elements jsonb;
  updated_elements jsonb;
  book_revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version<1 OR p_element_id IS NULL
    OR p_media_id IS NULL OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook page media placement' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_book_id,p_page_id,p_expected_page_version,p_element_id,p_media_id,p_variant_id,p_confirmed
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.media.place'
      OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook page media command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT r.* INTO book_resource FROM m10.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook edit denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM m01.photobooks b
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook edit denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
      AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook edit denied' USING ERRCODE='42501'; END IF;

  SELECT r.* INTO page_resource FROM m10.resources r
    WHERE r.id=p_page_id AND r.module='M01' AND r.kind='page'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE='42501'; END IF;
  SELECT p.* INTO current_page FROM m01.pages p
    WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND current_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_page_id AND g.grantee_id=actor AND g.role='editor'
      AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE='42501'; END IF;
  IF current_page.version<>p_expected_page_version THEN
    RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001';
  END IF;

  SELECT r.* INTO source_resource FROM m10.resources r JOIN m02.media m ON m.id=r.id
    WHERE r.id=p_media_id AND r.module='M02' AND r.kind='media'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
      AND app_internal.can_read_resource(p_session_hash,p_media_id)
    FOR SHARE OF r;
  IF NOT FOUND THEN RAISE EXCEPTION 'media source denied' USING ERRCODE='42501'; END IF;
  IF p_variant_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM m02.media_variants v
    WHERE v.id=p_variant_id AND v.media_id=p_media_id AND v.state='ready'
  ) THEN RAISE EXCEPTION 'media variant unavailable' USING ERRCODE='22023'; END IF;

  -- A shared or inherited Page may reference only media already readable by every
  -- current book/page reader. The caller must make an explicit M02 share/copy choice first.
  IF EXISTS (
    SELECT 1 FROM m10.resource_grants audience
    JOIN m10.couple_spaces audience_space ON audience_space.id=audience.space_id
    WHERE audience.resource_id=CASE WHEN current_page.access_mode='private' THEN p_page_id ELSE p_book_id END
      AND audience.role IN ('viewer','commenter','editor')
      AND audience.revoked_at IS NULL AND audience_space.state='active'
      AND audience.grantee_id<>source_resource.owner_id
      AND NOT EXISTS (
        SELECT 1 FROM m10.resource_grants source_grant
        JOIN m10.couple_spaces source_space ON source_space.id=source_grant.space_id
        WHERE source_grant.resource_id=p_media_id
          AND source_grant.grantee_id=audience.grantee_id
          AND source_grant.role IN ('viewer','commenter','editor')
          AND source_grant.revoked_at IS NULL AND source_space.state='active'
      )
  ) THEN RAISE EXCEPTION 'media must be explicitly shared with page readers' USING ERRCODE='42501'; END IF;

  elements:=coalesce(current_page.content->'elements','[]'::jsonb);
  IF jsonb_typeof(elements)<>'array' THEN
    RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(elements) e WHERE e->>'id'=p_element_id::text) THEN
    RAISE EXCEPTION 'photobook element already exists' USING ERRCODE='22023';
  END IF;

  -- Reusing the deterministic child command makes the M02 usage record retry with
  -- the M01 placement command in the same transaction.
  usage_command:=md5(p_command::text||':m02-photobook-page-media')::uuid;
  PERFORM app_internal.register_media_usage_link(
    p_session_hash,usage_command,p_media_id,p_variant_id,'M01',p_page_id,p_element_id,
    'photobook_page',true
  );

  updated_elements:=elements||jsonb_build_array(jsonb_build_object(
    'id',p_element_id,'type','image','mediaId',p_media_id,'variantId',p_variant_id
  ));
  UPDATE m01.pages SET content=jsonb_set(current_page.content,'{elements}',updated_elements,true),
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_page_id;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1,
    status=CASE WHEN published_publication_id IS NOT NULL THEN 'draft' ELSE status END
    WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.media.place',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.media.place',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.media.placed');
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.place_photobook_page_media(text,uuid,uuid,uuid,bigint,uuid,uuid,uuid,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.place_photobook_page_media(text,uuid,uuid,uuid,bigint,uuid,uuid,uuid,boolean)
  TO ourspace_runtime;
