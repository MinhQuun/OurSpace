-- M02 D08: preserve the uploaded source and persist each successful edit as an
-- independently authorized immutable variant. Pending rows never bind a blob.
ALTER TABLE app_internal.binary_objects
  DROP CONSTRAINT binary_objects_purpose_check;
ALTER TABLE app_internal.binary_objects
  ADD CONSTRAINT binary_objects_purpose_check
  CHECK (purpose IN ('original','preview','document','variant'));

CREATE TABLE m02.media_variants (
  id uuid PRIMARY KEY,
  media_id uuid NOT NULL REFERENCES m02.media(id) ON DELETE RESTRICT,
  source_binary_id uuid NOT NULL REFERENCES app_internal.binary_objects(id) ON DELETE RESTRICT,
  source_variant_id uuid REFERENCES m02.media_variants(id) ON DELETE RESTRICT,
  created_by uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  begin_command_id uuid NOT NULL,
  expected_media_version bigint NOT NULL CHECK (expected_media_version > 0),
  recipe jsonb NOT NULL CHECK (jsonb_typeof(recipe)='object'),
  mime_type text NOT NULL CHECK (mime_type IN ('image/jpeg','image/png','image/webp')),
  state text NOT NULL DEFAULT 'processing' CHECK (state IN ('processing','ready')),
  bucket text NOT NULL DEFAULT 'media' CHECK (bucket ~ '^[a-z][a-z0-9-]{0,62}$'),
  object_key uuid NOT NULL DEFAULT gen_random_uuid(),
  byte_size bigint CHECK (byte_size > 0),
  sha256 text CHECK (sha256 ~ '^[a-f0-9]{64}$'),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  ready_at timestamptz,
  UNIQUE(created_by,begin_command_id),
  UNIQUE(bucket,object_key),
  CHECK ((source_variant_id IS NULL) OR source_variant_id<>id),
  CHECK ((state='processing' AND byte_size IS NULL AND sha256 IS NULL AND ready_at IS NULL)
      OR (state='ready' AND byte_size IS NOT NULL AND sha256 IS NOT NULL AND ready_at IS NOT NULL))
);
ALTER TABLE m02.media_variants ENABLE ROW LEVEL SECURITY;
ALTER TABLE m02.media_variants FORCE ROW LEVEL SECURITY;
REVOKE ALL ON m02.media_variants FROM PUBLIC;

