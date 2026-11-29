CREATE FUNCTION app_internal.add_media_to_album_decision(p_session_hash text,p_command uuid,
 p_album uuid,p_media uuid,p_mode text,p_source_version bigint,p_confirmed boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; target_space uuid; recipient uuid; result uuid;
 source m10.resources%ROWTYPE; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
BEGIN
 IF p_command IS NULL OR p_album IS NULL OR p_media IS NULL OR p_mode IS NULL
  OR p_mode NOT IN ('private','share_existing','shared_copy') OR p_confirmed IS DISTINCT FROM true
  OR (p_mode<>'private' AND (p_source_version IS NULL OR p_source_version<1)) THEN
  RAISE EXCEPTION 'explicit decision required' USING ERRCODE='22023';
 END IF;
 actor:=app_internal.lock_album_edit(p_session_hash,p_album);
 SELECT * INTO source FROM m10.resources WHERE id=p_media FOR UPDATE;
 IF NOT FOUND OR source.module<>'M02' OR source.kind<>'media'
  OR NOT app_internal.can_read_resource(p_session_hash,p_media) THEN
  RAISE EXCEPTION 'denied' USING ERRCODE='42501';
 END IF;
 IF p_mode<>'private' THEN
  IF source.owner_id<>actor THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  SELECT g.space_id INTO target_space FROM m10.resource_grants g
   JOIN m10.resources r ON r.id=g.resource_id
   WHERE g.resource_id=p_album AND g.revoked_at IS NULL
    AND (r.owner_id=actor OR (g.grantee_id=actor AND g.role='editor'))
   ORDER BY g.space_id LIMIT 1;
  SELECT m.account_id INTO recipient FROM m10.couple_memberships m
   WHERE m.space_id=target_space AND m.account_id<>actor;
  IF target_space IS NULL OR recipient IS NULL OR NOT EXISTS(
   SELECT 1 FROM m10.resources r WHERE r.id=p_album AND (r.owner_id=recipient OR EXISTS(
    SELECT 1 FROM m10.resource_grants g WHERE g.resource_id=r.id AND g.space_id=target_space
     AND g.grantee_id=recipient AND g.revoked_at IS NULL))) THEN
   RAISE EXCEPTION 'shared album recipient unavailable' USING ERRCODE='42501';
  END IF;
 END IF;
 fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_album,p_media,p_mode,p_source_version)::text,'UTF8')),'hex');
 SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
 IF FOUND THEN
  IF prior.module<>'M02' OR prior.action<>'album.media.decision' OR prior.request_hash<>fingerprint THEN
   RAISE EXCEPTION 'command conflict' USING ERRCODE='22023';
  END IF;
  RETURN prior.result_ref;
 END IF;
 result:=p_media;
 IF p_mode<>'private' THEN
  result:=app_internal.share_media(p_session_hash,gen_random_uuid(),p_media,recipient,target_space,p_mode,p_source_version,true);
 END IF;
 PERFORM app_internal.add_media_to_album(p_session_hash,gen_random_uuid(),p_album,result);
 INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
  VALUES(actor,p_command,'M02','album.media.decision',fingerprint,result);
 INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
  VALUES(gen_random_uuid(),actor,p_command,'M02','album.media.decision',p_album);
 RETURN result;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.add_media_to_album_decision(text,uuid,uuid,uuid,text,bigint,boolean) FROM PUBLIC;
