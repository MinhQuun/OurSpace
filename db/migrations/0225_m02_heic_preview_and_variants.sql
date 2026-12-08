CREATE OR REPLACE FUNCTION app_internal.read_media_preview_source(p_session_hash text,p_media uuid)
RETURNS TABLE(media_id uuid,mime_type text,bucket text,object_key uuid,byte_size bigint,sha256 text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
 SELECT m.id,m.mime_type,b.bucket,b.object_key,b.byte_size,b.sha256
 FROM m02.media m LEFT JOIN m02.media_copy_sources s ON s.copy_id=m.id
 JOIN app_internal.binary_objects b ON b.id=s.binary_id
   OR (s.copy_id IS NULL AND b.resource_id=m.id AND b.purpose='original')
 WHERE m.id=p_media AND m.mime_type IN ('image/jpeg','image/png','image/webp','image/heic')
   AND app_internal.can_read_resource(p_session_hash,m.id);
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_media_preview_source(text,uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.begin_media_variant(p_session_hash text,p_command uuid,p_media uuid,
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
   VALUES(result,p_media,source_id,p_source_variant,actor,p_command,p_expected_version,p_recipe,
    CASE WHEN source_mime='image/heic' THEN 'image/webp' ELSE source_mime END);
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
 RETURN QUERY SELECT v.id,v.bucket,v.object_key,source_bucket_value,source_key,source_size,source_sha,
  CASE WHEN v.source_variant_id IS NULL THEN m.mime_type ELSE source_variant.mime_type END
  FROM m02.media_variants v
  JOIN m02.media m ON m.id=v.media_id
  LEFT JOIN m02.media_variants source_variant ON source_variant.id=v.source_variant_id
  WHERE v.id=result AND v.media_id=p_media AND v.created_by=actor;
 IF NOT FOUND THEN RAISE EXCEPTION 'variant unavailable' USING ERRCODE='42501'; END IF;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.begin_media_variant(text,uuid,uuid,bigint,uuid,jsonb) FROM PUBLIC;
