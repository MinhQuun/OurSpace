-- Media Library / Variants

CREATE FUNCTION app_internal.begin_media_variant(
    p_session_hash TEXT,
    p_command UUID,
    p_media UUID,
    p_expected_version BIGINT,
    p_source_variant UUID,
    p_recipe JSONB
)
RETURNS TABLE(
    variant_id UUID,
    bucket TEXT,
    object_key UUID,
    source_bucket TEXT,
    source_object_key UUID,
    source_byte_size BIGINT,
    source_sha256 TEXT,
    source_mime_type TEXT
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    media_version BIGINT;
    source_id UUID;
    source_size BIGINT;
    source_sha TEXT;
    source_bucket_value TEXT;
    source_key UUID;
    source_mime TEXT;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    result UUID;
BEGIN
    IF p_command IS NULL OR p_media IS NULL OR p_expected_version IS NULL
        OR p_expected_version < 1
        OR NOT app_internal.validate_media_edit_recipe(p_recipe) THEN
        RAISE EXCEPTION 'invalid media variant' USING ERRCODE = '22023';
    END IF;
    actor := app_internal.lock_media_edit(p_session_hash, p_media);
    SELECT version, mime_type INTO media_version, source_mime FROM media_library.media
        WHERE id = p_media;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_media, p_expected_version,
        p_source_variant, p_recipe)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.variant.begin'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        result := prior.result_ref;
    ELSE
        IF media_version <> p_expected_version THEN
            RAISE EXCEPTION 'version conflict' USING ERRCODE = '23505';
        END IF;
        IF p_source_variant IS NOT NULL THEN
            SELECT v.id, b.id, b.bucket, b.object_key, b.byte_size, b.sha256, v.mime_type
            INTO result, source_id, source_bucket_value, source_key, source_size, source_sha,
                source_mime
            FROM media_library.media_variants v JOIN app_internal.binary_objects b ON b.id = v.id
            WHERE v.id = p_source_variant AND v.media_id = p_media
                AND v.state = 'ready';
            IF NOT FOUND THEN
                RAISE EXCEPTION 'source unavailable' USING ERRCODE = '42501';
            END IF;
            result := NULL;
        ELSE
            SELECT b.id, b.bucket, b.object_key, b.byte_size, b.sha256 INTO source_id,
                source_bucket_value, source_key, source_size, source_sha
            FROM app_internal.binary_objects b WHERE b.resource_id = p_media
                AND b.purpose = 'original';
            IF NOT FOUND THEN
                SELECT b.id, b.bucket, b.object_key, b.byte_size, b.sha256 INTO source_id,
                    source_bucket_value, source_key, source_size, source_sha
                FROM media_library.media_copy_sources s JOIN app_internal.binary_objects b ON b.id =
                    s.binary_id WHERE s.copy_id = p_media;
            END IF;
            IF source_id IS NULL THEN
                RAISE EXCEPTION 'source unavailable' USING ERRCODE = '42501';
            END IF;
        END IF;
        result := gen_random_uuid();
        INSERT INTO media_library.media_variants(id, media_id, source_binary_id, source_variant_id,
            created_by, begin_command_id,
            expected_media_version, recipe, mime_type)
        VALUES (result, p_media, source_id, p_source_variant, actor, p_command, p_expected_version,
            p_recipe,
            CASE WHEN source_mime = 'image/heic' THEN 'image/webp'
            ELSE source_mime END);
        INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
            result_ref)
        VALUES (actor, p_command, 'M02', 'media.variant.begin', fingerprint, result);
    END IF;
    SELECT b.bucket, b.object_key, b.byte_size, b.sha256 INTO source_bucket_value, source_key,
        source_size, source_sha
    FROM media_library.media_variants v JOIN app_internal.binary_objects b ON b.id = v.source_binary_id
    WHERE v.id = result;
    IF source_bucket_value IS NULL THEN
        SELECT b.bucket, b.object_key, b.byte_size, b.sha256 INTO source_bucket_value, source_key,
            source_size, source_sha
        FROM app_internal.binary_objects b WHERE b.id = (SELECT v.source_binary_id
            FROM media_library.media_variants v WHERE v.id = result);
    END IF;
    RETURN QUERY SELECT v.id, v.bucket, v.object_key, source_bucket_value, source_key, source_size,
        source_sha,
        CASE WHEN v.source_variant_id IS NULL THEN m.mime_type ELSE source_variant.mime_type END
    FROM media_library.media_variants v
    JOIN media_library.media m ON m.id = v.media_id
    LEFT JOIN media_library.media_variants source_variant ON source_variant.id = v.source_variant_id
    WHERE v.id = result AND v.media_id = p_media AND v.created_by = actor;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'variant unavailable' USING ERRCODE = '42501';
    END IF;
