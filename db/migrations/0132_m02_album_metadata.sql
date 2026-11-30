CREATE FUNCTION app_internal.update_album_metadata(p_session_hash text,p_command uuid,
 p_album uuid,p_version bigint,p_title text,p_description text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; revision bigint;
BEGIN
 IF p_command IS NULL OR p_album IS NULL OR p_version IS NULL OR p_version<1
  OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 200 THEN
  RAISE EXCEPTION 'invalid album metadata' USING ERRCODE='22023';
 END IF;
 actor:=app_internal.lock_album_edit(p_session_hash,p_album);
 fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_album,p_version,p_title,p_description)::text,'UTF8')),'hex');
 SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
 IF FOUND THEN
  IF prior.module<>'M02' OR prior.action<>'album.metadata' OR prior.request_hash<>fingerprint THEN
   RAISE EXCEPTION 'command conflict' USING ERRCODE='22023';
  END IF;
  RETURN prior.result_ref;
 END IF;
 SELECT version INTO revision FROM m02.album WHERE id=p_album;
 IF revision<>p_version THEN RAISE EXCEPTION 'version conflict' USING ERRCODE='23505'; END IF;
 UPDATE m02.album SET title=p_title,description=p_description WHERE id=p_album RETURNING version INTO revision;
 INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
 VALUES(actor,p_command,'M02','album.metadata',fingerprint,p_album);
 INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
 VALUES(gen_random_uuid(),actor,p_command,'M02','album.metadata',p_album);
 INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
 VALUES(gen_random_uuid(),actor,p_command,'M02',p_album,revision,'album.metadata.updated');
 RETURN p_album;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.update_album_metadata(text,uuid,uuid,bigint,text,text) FROM PUBLIC;
