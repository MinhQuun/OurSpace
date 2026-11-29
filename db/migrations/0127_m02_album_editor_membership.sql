CREATE FUNCTION app_internal.lock_album_edit(p_session_hash text,p_album uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; context_space uuid; resource m10.resources%ROWTYPE;
BEGIN
 actor:=app_internal.session_actor(p_session_hash);
 IF actor IS NULL THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 SELECT g.space_id INTO context_space FROM m10.resource_grants g
 JOIN m10.resources r ON r.id=g.resource_id
 WHERE g.resource_id=p_album AND g.revoked_at IS NULL
  AND (r.owner_id=actor OR (g.grantee_id=actor AND g.role='editor'))
 ORDER BY g.space_id LIMIT 1;
 IF context_space IS NOT NULL THEN
  actor:=app_internal.lock_shared_resource_edit(p_session_hash,context_space,p_album);
  IF NOT EXISTS(SELECT 1 FROM m10.resource_grants WHERE resource_id=p_album
   AND space_id=context_space AND revoked_at IS NULL) THEN
   RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
 ELSE
  PERFORM 1 FROM m10.accounts WHERE id=actor AND state='active' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM m10.sessions WHERE account_id=actor AND token_hash=p_session_hash
   AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO resource FROM m10.resources WHERE id=p_album FOR UPDATE;
 IF NOT FOUND OR resource.module<>'M02' OR resource.kind<>'album'
  OR resource.deleted_at IS NOT NULL OR resource.access_mode<>'standard' THEN
  RAISE EXCEPTION 'denied' USING ERRCODE='42501';
 END IF;
 IF context_space IS NULL AND (resource.owner_id<>actor OR EXISTS(
  SELECT 1 FROM m10.resource_grants WHERE resource_id=p_album AND revoked_at IS NULL)) THEN
  RAISE EXCEPTION 'shared write requires active context' USING ERRCODE='42501';
 END IF;
 PERFORM 1 FROM m02.album WHERE id=p_album FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 RETURN actor;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.lock_album_edit(text,uuid) FROM PUBLIC;

-- Membership events belong to the album aggregate and its serialized revision.
CREATE OR REPLACE FUNCTION app_internal.add_media_to_album(
  p_session_hash text,
  p_command uuid,
  p_album_id uuid,
  p_media_id uuid
)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  album_revision bigint;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_album_id IS NULL OR p_media_id IS NULL THEN
    RAISE EXCEPTION 'invalid add media to album' USING ERRCODE='22023';
  END IF;
  actor := app_internal.lock_album_edit(p_session_hash,p_album_id);
  IF NOT EXISTS(SELECT 1 FROM m02.media WHERE id=p_media_id)
    OR NOT app_internal.can_read_resource(p_session_hash,p_media_id) THEN
    RAISE EXCEPTION 'media not readable' USING ERRCODE='42501';
  END IF;
  IF NOT app_internal.can_read_resource(p_session_hash,p_album_id) THEN
    RAISE EXCEPTION 'album not readable' USING ERRCODE='42501';
  END IF;
  IF NOT app_internal.can_read_resource(p_session_hash,p_media_id) THEN
    RAISE EXCEPTION 'media not readable' USING ERRCODE='42501';
  END IF;
  fingerprint := encode(sha256(convert_to(jsonb_build_array(p_command,p_album_id,p_media_id)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M02' OR prior.action<>'media.add_to_album' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='22023';
    END IF;
    RETURN true;
  END IF;
  INSERT INTO m02.media_album(media_id,album_id) VALUES (p_media_id,p_album_id)
    ON CONFLICT DO NOTHING;
  UPDATE m02.album SET updated_at=clock_timestamp() WHERE id=p_album_id
    RETURNING version INTO album_revision;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M02','media.add_to_album',fingerprint,p_album_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M02','media.add_to_album',p_album_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M02',p_album_id,album_revision,'media.added_to_album');
  RETURN true;
END;
$function$;

CREATE OR REPLACE FUNCTION app_internal.remove_media_from_album(
  p_session_hash text,
  p_command uuid,
  p_album_id uuid,
  p_media_id uuid
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  album_revision bigint;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_album_id IS NULL OR p_media_id IS NULL THEN
    RAISE EXCEPTION 'invalid remove media from album' USING ERRCODE='22023';
  END IF;
  actor := app_internal.lock_album_edit(p_session_hash,p_album_id);
  IF NOT EXISTS(SELECT 1 FROM m02.media WHERE id=p_media_id)
    OR NOT app_internal.can_read_resource(p_session_hash,p_media_id) THEN
    RAISE EXCEPTION 'media not readable' USING ERRCODE='42501';
  END IF;
  IF NOT app_internal.can_read_resource(p_session_hash,p_album_id) THEN
    RAISE EXCEPTION 'album not readable' USING ERRCODE='42501';
  END IF;
  fingerprint := encode(sha256(convert_to(jsonb_build_array(p_command,p_album_id,p_media_id)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M02' OR prior.action<>'media.remove_from_album' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='22023';
    END IF;
    RETURN;
  END IF;
  DELETE FROM m02.media_album WHERE media_id=p_media_id AND album_id=p_album_id;
  UPDATE m02.album SET updated_at=clock_timestamp() WHERE id=p_album_id
    RETURNING version INTO album_revision;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M02','media.remove_from_album',fingerprint,p_album_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M02','media.remove_from_album',p_album_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M02',p_album_id,album_revision,'media.removed_from_album');
END;
$function$;
