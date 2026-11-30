ALTER TABLE m02.album ADD COLUMN cover_media_id uuid REFERENCES m02.media(id) ON DELETE RESTRICT;

CREATE FUNCTION app_internal.set_album_cover(p_session_hash text,p_command uuid,
 p_album uuid,p_version bigint,p_media uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; revision bigint;
BEGIN
 IF p_command IS NULL OR p_album IS NULL OR p_version IS NULL OR p_version<1 THEN
  RAISE EXCEPTION 'invalid album cover' USING ERRCODE='22023';
 END IF;
 actor:=app_internal.lock_album_edit(p_session_hash,p_album);
 IF p_media IS NOT NULL THEN
  PERFORM 1 FROM m10.resources r JOIN m02.media m ON m.id=r.id
   WHERE r.id=p_media AND r.module='M02' AND r.kind='media' FOR UPDATE OF r;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_session_hash,p_media) THEN
   RAISE EXCEPTION 'media not readable' USING ERRCODE='42501';
  END IF;
 END IF;
 fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_album,p_version,p_media)::text,'UTF8')),'hex');
 SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
 IF FOUND THEN
  IF prior.module<>'M02' OR prior.action<>'album.cover' OR prior.request_hash<>fingerprint THEN
   RAISE EXCEPTION 'command conflict' USING ERRCODE='22023';
  END IF;
  RETURN prior.result_ref;
 END IF;
 SELECT version INTO revision FROM m02.album WHERE id=p_album;
 IF revision<>p_version THEN RAISE EXCEPTION 'version conflict' USING ERRCODE='23505'; END IF;
 UPDATE m02.album SET cover_media_id=p_media WHERE id=p_album RETURNING version INTO revision;
 INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
 VALUES(actor,p_command,'M02','album.cover',fingerprint,p_album);
 INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
 VALUES(gen_random_uuid(),actor,p_command,'M02','album.cover',p_album);
 INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
 VALUES(gen_random_uuid(),actor,p_command,'M02',p_album,revision,'album.cover.updated');
 RETURN p_album;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.set_album_cover(text,uuid,uuid,bigint,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.read_album_cover(p_session_hash text,p_album uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
 SELECT a.cover_media_id FROM m02.album a
 WHERE a.id=p_album AND app_internal.can_read_resource(p_session_hash,a.id)
  AND app_internal.can_read_resource(p_session_hash,a.cover_media_id);
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_album_cover(text,uuid) FROM PUBLIC;
