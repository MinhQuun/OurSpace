CREATE OR REPLACE FUNCTION app_internal.share_media(p_session_hash text,p_command uuid,p_media_id uuid,
 p_grantee_id uuid,p_space_id uuid,p_mode text,p_version bigint,p_confirmed boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; resource m10.resources%ROWTYPE; prior app_internal.command_receipts%ROWTYPE;
 fingerprint text; result uuid; source_binary uuid; revision bigint;
BEGIN
 IF p_command IS NULL OR p_media_id IS NULL OR p_grantee_id IS NULL OR p_space_id IS NULL
 OR p_mode IS NULL OR p_mode NOT IN ('private','share_existing','shared_copy')
 OR p_version IS NULL OR p_version<1 OR p_confirmed IS DISTINCT FROM true THEN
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
 fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_media_id,p_grantee_id,p_space_id,p_mode,p_version)::text,'UTF8')),'hex');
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
  -- Resource lock serializes grant changes; preserve every existing permission.
  IF NOT EXISTS(SELECT 1 FROM m10.resource_grants WHERE resource_id=result
   AND grantee_id=p_grantee_id AND space_id=p_space_id AND revoked_at IS NULL) THEN
   INSERT INTO m10.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
    VALUES(gen_random_uuid(),result,actor,p_grantee_id,p_space_id,'viewer');
  END IF;
  UPDATE m10.resources SET version=version+1 WHERE id=result RETURNING version INTO revision;
 ELSE
  -- Keep Private is a decision not to share; revocation is a separate explicit command.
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
REVOKE ALL ON FUNCTION app_internal.share_media(text,uuid,uuid,uuid,uuid,text,bigint,boolean) FROM PUBLIC;