END;
$$;

CREATE FUNCTION app_internal.finalize_media_variant(
    p_session_hash TEXT,
    p_command UUID,
    p_variant UUID,
    p_byte_size BIGINT,
    p_sha256 TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    v media_library.media_variants%ROWTYPE;
    media_version BIGINT;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    result UUID;
BEGIN
    IF p_command IS NULL OR p_variant IS NULL OR p_byte_size IS NULL
        OR p_byte_size < 1
        OR p_byte_size > 52428800 OR p_sha256 !~ '^[a-f0-9]{64}$' THEN
        RAISE EXCEPTION 'invalid media variant' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v FROM media_library.media_variants WHERE id = p_variant FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'variant unavailable' USING ERRCODE = '42501';
    END IF;
    actor := app_internal.lock_media_edit(p_session_hash, v.media_id);
    IF actor <> v.created_by THEN
        RAISE EXCEPTION 'variant unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT version INTO media_version FROM media_library.media WHERE id = v.media_id;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_variant, p_byte_size, p_sha256)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.variant.finalize'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF v.state = 'ready' THEN
        RAISE EXCEPTION 'variant already finalized' USING ERRCODE = '23505';
    ELSE
        IF media_version <> v.expected_media_version THEN
            RAISE EXCEPTION 'version conflict' USING ERRCODE = '23505';
        END IF;
        INSERT INTO app_internal.binary_objects(id, resource_id, purpose, bucket, object_key,
            byte_size, sha256)
        VALUES (v.id, v.media_id, 'variant', v.bucket, v.object_key, p_byte_size, p_sha256);
        UPDATE media_library.media_variants SET state = 'ready', byte_size = p_byte_size, sha256 =
            p_sha256, ready_at = clock_timestamp()
        WHERE id = v.id;
        result := v.id;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'media.variant.finalize', fingerprint, result);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'media.variant.save', v.media_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', v.id, 1, 'media.variant.saved');
    RETURN result;
END;
$_$;

