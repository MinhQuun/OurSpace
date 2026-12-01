ALTER TABLE m10.resource_grants
  ADD COLUMN can_download boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION app_internal.guard_resource_grant()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'retain grant history' USING ERRCODE='23514';
  END IF;
  IF (NEW.id,NEW.resource_id,NEW.granted_by,NEW.grantee_id,NEW.space_id,NEW.role,NEW.granted_at)
     IS DISTINCT FROM (OLD.id,OLD.resource_id,OLD.granted_by,OLD.grantee_id,OLD.space_id,OLD.role,OLD.granted_at)
     OR OLD.revoked_at IS NOT NULL
     OR (OLD.revoked_at IS DISTINCT FROM NEW.revoked_at AND NEW.revoked_at IS NULL) THEN
    RAISE EXCEPTION 'immutable grant binding' USING ERRCODE='23514';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE FUNCTION app_internal.share_media(p_session_hash text,p_command uuid,p_media_id uuid,
 p_grantee_id uuid,p_space_id uuid,p_mode text,p_version bigint,p_confirmed boolean,p_can_download boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; resource m10.resources%ROWTYPE; prior app_internal.command_receipts%ROWTYPE;
 fingerprint text; result uuid; source_binary uuid; revision bigint;
BEGIN
 IF p_command IS NULL OR p_media_id IS NULL OR p_grantee_id IS NULL OR p_space_id IS NULL
 OR p_mode IS NULL OR p_mode NOT IN ('private','share_existing','shared_copy')
 OR p_version IS NULL OR p_version<1 OR p_confirmed IS DISTINCT FROM true
 OR p_can_download IS NULL OR (p_mode='private' AND p_can_download) THEN
  RAISE EXCEPTION 'explicit sharing required' USING ERRCODE='22023';
 END IF;
 actor:=app_internal.lock_active_space_write(p_session_hash,p_space_id);
 IF actor=p_grantee_id OR NOT EXISTS(SELECT 1 FROM m10.couple_memberships m
 JOIN m10.accounts a ON a.id=m.account_id WHERE m.space_id=p_space_id
 AND m.account_id=p_grantee_id AND a.state='active') THEN
  RAISE EXCEPTION 'denied' USING ERRCODE='42501';
 END IF;
 SELECT * INTO resource FROM m10.resources WHERE id=p_media_id AND owner_id=actor
 AND module='M02' AND kind='media' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_media_id,p_grantee_id,p_space_id,p_mode,p_version,p_can_download)::text,'UTF8')),'hex');
 SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
 IF FOUND THEN
  IF prior.module<>'M02' OR prior.action<>'media.share' OR prior.request_hash<>fingerprint THEN
   RAISE EXCEPTION 'command conflict' USING ERRCODE='22023';
  END IF;
  RETURN prior.result_ref;
 END IF;
 IF resource.version<>p_version THEN RAISE EXCEPTION 'version conflict' USING ERRCODE='23505'; END IF;
 IF resource.deleted_at IS NOT NULL OR resource.access_mode<>'standard' THEN
  RAISE EXCEPTION 'denied' USING ERRCODE='42501';
 END IF;
 result:=p_media_id;
 IF p_mode='shared_copy' THEN
  SELECT b.id INTO source_binary FROM app_internal.binary_objects b
  WHERE b.resource_id=p_media_id AND b.purpose='original';
  IF source_binary IS NULL THEN
   SELECT s.binary_id INTO source_binary FROM m02.media_copy_sources s WHERE s.copy_id=p_media_id;
  END IF;
  IF source_binary IS NULL THEN RAISE EXCEPTION 'source unavailable' USING ERRCODE='42501'; END IF;
  result:=gen_random_uuid();
  INSERT INTO m10.resources(id,module,kind,owner_id) VALUES(result,'M02','media',actor);
  INSERT INTO m02.media(id,title,description,mime_type,uploaded_by)
   SELECT result,title,description,mime_type,actor FROM m02.media WHERE id=p_media_id;
  INSERT INTO m02.media_copy_sources(copy_id,source_media_id,binary_id,created_by)
   VALUES(result,p_media_id,source_binary,actor);
 END IF;
 IF p_mode<>'private' THEN
  INSERT INTO m10.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role,can_download)
   VALUES(gen_random_uuid(),result,actor,p_grantee_id,p_space_id,'viewer',p_can_download)
   ON CONFLICT(resource_id,grantee_id,space_id) WHERE revoked_at IS NULL
   DO UPDATE SET can_download=EXCLUDED.can_download;
  UPDATE m10.resources SET version=version+1 WHERE id=result RETURNING version INTO revision;
 ELSE
  revision:=resource.version;
 END IF;
 INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
 VALUES(actor,p_command,'M02','media.share',fingerprint,result);
 INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
 VALUES(gen_random_uuid(),actor,p_command,'M02','media.share',result);
 INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
 VALUES(gen_random_uuid(),actor,p_command,'M02',result,revision,'media.sharing.decided');
 RETURN result;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.share_media(text,uuid,uuid,uuid,uuid,text,bigint,boolean,boolean) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.share_media(p_session_hash text,p_command uuid,p_media_id uuid,
 p_grantee_id uuid,p_space_id uuid,p_mode text,p_version bigint,p_confirmed boolean)