CREATE FUNCTION app_internal.lock_media_edit(p_session_hash text,p_media uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; context_space uuid; resource m10.resources%ROWTYPE;
BEGIN
 actor:=app_internal.session_actor(p_session_hash);
 IF actor IS NULL THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 SELECT g.space_id INTO context_space FROM m10.resource_grants g
 JOIN m10.resources r ON r.id=g.resource_id
 WHERE g.resource_id=p_media AND g.revoked_at IS NULL
  AND (r.owner_id=actor OR (g.grantee_id=actor AND g.role='editor'))
 ORDER BY g.space_id LIMIT 1;
 IF context_space IS NOT NULL THEN
  actor:=app_internal.lock_shared_resource_edit(p_session_hash,context_space,p_media);
 ELSE
  PERFORM 1 FROM m10.accounts WHERE id=actor AND state='active' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM m10.sessions WHERE account_id=actor AND token_hash=p_session_hash
   AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO resource FROM m10.resources WHERE id=p_media FOR UPDATE;
 IF NOT FOUND OR resource.module<>'M02' OR resource.kind<>'media'
  OR resource.deleted_at IS NOT NULL OR resource.access_mode<>'standard' THEN
  RAISE EXCEPTION 'denied' USING ERRCODE='42501';
 END IF;
 IF context_space IS NULL AND (resource.owner_id<>actor OR EXISTS(
   SELECT 1 FROM m10.resource_grants WHERE resource_id=p_media AND revoked_at IS NULL)) THEN
  RAISE EXCEPTION 'shared write requires active context' USING ERRCODE='42501';
 END IF;
 PERFORM 1 FROM m02.media WHERE id=p_media FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 RETURN actor;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.lock_media_edit(text,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.validate_media_edit_recipe(p_recipe jsonb)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE crop jsonb;
BEGIN
 IF jsonb_typeof(p_recipe) IS DISTINCT FROM 'object'
   OR NOT (p_recipe ?& ARRAY['version','rotate','flipHorizontal','flipVertical','brightness','contrast','saturation'])
   OR jsonb_typeof(p_recipe->'version') IS DISTINCT FROM 'number'
   OR p_recipe->>'version'<>'1' OR jsonb_typeof(p_recipe->'rotate') IS DISTINCT FROM 'number'
   OR (p_recipe->>'rotate')::numeric NOT IN (0,90,180,270)
   OR jsonb_typeof(p_recipe->'flipHorizontal') IS DISTINCT FROM 'boolean'
   OR jsonb_typeof(p_recipe->'flipVertical') IS DISTINCT FROM 'boolean'
   OR jsonb_typeof(p_recipe->'brightness') IS DISTINCT FROM 'number'
   OR (p_recipe->>'brightness')::numeric NOT BETWEEN 0.5 AND 1.5
   OR jsonb_typeof(p_recipe->'contrast') IS DISTINCT FROM 'number'
   OR (p_recipe->>'contrast')::numeric NOT BETWEEN 0.5 AND 1.5
   OR jsonb_typeof(p_recipe->'saturation') IS DISTINCT FROM 'number'
   OR (p_recipe->>'saturation')::numeric NOT BETWEEN 0 AND 2 THEN RETURN false; END IF;
 IF EXISTS (SELECT 1 FROM jsonb_object_keys(p_recipe) AS k
  WHERE k NOT IN ('version','crop','rotate','flipHorizontal','flipVertical','brightness','contrast','saturation')) THEN RETURN false; END IF;
 IF p_recipe ? 'crop' THEN
  crop:=p_recipe->'crop';
  IF jsonb_typeof(crop) IS DISTINCT FROM 'object'
   OR NOT (crop ?& ARRAY['left','top','width','height'])
   OR EXISTS(SELECT 1 FROM jsonb_object_keys(crop) AS k
    WHERE k NOT IN ('left','top','width','height'))
   OR jsonb_typeof(crop->'left') IS DISTINCT FROM 'number' OR jsonb_typeof(crop->'top') IS DISTINCT FROM 'number'
   OR jsonb_typeof(crop->'width') IS DISTINCT FROM 'number' OR jsonb_typeof(crop->'height') IS DISTINCT FROM 'number'
   OR (crop->>'left')::numeric<0 OR (crop->>'top')::numeric<0
   OR (crop->>'width')::numeric<=0 OR (crop->>'height')::numeric<=0
   OR (crop->>'left')::numeric>100000 OR (crop->>'top')::numeric>100000
   OR (crop->>'width')::numeric>100000 OR (crop->>'height')::numeric>100000
   OR trunc((crop->>'left')::numeric)<>(crop->>'left')::numeric
   OR trunc((crop->>'top')::numeric)<>(crop->>'top')::numeric
   OR trunc((crop->>'width')::numeric)<>(crop->>'width')::numeric
   OR trunc((crop->>'height')::numeric)<>(crop->>'height')::numeric THEN RETURN false; END IF;
 END IF;
 RETURN true;
EXCEPTION WHEN others THEN RETURN false;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.validate_media_edit_recipe(jsonb) FROM PUBLIC;

CREATE FUNCTION app_internal.begin_media_variant(p_session_hash text,p_command uuid,p_media uuid,
 p_expected_version bigint,p_source_variant uuid,p_recipe jsonb)
RETURNS TABLE(variant_id uuid,bucket text,object_key uuid,source_bucket text,source_object_key uuid,
 source_byte_size bigint,source_sha256 text,source_mime_type text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; media_version bigint; source_id uuid; source_size bigint; source_sha text;
 source_bucket_value text; source_key uuid; source_mime text; prior app_internal.command_receipts%ROWTYPE;
 fingerprint text; result uuid;
BEGIN
 IF p_command IS NULL OR p_media IS NULL OR p_expected_version IS NULL OR p_expected_version<1
   OR NOT app_internal.validate_media_edit_recipe(p_recipe) THEN
  RAISE EXCEPTION 'invalid media variant' USING ERRCODE='22023';
 END IF;
 actor:=app_internal.lock_media_edit(p_session_hash,p_media);
 SELECT version,mime_type INTO media_version,source_mime FROM m02.media WHERE id=p_media;
 fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_media,p_expected_version,p_source_variant,p_recipe)::text,'UTF8')),'hex');
 SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
 IF FOUND THEN
  IF prior.module<>'M02' OR prior.action<>'media.variant.begin' OR prior.request_hash<>fingerprint THEN
   RAISE EXCEPTION 'command conflict' USING ERRCODE='22023';
  END IF;
  result:=prior.result_ref;
 ELSE
  IF media_version<>p_expected_version THEN RAISE EXCEPTION 'version conflict' USING ERRCODE='23505'; END IF;
  IF p_source_variant IS NOT NULL THEN
   SELECT v.id,b.id,b.bucket,b.object_key,b.byte_size,b.sha256,v.mime_type
    INTO result,source_id,source_bucket_value,source_key,source_size,source_sha,source_mime
    FROM m02.media_variants v JOIN app_internal.binary_objects b ON b.id=v.id
    WHERE v.id=p_source_variant AND v.media_id=p_media AND v.state='ready';
   IF NOT FOUND THEN RAISE EXCEPTION 'source unavailable' USING ERRCODE='42501'; END IF;
   result:=NULL;
  ELSE
   SELECT b.id,b.bucket,b.object_key,b.byte_size,b.sha256 INTO source_id,source_bucket_value,source_key,source_size,source_sha
    FROM app_internal.binary_objects b WHERE b.resource_id=p_media AND b.purpose='original';
   IF NOT FOUND THEN
    SELECT b.id,b.bucket,b.object_key,b.byte_size,b.sha256 INTO source_id,source_bucket_value,source_key,source_size,source_sha
     FROM m02.media_copy_sources s JOIN app_internal.binary_objects b ON b.id=s.binary_id WHERE s.copy_id=p_media;
   END IF;
   IF source_id IS NULL THEN RAISE EXCEPTION 'source unavailable' USING ERRCODE='42501'; END IF;
  END IF;
  result:=gen_random_uuid();
  INSERT INTO m02.media_variants(id,media_id,source_binary_id,source_variant_id,created_by,begin_command_id,
   expected_media_version,recipe,mime_type)
   VALUES(result,p_media,source_id,p_source_variant,actor,p_command,p_expected_version,p_recipe,source_mime);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
   VALUES(actor,p_command,'M02','media.variant.begin',fingerprint,result);
 END IF;
 SELECT b.bucket,b.object_key,b.byte_size,b.sha256 INTO source_bucket_value,source_key,source_size,source_sha
  FROM m02.media_variants v JOIN app_internal.binary_objects b ON b.id=v.source_binary_id
  WHERE v.id=result;
 IF source_bucket_value IS NULL THEN
  SELECT b.bucket,b.object_key,b.byte_size,b.sha256 INTO source_bucket_value,source_key,source_size,source_sha
   FROM app_internal.binary_objects b WHERE b.id=(SELECT v.source_binary_id FROM m02.media_variants v WHERE v.id=result);
 END IF;
 RETURN QUERY SELECT v.id,v.bucket,v.object_key,source_bucket_value,source_key,source_size,source_sha,v.mime_type
  FROM m02.media_variants v WHERE v.id=result AND v.media_id=p_media AND v.created_by=actor;
 IF NOT FOUND THEN RAISE EXCEPTION 'variant unavailable' USING ERRCODE='42501'; END IF;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.begin_media_variant(text,uuid,uuid,bigint,uuid,jsonb) FROM PUBLIC;

