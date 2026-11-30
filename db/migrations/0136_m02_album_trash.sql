CREATE FUNCTION app_internal.trash_album(p_session_hash text,p_command uuid,
 p_album uuid,p_version bigint,p_confirmed boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; resource m10.resources%ROWTYPE; prior app_internal.command_receipts%ROWTYPE;
 fingerprint text; result uuid; revision bigint; album_title text; context_space uuid;
BEGIN
 actor:=app_internal.session_actor(p_session_hash);
 IF actor IS NULL OR p_command IS NULL OR p_album IS NULL OR p_version IS NULL OR p_version<1
  OR p_confirmed IS DISTINCT FROM true THEN RAISE EXCEPTION 'invalid album trash' USING ERRCODE='22023'; END IF;
 SELECT g.space_id INTO context_space FROM m10.resource_grants g
  JOIN m10.resources r ON r.id=g.resource_id WHERE r.id=p_album AND r.owner_id=actor
  AND g.revoked_at IS NULL ORDER BY g.space_id LIMIT 1;
 IF context_space IS NOT NULL THEN
  PERFORM app_internal.lock_active_space_write(p_session_hash,context_space);
 ELSE
 PERFORM 1 FROM m10.accounts WHERE id=actor AND state='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM m10.sessions WHERE account_id=actor AND token_hash=p_session_hash
  AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO resource FROM m10.resources WHERE id=p_album AND owner_id=actor
  AND module='M02' AND kind='album' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_album,p_version,p_confirmed)::text,'UTF8')),'hex');
 SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
 IF FOUND THEN
  IF prior.module<>'M02' OR prior.action<>'album.trash' OR prior.request_hash<>fingerprint THEN
   RAISE EXCEPTION 'command conflict' USING ERRCODE='22023'; END IF;
  RETURN prior.result_ref;
 END IF;
 IF resource.deleted_at IS NOT NULL OR resource.access_mode<>'standard' THEN
  RAISE EXCEPTION 'album unavailable' USING ERRCODE='42501'; END IF;
 PERFORM app_internal.lock_album_edit(p_session_hash,p_album);
 SELECT version,title INTO revision,album_title FROM m02.album WHERE id=p_album;
 IF revision<>p_version THEN RAISE EXCEPTION 'version conflict' USING ERRCODE='23505'; END IF;
 UPDATE m10.resources SET deleted_at=clock_timestamp(),version=version+1 WHERE id=p_album;
 UPDATE m02.album SET updated_at=clock_timestamp() WHERE id=p_album RETURNING version INTO revision;
 INSERT INTO m10.trashed_items(owner_id,source_module,source_type,source_id,title_key)
 VALUES(actor,'M02','album',p_album,album_title) RETURNING id INTO result;
 INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
 VALUES(actor,p_command,'M02','album.trash',fingerprint,result);
 INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
 VALUES(gen_random_uuid(),actor,p_command,'M02','album.trash',p_album);
 INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
 VALUES(gen_random_uuid(),actor,p_command,'M02',p_album,revision,'album.trashed');
 RETURN result;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.trash_album(text,uuid,uuid,bigint,boolean) FROM PUBLIC;

-- Trash Center transitions must apply to the source, not only the reference row.
CREATE FUNCTION app_internal.apply_album_trash_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
 IF OLD.source_module<>'M02' OR OLD.source_type<>'album' OR NEW.state=OLD.state THEN RETURN NEW; END IF;
 IF OLD.state<>'trashed' OR NEW.state NOT IN ('restored','purged') THEN
  RAISE EXCEPTION 'invalid album trash transition' USING ERRCODE='23505'; END IF;
 PERFORM 1 FROM m10.resources WHERE id=OLD.source_id AND owner_id=OLD.owner_id
  AND module='M02' AND kind='album' AND deleted_at IS NOT NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'album unavailable' USING ERRCODE='23505'; END IF;
 IF NEW.state='restored' THEN
  IF OLD.expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'restore expired' USING ERRCODE='23505'; END IF;
  UPDATE m10.resources SET deleted_at=NULL,version=version+1 WHERE id=OLD.source_id;
  UPDATE m02.album SET updated_at=clock_timestamp() WHERE id=OLD.source_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'album unavailable' USING ERRCODE='23505'; END IF;
 ELSE
  DELETE FROM m02.media_album WHERE album_id=OLD.source_id;
  DELETE FROM m02.album WHERE id=OLD.source_id;
  UPDATE m10.resource_grants SET revoked_at=clock_timestamp()
   WHERE resource_id=OLD.source_id AND revoked_at IS NULL;
  NEW.title_key:='album.purged';
 END IF;
 RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.apply_album_trash_transition() FROM PUBLIC;
CREATE TRIGGER apply_album_trash_transition BEFORE UPDATE OF state ON m10.trashed_items
FOR EACH ROW EXECUTE FUNCTION app_internal.apply_album_trash_transition();
