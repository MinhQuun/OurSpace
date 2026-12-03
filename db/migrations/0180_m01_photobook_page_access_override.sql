CREATE FUNCTION app_internal.set_photobook_page_access_mode(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_access_mode text,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_resource m10.resources%ROWTYPE;
  page_resource m10.resources%ROWTYPE;
  current_book m01.photobooks%ROWTYPE;
  current_page m01.pages%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  book_revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version<1
    OR p_access_mode IS NULL OR p_access_mode NOT IN ('inherited','private')
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook page access change' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_page_id,
    p_expected_page_version,p_access_mode,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.access' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook page access command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT r.* INTO book_resource FROM m10.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.owner_id=actor AND r.deleted_at IS NULL AND r.access_mode='standard'
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook page access denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM m01.photobooks b
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook page access denied' USING ERRCODE='42501'; END IF;

  SELECT r.* INTO page_resource FROM m10.resources r
    WHERE r.id=p_page_id AND r.module='M01' AND r.kind='page'
      AND r.owner_id=actor AND r.deleted_at IS NULL AND r.access_mode='standard'
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook page access denied' USING ERRCODE='42501'; END IF;
  SELECT p.* INTO current_page FROM m01.pages p
    WHERE p.id=p_page_id AND p.book_id=p_book_id AND p.owner_id=actor FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook page access denied' USING ERRCODE='42501'; END IF;
  IF current_page.version<>p_expected_page_version THEN
    RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001';
  END IF;

  UPDATE m01.pages SET access_mode=p_access_mode,updated_at=clock_timestamp(),version=version+1
    WHERE id=p_page_id;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1,
    status=CASE WHEN published_publication_id IS NOT NULL THEN 'draft' ELSE status END
    WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id=p_page_id;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.access',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.access',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.access_changed');
  RETURN p_page_id;
END;
$function$;

INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('photobook_edit',120,60) ON CONFLICT (action) DO NOTHING;

REVOKE ALL ON FUNCTION app_internal.set_photobook_page_access_mode(text,uuid,uuid,uuid,bigint,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.set_photobook_page_access_mode(text,uuid,uuid,uuid,bigint,text,boolean)
  TO ourspace_runtime;