CREATE FUNCTION app_internal.finalize_media_variant(p_session_hash text,p_command uuid,p_variant uuid,
 p_byte_size bigint,p_sha256 text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; v m02.media_variants%ROWTYPE; media_version bigint; prior app_internal.command_receipts%ROWTYPE;
 fingerprint text; result uuid;
BEGIN
 IF p_command IS NULL OR p_variant IS NULL OR p_byte_size IS NULL OR p_byte_size<1
  OR p_byte_size>52428800 OR p_sha256 !~ '^[a-f0-9]{64}$' THEN
  RAISE EXCEPTION 'invalid media variant' USING ERRCODE='22023';
 END IF;
 SELECT * INTO v FROM m02.media_variants WHERE id=p_variant FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'variant unavailable' USING ERRCODE='42501'; END IF;
 actor:=app_internal.lock_media_edit(p_session_hash,v.media_id);
 IF actor<>v.created_by THEN RAISE EXCEPTION 'variant unavailable' USING ERRCODE='42501'; END IF;
 SELECT version INTO media_version FROM m02.media WHERE id=v.media_id;
 fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_variant,p_byte_size,p_sha256)::text,'UTF8')),'hex');
 SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
 IF FOUND THEN
  IF prior.module<>'M02' OR prior.action<>'media.variant.finalize' OR prior.request_hash<>fingerprint THEN
   RAISE EXCEPTION 'command conflict' USING ERRCODE='22023';
  END IF;
  RETURN prior.result_ref;
 END IF;
 IF v.state='ready' THEN
  RAISE EXCEPTION 'variant already finalized' USING ERRCODE='23505';
 ELSE
  IF media_version<>v.expected_media_version THEN RAISE EXCEPTION 'version conflict' USING ERRCODE='23505'; END IF;
  INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256)
   VALUES(v.id,v.media_id,'variant',v.bucket,v.object_key,p_byte_size,p_sha256);
  UPDATE m02.media_variants SET state='ready',byte_size=p_byte_size,sha256=p_sha256,ready_at=clock_timestamp()
   WHERE id=v.id;
  result:=v.id;
 END IF;
 INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
  VALUES(actor,p_command,'M02','media.variant.finalize',fingerprint,result);
 INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
  VALUES(gen_random_uuid(),actor,p_command,'M02','media.variant.save',v.media_id);
 INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
  VALUES(gen_random_uuid(),actor,p_command,'M02',v.id,1,'media.variant.saved');
 RETURN result;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.finalize_media_variant(text,uuid,uuid,bigint,text) FROM PUBLIC;