RETURNS uuid LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
 SELECT app_internal.share_media(p_session_hash,p_command,p_media_id,p_grantee_id,p_space_id,p_mode,p_version,p_confirmed,false);
$fn$;
REVOKE ALL ON FUNCTION app_internal.share_media(text,uuid,uuid,uuid,uuid,text,bigint,boolean) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.add_media_to_album_decision(p_session_hash text,p_command uuid,
 p_album uuid,p_media uuid,p_mode text,p_source_version bigint,p_confirmed boolean,p_can_download boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; target_space uuid; recipient uuid; result uuid;
 source m10.resources%ROWTYPE; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
BEGIN
 IF p_command IS NULL OR p_album IS NULL OR p_media IS NULL OR p_mode IS NULL
  OR p_mode NOT IN ('private','share_existing','shared_copy') OR p_confirmed IS DISTINCT FROM true
  OR p_can_download IS NULL OR (p_mode='private' AND p_can_download)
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
 fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_album,p_media,p_mode,p_source_version,p_can_download)::text,'UTF8')),'hex');
 SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
 IF FOUND THEN
  IF prior.module<>'M02' OR prior.action<>'album.media.decision' OR prior.request_hash<>fingerprint THEN
   RAISE EXCEPTION 'command conflict' USING ERRCODE='22023';
  END IF;
  RETURN prior.result_ref;
 END IF;
 result:=p_media;
 IF p_mode<>'private' THEN
  result:=app_internal.share_media(p_session_hash,gen_random_uuid(),p_media,recipient,target_space,p_mode,p_source_version,true,p_can_download);
 END IF;
 PERFORM app_internal.add_media_to_album(p_session_hash,gen_random_uuid(),p_album,result);
 INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
  VALUES(actor,p_command,'M02','album.media.decision',fingerprint,result);
 INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
  VALUES(gen_random_uuid(),actor,p_command,'M02','album.media.decision',p_album);
 RETURN result;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.add_media_to_album_decision(text,uuid,uuid,uuid,text,bigint,boolean,boolean) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.add_media_to_album_decision(p_session_hash text,p_command uuid,
 p_album uuid,p_media uuid,p_mode text,p_source_version bigint,p_confirmed boolean)
RETURNS uuid LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
 SELECT app_internal.add_media_to_album_decision(p_session_hash,p_command,p_album,p_media,p_mode,p_source_version,p_confirmed,false);
$fn$;
REVOKE ALL ON FUNCTION app_internal.add_media_to_album_decision(text,uuid,uuid,uuid,text,bigint,boolean) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.media_can_download_original(p_session_hash text,p_media uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM m10.resources r
    JOIN m02.media m ON m.id=r.id
    WHERE r.id=p_media AND r.module='M02' AND r.kind='media'
      AND app_internal.can_read_resource(p_session_hash,r.id)
      AND (
        r.owner_id=app_internal.session_actor(p_session_hash)
        OR EXISTS (
          SELECT 1 FROM m10.resource_grants g
          WHERE g.resource_id=r.id AND g.grantee_id=app_internal.session_actor(p_session_hash)
            AND g.revoked_at IS NULL AND g.can_download
        )
      )
      AND (
        EXISTS (SELECT 1 FROM app_internal.binary_objects b WHERE b.resource_id=r.id AND b.purpose='original')
        OR EXISTS (SELECT 1 FROM m02.media_copy_sources s JOIN app_internal.binary_objects b ON b.id=s.binary_id
          WHERE s.copy_id=r.id AND b.purpose='original')
      )
  );
$function$;
REVOKE ALL ON FUNCTION app_internal.media_can_download_original(text,uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.resolve_media_original_download(p_session_hash text,p_media uuid)
RETURNS TABLE(binary_id uuid,original_name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp
AS $function$
  SELECT b.id,app_internal.read_media_original_name(p_session_hash,p_media)
  FROM m10.resources r
  JOIN m02.media m ON m.id=r.id
  LEFT JOIN m02.media_copy_sources s ON s.copy_id=r.id
  JOIN app_internal.binary_objects b ON (b.resource_id=r.id AND b.purpose='original')
    OR (b.id=s.binary_id AND b.purpose='original')
  WHERE r.id=p_media AND r.module='M02' AND r.kind='media'
    AND app_internal.media_can_download_original(p_session_hash,p_media)
  ORDER BY b.created_at DESC,b.id DESC
  LIMIT 1;
$function$;
REVOKE ALL ON FUNCTION app_internal.resolve_media_original_download(text,uuid) FROM PUBLIC;