CREATE FUNCTION app_internal.list_media_picker_variants(
    p_session_hash TEXT,
    p_media_ids UUID[]
)
RETURNS TABLE(
    media_id UUID,
    variant_id UUID,
    source_variant_id UUID,
    mime_type TEXT,
    byte_size BIGINT,
    created_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_media_ids IS NULL OR cardinality(p_media_ids) > 50
        OR array_position(p_media_ids, NULL) IS NOT NULL THEN
        RAISE EXCEPTION 'invalid picker media ids' USING ERRCODE = '22023';
    END IF;
    IF app_internal.session_actor(p_session_hash) IS NULL THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT v.media_id, v.id, v.source_variant_id, v.mime_type, v.byte_size, v.created_at
    FROM media_library.media_variants v
    JOIN app_internal.binary_objects b ON b.id = v.id AND b.purpose = 'variant'
    WHERE v.media_id = ANY(p_media_ids)
        AND v.state = 'ready'
        AND app_internal.can_read_resource(p_session_hash, v.media_id)
    ORDER BY v.media_id, v.created_at, v.id;
END;
$$;

CREATE FUNCTION app_internal.list_media_variants(p_session_hash TEXT, p_media UUID)
RETURNS TABLE(
    id UUID,
    source_variant_id UUID,
    recipe JSONB,
    mime_type TEXT,
    byte_size BIGINT,
    created_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF NOT app_internal.can_read_resource(p_session_hash, p_media) THEN
        RETURN;
    END IF;
    RETURN QUERY SELECT v.id, v.source_variant_id, v.recipe, v.mime_type, v.byte_size, v.created_at
    FROM media_library.media_variants v WHERE v.media_id = p_media
        AND v.state = 'ready' ORDER BY v.created_at, v.id;
END;
$$;

CREATE FUNCTION app_internal.resolve_media_variant(p_session_hash TEXT, p_variant UUID)
RETURNS TABLE(
    id UUID,
    media_id UUID,
    bucket TEXT,
    object_key UUID,
    byte_size BIGINT,
    sha256 TEXT,
    mime_type TEXT,
    recipe JSONB
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT v.id, v.media_id, b.bucket, b.object_key, b.byte_size, b.sha256, v.mime_type, v.recipe
    FROM media_library.media_variants v JOIN app_internal.binary_objects b ON b.id = v.id
    WHERE v.id = p_variant AND v.state = 'ready' AND app_internal.can_read_resource(p_session_hash,
        v.media_id);
$$;

CREATE FUNCTION app_internal.validate_media_edit_recipe(p_recipe JSONB)
RETURNS BOOLEAN
LANGUAGE plpgsql IMMUTABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    crop JSONB;
BEGIN
    IF jsonb_typeof(p_recipe) IS DISTINCT FROM 'object'
        OR NOT (p_recipe ?& ARRAY['version', 'rotate', 'flipHorizontal', 'flipVertical',
        'brightness', 'contrast', 'saturation'])
        OR jsonb_typeof(p_recipe->'version') IS DISTINCT FROM 'number'
        OR p_recipe->>'version' <> '1' OR jsonb_typeof(p_recipe->'rotate') IS DISTINCT
        FROM 'number'
        OR (p_recipe->>'rotate')::NUMERIC NOT IN (0, 90, 180, 270)
        OR jsonb_typeof(p_recipe->'flipHorizontal') IS DISTINCT FROM 'boolean'
        OR jsonb_typeof(p_recipe->'flipVertical') IS DISTINCT FROM 'boolean'
        OR jsonb_typeof(p_recipe->'brightness') IS DISTINCT FROM 'number'
        OR (p_recipe->>'brightness')::NUMERIC NOT BETWEEN 0.5 AND 1.5
        OR jsonb_typeof(p_recipe->'contrast') IS DISTINCT FROM 'number'
        OR (p_recipe->>'contrast')::NUMERIC NOT BETWEEN 0.5 AND 1.5
        OR jsonb_typeof(p_recipe->'saturation') IS DISTINCT FROM 'number'
        OR (p_recipe->>'saturation')::NUMERIC NOT BETWEEN 0 AND 2 THEN
        RETURN FALSE;
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_object_keys(p_recipe) AS k
        WHERE k NOT IN ('version', 'crop', 'rotate', 'flipHorizontal', 'flipVertical', 'brightness',
        'contrast', 'saturation')) THEN
        RETURN FALSE;
    END IF;
    IF p_recipe ? 'crop' THEN
        crop := p_recipe->'crop';
        IF jsonb_typeof(crop) IS DISTINCT FROM 'object'
            OR NOT (crop ?& ARRAY['left', 'top', 'width', 'height'])
            OR EXISTS (SELECT 1 FROM jsonb_object_keys(crop) AS k
            WHERE k NOT IN ('left', 'top', 'width', 'height'))
            OR jsonb_typeof(crop->'left') IS DISTINCT FROM 'number'
            OR jsonb_typeof(crop->'top') IS DISTINCT FROM 'number'
            OR jsonb_typeof(crop->'width') IS DISTINCT FROM 'number'
            OR jsonb_typeof(crop->'height') IS DISTINCT FROM 'number'
            OR (crop->>'left')::NUMERIC < 0 OR (crop->>'top')::NUMERIC < 0
            OR (crop->>'width')::NUMERIC <= 0 OR (crop->>'height')::NUMERIC <= 0
            OR (crop->>'left')::NUMERIC > 100000 OR (crop->>'top')::NUMERIC > 100000
            OR (crop->>'width')::NUMERIC > 100000 OR (crop->>'height')::NUMERIC > 100000
            OR trunc((crop->>'left')::NUMERIC) <> (crop->>'left')::NUMERIC
            OR trunc((crop->>'top')::NUMERIC) <> (crop->>'top')::NUMERIC
            OR trunc((crop->>'width')::NUMERIC) <> (crop->>'width')::NUMERIC
            OR trunc((crop->>'height')::NUMERIC) <> (crop->>'height')::NUMERIC THEN
            RETURN FALSE;
        END IF;
    END IF;
    RETURN TRUE;
EXCEPTION
    WHEN OTHERS THEN
        RETURN FALSE;
    END;
$$;