CREATE FUNCTION app_internal.list_media_variants(p_session_hash text,p_media uuid)
RETURNS TABLE(id uuid,source_variant_id uuid,recipe jsonb,mime_type text,byte_size bigint,created_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
 IF NOT app_internal.can_read_resource(p_session_hash,p_media) THEN RETURN; END IF;
 RETURN QUERY SELECT v.id,v.source_variant_id,v.recipe,v.mime_type,v.byte_size,v.created_at
  FROM m02.media_variants v WHERE v.media_id=p_media AND v.state='ready' ORDER BY v.created_at,v.id;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.list_media_variants(text,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.resolve_media_variant(p_session_hash text,p_variant uuid)
RETURNS TABLE(id uuid,media_id uuid,bucket text,object_key uuid,byte_size bigint,sha256 text,mime_type text,recipe jsonb)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
 SELECT v.id,v.media_id,b.bucket,b.object_key,b.byte_size,b.sha256,v.mime_type,v.recipe
 FROM m02.media_variants v JOIN app_internal.binary_objects b ON b.id=v.id
 WHERE v.id=p_variant AND v.state='ready' AND app_internal.can_read_resource(p_session_hash,v.media_id);
$fn$;
REVOKE ALL ON FUNCTION app_internal.resolve_media_variant(text,uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.resolve_readable_binary(p_session_hash text,p_binary uuid)
RETURNS TABLE(binary_id uuid,resource_id uuid,purpose text,bucket text,object_key uuid,byte_size bigint,sha256 text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
 SELECT b.id,b.resource_id,b.purpose,b.bucket,b.object_key,b.byte_size,b.sha256
 FROM app_internal.binary_objects b WHERE b.id=p_binary
  AND (b.purpose<>'variant' OR EXISTS (SELECT 1 FROM m02.media_variants v WHERE v.id=b.id AND v.state='ready'))
  AND app_internal.can_read_resource(p_session_hash,b.resource_id)
 UNION ALL
 SELECT s.copy_id,s.copy_id,b.purpose,b.bucket,b.object_key,b.byte_size,b.sha256
 FROM m02.media_copy_sources s JOIN app_internal.binary_objects b ON b.id=s.binary_id
 WHERE s.copy_id=p_binary AND app_internal.can_read_resource(p_session_hash,s.copy_id);
$fn$;
REVOKE ALL ON FUNCTION app_internal.resolve_readable_binary(text,uuid) FROM PUBLIC;
