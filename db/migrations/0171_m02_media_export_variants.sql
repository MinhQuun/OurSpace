-- Preserve explicit per-item source selection in queued exports. Empty entries
-- continue to mean original; requested variants are never silently substituted.
ALTER TABLE m02.media_export_jobs
  ADD COLUMN variant_choices jsonb NOT NULL DEFAULT '{}'::jsonb
    CHECK (jsonb_typeof(variant_choices)='object');

-- Variant-aware wrapper preserves the existing actor-serialized request,
-- snapshot, audit and outbox transaction while binding variant choices to it.
CREATE FUNCTION app_internal.create_media_export_request(
  p_session_hash text,
  p_command uuid,
  p_scope text,
  p_album uuid,
  p_media_ids uuid[],
  p_variant_choices jsonb
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid;
  prior app_internal.command_receipts%ROWTYPE;
  selected_ids uuid[];
  normalized_choices jsonb;
  fingerprint text;
  result uuid;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_scope NOT IN ('selection','album','library')
    OR p_media_ids IS NULL OR p_variant_choices IS NULL
    OR jsonb_typeof(p_variant_choices)<>'array'
    OR jsonb_array_length(p_variant_choices)>65534 THEN
    RAISE EXCEPTION 'invalid media export request' USING ERRCODE='22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_variant_choices) choice
    WHERE jsonb_typeof(choice)<>'object'
       OR NOT (choice ?& ARRAY['mediaId','variantId'])
       OR EXISTS (SELECT 1 FROM jsonb_object_keys(choice) key WHERE key NOT IN ('mediaId','variantId'))
       OR jsonb_typeof(choice->'mediaId')<>'string'
       OR jsonb_typeof(choice->'variantId')<>'string'
       OR choice->>'mediaId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       OR choice->>'variantId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  ) THEN
    RAISE EXCEPTION 'invalid media export variant choices' USING ERRCODE='22023';
  END IF;
  IF (SELECT count(*) FROM jsonb_array_elements(p_variant_choices)) <>
     (SELECT count(DISTINCT (choice->>'mediaId')::uuid) FROM jsonb_array_elements(p_variant_choices) choice) THEN
    RAISE EXCEPTION 'duplicate media export variant choice' USING ERRCODE='22023';
  END IF;
  SELECT coalesce(jsonb_object_agg(media_id::text,variant_id::text),'{}'::jsonb)
    INTO normalized_choices
  FROM (
    SELECT (choice->>'mediaId')::uuid AS media_id,
           (choice->>'variantId')::uuid AS variant_id
    FROM jsonb_array_elements(p_variant_choices) choice
  ) choices;

  -- Serialize before inspecting receipts; exact retries can now compare the
  -- complete immutable source choice, not only the scope/media IDs.
  PERFORM 1 FROM m10.accounts WHERE id=actor AND state='active' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM m10.sessions WHERE account_id=actor AND token_hash=p_session_hash
    AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501'; END IF;

  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command FOR UPDATE;
  IF FOUND THEN
    IF prior.module<>'M02' OR prior.action<>'media.export.request' THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='23505';
    END IF;
    SELECT j.media_ids INTO selected_ids FROM m02.media_export_jobs j
      WHERE j.id=prior.result_ref AND j.actor_id=actor AND j.scope=p_scope
        AND j.album_id IS NOT DISTINCT FROM p_album;
    IF NOT FOUND THEN RAISE EXCEPTION 'command conflict' USING ERRCODE='23505'; END IF;
    fingerprint := encode(sha256(convert_to(
      jsonb_build_array(p_scope,p_album,selected_ids,normalized_choices)::text,'UTF8'
    )),'hex');
    IF prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='23505';
    END IF;
    IF EXISTS (
      SELECT 1 FROM jsonb_each_text(normalized_choices) choice(media_id,variant_id)
      WHERE NOT ((choice.media_id::uuid)=ANY(selected_ids))
        OR NOT app_internal.media_can_download_original(p_session_hash,choice.media_id::uuid)
        OR NOT EXISTS (
          SELECT 1 FROM m02.media_variants v
          JOIN app_internal.binary_objects b ON b.id=v.id AND b.purpose='variant'
          WHERE v.id=choice.variant_id::uuid AND v.media_id=choice.media_id::uuid AND v.state='ready'
        )
    ) THEN RAISE EXCEPTION 'media export variant unavailable' USING ERRCODE='42501'; END IF;
    RETURN prior.result_ref;
  END IF;

  result := app_internal.create_media_export_request(
    p_session_hash,p_command,p_scope,p_album,p_media_ids
  );
  SELECT j.media_ids INTO selected_ids FROM m02.media_export_jobs j
    WHERE j.id=result AND j.actor_id=actor FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501'; END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_each_text(normalized_choices) choice(media_id,variant_id)
    WHERE NOT ((choice.media_id::uuid)=ANY(selected_ids))
      OR NOT app_internal.media_can_download_original(p_session_hash,choice.media_id::uuid)
      OR NOT EXISTS (
        SELECT 1 FROM m02.media_variants v
        JOIN app_internal.binary_objects b ON b.id=v.id AND b.purpose='variant'
        WHERE v.id=choice.variant_id::uuid AND v.media_id=choice.media_id::uuid AND v.state='ready'
      )
  ) THEN RAISE EXCEPTION 'media export variant unavailable' USING ERRCODE='42501'; END IF;

  fingerprint := encode(sha256(convert_to(
    jsonb_build_array(p_scope,p_album,selected_ids,normalized_choices)::text,'UTF8'
  )),'hex');
  UPDATE m02.media_export_jobs SET variant_choices=normalized_choices WHERE id=result;
  UPDATE app_internal.command_receipts SET request_hash=fingerprint
    WHERE actor_id=actor AND command_id=p_command;
  RETURN result;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.create_media_export_request(text,uuid,text,uuid,uuid[],jsonb) FROM PUBLIC;

DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.create_media_export_request(text,uuid,text,uuid,uuid[],jsonb)
      TO ourspace_runtime;
  END IF;
END;
$grant$;

CREATE FUNCTION app_internal.list_media_export_variant_choices(
  p_session_hash text,
  p_media_ids uuid[]
)
RETURNS TABLE(media_id uuid,media_title text,variant_id uuid,mime_type text,byte_size bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF p_media_ids IS NULL OR cardinality(p_media_ids)>1000
     OR array_position(p_media_ids,NULL) IS NOT NULL
     OR cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_media_ids) x))<>cardinality(p_media_ids) THEN
    RAISE EXCEPTION 'invalid media export variant lookup' USING ERRCODE='22023';
  END IF;
  IF app_internal.session_actor(p_session_hash) IS NULL THEN RETURN; END IF;
  RETURN QUERY
    SELECT v.media_id,m.title,v.id,v.mime_type,v.byte_size
    FROM m02.media_variants v
    JOIN app_internal.binary_objects b ON b.id=v.id AND b.purpose='variant'
    JOIN m02.media m ON m.id=v.media_id
    WHERE v.media_id=ANY(p_media_ids) AND v.state='ready'
      AND app_internal.media_can_download_original(p_session_hash,v.media_id)
    ORDER BY v.media_id,v.created_at,v.id;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.list_media_export_variant_choices(text,uuid[]) FROM PUBLIC;

DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.list_media_export_variant_choices(text,uuid[])
      TO ourspace_runtime;
  END IF;
END;
$grant$;

