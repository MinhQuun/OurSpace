ALTER TABLE m02.media ADD COLUMN original_name text;
ALTER TABLE m02.upload_items ADD COLUMN original_name text;
ALTER TABLE m02.media ADD CONSTRAINT media_original_name_valid CHECK (
 original_name IS NULL OR (length(original_name) BETWEEN 1 AND 255 AND octet_length(original_name)<=1024
  AND btrim(original_name)<>'' AND original_name !~ '[[:cntrl:]]'
  AND position('/' IN original_name)=0 AND position(chr(92) IN original_name)=0)
);
ALTER TABLE m02.upload_items ADD CONSTRAINT upload_original_name_valid CHECK (
 original_name IS NULL OR (length(original_name) BETWEEN 1 AND 255 AND octet_length(original_name)<=1024
  AND btrim(original_name)<>'' AND original_name !~ '[[:cntrl:]]'
  AND position('/' IN original_name)=0 AND position(chr(92) IN original_name)=0)
);

CREATE FUNCTION app_internal.begin_media_upload_with_name(
 p_session_hash text,p_command uuid,p_title text,p_original_name text,p_mime text,p_size bigint,p_sha text
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; result uuid;
BEGIN
 IF p_command IS NULL OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 200
 OR p_original_name IS NULL OR length(p_original_name) NOT BETWEEN 1 AND 255 OR octet_length(p_original_name)>1024
 OR btrim(p_original_name)='' OR p_original_name ~ '[[:cntrl:]]'
 OR position('/' IN p_original_name)>0 OR position(chr(92) IN p_original_name)>0
 OR p_mime IS NULL OR p_mime NOT IN ('image/jpeg','image/png','image/webp','image/heic','video/mp4','video/quicktime')
 OR p_size IS NULL OR p_size<=0 OR p_sha IS NULL OR p_sha !~ '^[a-f0-9]{64}$' THEN
  RAISE EXCEPTION 'invalid upload intent' USING ERRCODE='22023';
 END IF;
 actor:=app_internal.session_actor(p_session_hash);
 IF actor IS NULL THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM m10.accounts WHERE id=actor AND state='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM m10.sessions WHERE account_id=actor AND token_hash=p_session_hash
  AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 fingerprint:=encode(sha256(convert_to(jsonb_build_array(btrim(p_title),p_original_name,p_mime,p_size,p_sha)::text,'UTF8')),'hex');
 SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
 IF FOUND THEN
  IF prior.module<>'M02' OR prior.action<>'upload.begin' OR prior.request_hash<>fingerprint THEN
   RAISE EXCEPTION 'command conflict' USING ERRCODE='22023';
  END IF;
  RETURN prior.result_ref;
 END IF;
 INSERT INTO m02.upload_items(owner_id,title,original_name,mime_type,byte_size,sha256)
 VALUES(actor,btrim(p_title),p_original_name,p_mime,p_size,p_sha) RETURNING id INTO result;
 INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
 VALUES(actor,p_command,'M02','upload.begin',fingerprint,result);
 RETURN result;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.begin_media_upload_with_name(text,uuid,text,text,text,bigint,text) FROM PUBLIC;

CREATE FUNCTION app_internal.persist_upload_original_name()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
 IF OLD.media_id IS NULL AND NEW.media_id IS NOT NULL AND NOT NEW.reused AND NEW.original_name IS NOT NULL THEN
  UPDATE m02.media AS target SET original_name=NEW.original_name
   WHERE target.id=NEW.media_id AND target.uploaded_by=NEW.owner_id AND target.original_name IS NULL;
 END IF;
 RETURN NEW;
END;
$fn$;
CREATE TRIGGER upload_original_name_finalized AFTER UPDATE OF media_id ON m02.upload_items
 FOR EACH ROW EXECUTE FUNCTION app_internal.persist_upload_original_name();
REVOKE ALL ON FUNCTION app_internal.persist_upload_original_name() FROM PUBLIC;

CREATE FUNCTION app_internal.read_media_original_name(p_session_hash text,p_media uuid)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
 SELECT m.original_name FROM m02.media m
 WHERE m.id=p_media AND app_internal.can_read_resource(p_session_hash,m.id);
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_media_original_name(text,uuid) FROM PUBLIC;
