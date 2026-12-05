CREATE FUNCTION app_internal.share_and_place_photobook_page_media(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_element_id uuid,
  p_media_id uuid,
  p_variant_id uuid,
  p_share_mode text,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  page_mode text;
  audience_count integer;
  grantee uuid;
  space uuid;
  source_version bigint;
  shared_media uuid;
  shared_variant uuid;
  share_command uuid;
  placement_command uuid;
  book_revision bigint;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version<1 OR p_element_id IS NULL
    OR p_media_id IS NULL OR p_share_mode IS NULL
    OR p_share_mode NOT IN ('share_existing','shared_copy')
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid explicit photobook media sharing decision' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_book_id,p_page_id,p_expected_page_version,p_element_id,p_media_id,p_variant_id,
    p_share_mode,p_confirmed
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.media.share_and_place'
      OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook page media share command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT access_mode INTO page_mode FROM m01.pages
    WHERE id=p_page_id AND book_id=p_book_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook page not found' USING ERRCODE='42501'; END IF;

  SELECT count(*)::integer INTO audience_count FROM m10.resource_grants g
    JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=CASE WHEN page_mode='private' THEN p_page_id ELSE p_book_id END
      AND g.grantee_id<>actor AND g.role IN ('viewer','commenter','editor')
      AND g.revoked_at IS NULL AND s.state='active';
  IF audience_count<>1 THEN
    RAISE EXCEPTION 'photobook sharing audience is unavailable or unsupported' USING ERRCODE='42501';
  END IF;

  SELECT g.grantee_id,g.space_id INTO grantee,space FROM m10.resource_grants g
    JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=CASE WHEN page_mode='private' THEN p_page_id ELSE p_book_id END
      AND g.grantee_id<>actor AND g.role IN ('viewer','commenter','editor')
      AND g.revoked_at IS NULL AND s.state='active'
    ORDER BY g.granted_at,g.id LIMIT 1;

  SELECT r.version INTO source_version FROM m10.resources r JOIN m02.media m ON m.id=r.id
    WHERE r.id=p_media_id AND r.owner_id=actor AND r.module='M02' AND r.kind='media'
      AND r.deleted_at IS NULL AND r.access_mode='standard';
  IF source_version IS NULL THEN
    RAISE EXCEPTION 'media sharing requires source ownership' USING ERRCODE='42501';
  END IF;

  share_command:=md5('M01:photobook-page-media-share:v1:'||p_share_mode||':'||p_command::text)::uuid;
  shared_media:=app_internal.share_media(
    p_session_hash,share_command,p_media_id,grantee,space,p_share_mode,source_version,true,false
  );
  shared_variant:=CASE WHEN shared_media=p_media_id THEN p_variant_id ELSE NULL END;
  placement_command:=md5('M01:photobook-page-media-place:v1:'||p_command::text)::uuid;
  PERFORM app_internal.place_photobook_page_media(
    p_session_hash,placement_command,p_book_id,p_page_id,p_expected_page_version,p_element_id,
    shared_media,shared_variant,true
  );
  SELECT version INTO book_revision FROM m01.photobooks WHERE id=p_book_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.media.share_and_place',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.media.share_and_place',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.media.shared_and_placed');
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.share_and_place_photobook_page_media(text,uuid,uuid,uuid,bigint,uuid,uuid,uuid,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.share_and_place_photobook_page_media(text,uuid,uuid,uuid,bigint,uuid,uuid,uuid,text,boolean)
  TO ourspace_runtime;