-- The resolver chooses exactly the snapshotted binary. A requested variant
-- must still be ready and bound to the same media under the active worker lease.
DROP FUNCTION app_internal.resolve_media_export_source(uuid,uuid,uuid);
CREATE FUNCTION app_internal.resolve_media_export_source(p_job uuid,p_lease uuid,p_media uuid)
RETURNS TABLE(
  binary_id uuid,
  bucket text,
  object_key uuid,
  byte_size bigint,
  sha256 text,
  original_name text,
  mime_type text,
  title text,
  album_title text,
  memory_date text,
  tags jsonb,
  source_variant_id uuid
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT b.id,b.bucket,b.object_key,b.byte_size,b.sha256,m.original_name,
         coalesce(v.mime_type,m.mime_type),m.title,
         CASE WHEN j.scope='album' AND EXISTS (
           SELECT 1 FROM m10.resources ar
           WHERE ar.id=j.album_id AND ar.module='M02' AND ar.kind='album'
             AND ar.deleted_at IS NULL AND ar.access_mode='standard'
             AND (ar.owner_id=j.actor_id OR EXISTS (
               SELECT 1 FROM m10.resource_grants ag
               JOIN m10.couple_spaces s ON s.id=ag.space_id
               LEFT JOIN m10.space_disconnects d ON d.space_id=s.id
               WHERE ag.resource_id=ar.id AND ag.grantee_id=j.actor_id AND ag.revoked_at IS NULL
                 AND ag.role IN ('viewer','commenter','editor')
                 AND (s.state='active' OR (s.state IN ('disconnecting','frozen')
                   AND d.processing_until>statement_timestamp()))
             ))
         ) THEN (SELECT a.title FROM m02.album a WHERE a.id=j.album_id) END,
         CASE WHEN m.memory_date IS NULL THEN NULL ELSE to_char(m.memory_date,'YYYY-MM-DD') END,
         coalesce((SELECT jsonb_agg(jsonb_build_object('id',t.id,'value',t.value)
                                    ORDER BY t.value COLLATE "C",t.id)
                   FROM m02.media_tags mt
                   JOIN m02.tags t ON t.id=mt.tag_id
                   WHERE mt.media_id=m.id),'[]'::jsonb),
         requested.variant_id
  FROM m02.media_export_jobs j
  JOIN m10.accounts account ON account.id=j.actor_id AND account.state='active'
  JOIN m10.resources r ON r.id=p_media AND r.module='M02' AND r.kind='media'
    AND r.deleted_at IS NULL AND r.access_mode='standard'
  JOIN m02.media m ON m.id=r.id
  LEFT JOIN m02.media_copy_sources copy ON copy.copy_id=m.id
  LEFT JOIN LATERAL (
    SELECT (j.variant_choices->>p_media::text)::uuid AS variant_id
  ) requested ON true
  LEFT JOIN m02.media_variants v ON v.id=requested.variant_id
    AND v.media_id=m.id AND v.state='ready'
  JOIN app_internal.binary_objects b ON (
    (requested.variant_id IS NULL AND b.purpose='original'
      AND (b.resource_id=m.id OR b.id=copy.binary_id))
    OR (requested.variant_id IS NOT NULL AND v.id IS NOT NULL
      AND b.id=requested.variant_id AND b.purpose='variant')
  )
  WHERE j.id=p_job AND j.status='processing' AND j.lease_token=p_lease
    AND j.lease_expires_at>clock_timestamp() AND p_media=ANY(j.media_ids)
    AND app_internal.media_actor_can_export(j.actor_id,m.id)
    AND (requested.variant_id IS NULL OR EXISTS (
      SELECT 1 FROM app_internal.binary_objects vb
      WHERE vb.id=requested.variant_id AND vb.resource_id=m.id AND vb.purpose='variant'
    ))
  ORDER BY b.created_at DESC,b.id DESC LIMIT 1;
$fn$;
REVOKE ALL ON FUNCTION app_internal.resolve_media_export_source(uuid,uuid,uuid) FROM PUBLIC;

DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.resolve_media_export_source(uuid,uuid,uuid)
      TO ourspace_runtime;
  END IF;
END;
$grant$;
