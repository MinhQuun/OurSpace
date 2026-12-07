-- M01 owns Diary revisions and delegates reusable media references to M02.
CREATE FUNCTION app_internal.attach_diary_media(
  p_session_hash text,
  p_command uuid,
  p_entry_id uuid,
  p_expected_version bigint,
  p_media_id uuid,
  p_variant_id uuid
)
RETURNS TABLE(usage_id uuid,version bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  current_entry m01.diary_entries%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  next_version bigint;
  linked_usage uuid;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_entry_id IS NULL OR p_expected_version<1
    OR p_media_id IS NULL THEN
    RAISE EXCEPTION 'invalid Diary media attach' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_entry_id,p_expected_version,p_media_id,p_variant_id
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'diary.media.attach' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'Diary media command conflict' USING ERRCODE='22023';
    END IF;
    RETURN QUERY SELECT prior.result_ref,p_expected_version+1;
    RETURN;
  END IF;
  SELECT e.* INTO current_entry FROM m01.diary_entries e JOIN m10.resources r ON r.id=e.id
    WHERE e.id=p_entry_id AND e.owner_id=actor AND r.owner_id=actor
      AND r.module='M01' AND r.kind='diary_entry' AND r.deleted_at IS NULL
    FOR UPDATE OF e,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'Diary media consumer denied' USING ERRCODE='42501'; END IF;
  IF current_entry.version<>p_expected_version THEN
    RAISE EXCEPTION 'Diary version conflict' USING ERRCODE='40001';
  END IF;
  IF current_entry.status IN ('archived','trashed') THEN
    RAISE EXCEPTION 'Diary entry is not editable' USING ERRCODE='22023';
  END IF;
  SELECT app_internal.register_media_usage_link(
    p_session_hash,gen_random_uuid(),p_media_id,p_variant_id,'M01',p_entry_id,p_entry_id,'diary_entry',true
  ) INTO linked_usage;
  UPDATE m01.diary_entries SET updated_at=clock_timestamp(),version=m01.diary_entries.version+1
    WHERE id=p_entry_id RETURNING m01.diary_entries.version INTO next_version;
  UPDATE m10.resources SET version=m10.resources.version+1 WHERE id=p_entry_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','diary.media.attach',fingerprint,linked_usage);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','diary.media.attach',p_entry_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_entry_id,next_version,'diary.media.attached');
  RETURN QUERY SELECT linked_usage,next_version;
END;
$function$;

CREATE FUNCTION app_internal.unlink_diary_media(
  p_session_hash text,
  p_command uuid,
  p_entry_id uuid,
  p_expected_version bigint,
  p_usage_id uuid
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  current_entry m01.diary_entries%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  next_version bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_entry_id IS NULL OR p_expected_version<1 OR p_usage_id IS NULL THEN
    RAISE EXCEPTION 'invalid Diary media unlink' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_entry_id,p_expected_version,p_usage_id
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'diary.media.unlink' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'Diary media command conflict' USING ERRCODE='22023';
    END IF;
    RETURN p_expected_version+1;
  END IF;
  SELECT e.* INTO current_entry FROM m01.diary_entries e JOIN m10.resources r ON r.id=e.id
    WHERE e.id=p_entry_id AND e.owner_id=actor AND r.owner_id=actor
      AND r.module='M01' AND r.kind='diary_entry' AND r.deleted_at IS NULL
    FOR UPDATE OF e,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'Diary media consumer denied' USING ERRCODE='42501'; END IF;
  IF current_entry.version<>p_expected_version THEN
    RAISE EXCEPTION 'Diary version conflict' USING ERRCODE='40001';
  END IF;
  IF current_entry.status IN ('archived','trashed') THEN
    RAISE EXCEPTION 'Diary entry is not editable' USING ERRCODE='22023';
  END IF;
  IF current_entry.status='published' AND length(btrim(current_entry.body))=0
    AND NOT EXISTS (
      SELECT 1 FROM app_internal.read_diary_media_usage_links(p_session_hash,p_entry_id) u
      WHERE u.id<>p_usage_id
    ) THEN
    RAISE EXCEPTION 'published Diary entry needs text or media' USING ERRCODE='22023';
  END IF;
  PERFORM app_internal.revoke_media_usage_link_by_consumer(
    p_session_hash,gen_random_uuid(),p_usage_id,'M01',p_entry_id,p_entry_id,true
  );
  UPDATE m01.diary_entries SET updated_at=clock_timestamp(),version=m01.diary_entries.version+1
    WHERE id=p_entry_id RETURNING m01.diary_entries.version INTO next_version;
  UPDATE m10.resources SET version=m10.resources.version+1 WHERE id=p_entry_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','diary.media.unlink',fingerprint,p_usage_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','diary.media.unlink',p_entry_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_entry_id,next_version,'diary.media.unlinked');
  RETURN next_version;
END;
$function$;

CREATE OR REPLACE FUNCTION app_internal.publish_diary_entry(
  p_session_hash text,p_command uuid,p_entry_id uuid,p_expected_version bigint
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; current_entry m01.diary_entries%ROWTYPE; prior app_internal.command_receipts%ROWTYPE;
  fingerprint text; next_version bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_entry_id IS NULL OR p_expected_version<1 THEN
    RAISE EXCEPTION 'invalid diary publish' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_entry_id,p_expected_version)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'diary.entry.publish' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'diary publish command conflict' USING ERRCODE='22023';
    END IF;
    RETURN p_expected_version+1;
  END IF;
  SELECT e.* INTO current_entry FROM m01.diary_entries e JOIN m10.resources r ON r.id=e.id
    WHERE e.id=p_entry_id AND e.owner_id=actor AND r.owner_id=actor AND r.kind='diary_entry'
      AND r.deleted_at IS NULL FOR UPDATE OF e,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'diary entry denied' USING ERRCODE='42501'; END IF;
  IF current_entry.version<>p_expected_version THEN RAISE EXCEPTION 'diary version conflict' USING ERRCODE='40001'; END IF;
  IF length(btrim(current_entry.body))=0 AND NOT EXISTS (
    SELECT 1
    FROM app_internal.read_diary_media_usage_links(p_session_hash,p_entry_id)
  ) THEN
    RAISE EXCEPTION 'diary entry needs text or media before publish' USING ERRCODE='22023';
  END IF;
  IF current_entry.status<>'draft' THEN RAISE EXCEPTION 'diary entry is not a draft' USING ERRCODE='22023'; END IF;
  UPDATE m01.diary_entries SET status='published',published_at=clock_timestamp(),
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_entry_id RETURNING version INTO next_version;
  UPDATE m10.resources SET version=m10.resources.version+1 WHERE id=p_entry_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','diary.entry.publish',fingerprint,p_entry_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','diary.entry.publish',p_entry_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_entry_id,next_version,'diary.entry.published');
  RETURN next_version;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.attach_diary_media(text,uuid,uuid,bigint,uuid,uuid),
  app_internal.unlink_diary_media(text,uuid,uuid,bigint,uuid) FROM PUBLIC;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.attach_diary_media(text,uuid,uuid,bigint,uuid,uuid),
      app_internal.unlink_diary_media(text,uuid,uuid,bigint,uuid),
      app_internal.publish_diary_entry(text,uuid,uuid,bigint) TO ourspace_runtime;
  END IF;
END;
$runtime$;
