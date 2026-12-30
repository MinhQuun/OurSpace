-- Media Library / Exports

CREATE FUNCTION app_internal.build_live_export_bundle(
    p_session_hash TEXT,
    p_job account_platform.export_jobs,
    p_manifest account_platform.export_manifests
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    v_actor UUID := app_internal.session_actor(p_session_hash);
    v_profile JSONB;
    v_prefs JSONB;
    v_allowed_ids UUID[] := ARRAY[]::UUID[];
    v_revoked_excluded INTEGER := 0;
    v_rid UUID;
    v_m01_books JSONB;
    v_m01_diary JSONB;
    v_m02_media JSONB;
    v_m03_places JSONB;
    v_m04_trips JSONB;
    v_m05_events JSONB;
    v_m05_anniv JSONB;
    v_m06_goals JSONB;
    v_m07_expenses JSONB;
    v_m07_funds JSONB;
    v_m08_moments JSONB;
    v_m08_letters JSONB;
    v_m08_capsules JSONB;
    v_m09_comments JSONB;
    v_trash JSONB;
BEGIN
    IF v_actor IS NULL OR p_job.account_id <> v_actor THEN
        RETURN NULL;
    END IF;

    -- Re-check every snapshotted resource ID against LIVE ACL, deletion, and scope rules!
    FOREACH v_rid IN ARRAY p_manifest.resource_ids LOOP
        IF EXISTS (
            SELECT 1
            FROM account_platform.resources r
            WHERE r.id = v_rid
            AND r.deleted_at IS NULL
            AND (
            r.access_mode = 'standard'
            OR (
            r.module = 'M08' AND r.kind = 'capsule'
            AND EXISTS (
            SELECT 1 FROM app_internal.available_time_capsules(p_session_hash, r.id)
        )
            AND EXISTS (
            SELECT 1 FROM special_moments.time_capsule_recipients rr
            WHERE rr.capsule_id = r.id AND rr.recipient_id = v_actor
            AND rr.opened_at IS NOT NULL
        )
        )
        )
            AND (
            (p_manifest.scope = 'personal' AND r.owner_id = v_actor)
            OR (p_manifest.scope = 'shared' AND (
            (r.owner_id = v_actor AND EXISTS (
            SELECT 1 FROM account_platform.resource_grants g
            WHERE g.resource_id = r.id AND g.space_id = p_manifest.space_id
            AND g.revoked_at IS NULL
        ))
            OR (r.owner_id <> v_actor AND EXISTS (
            SELECT 1 FROM account_platform.resource_grants g
            WHERE g.resource_id = r.id AND g.space_id = p_manifest.space_id
            AND g.grantee_id = v_actor AND g.revoked_at IS NULL
        ))
        ))
        )
            AND app_internal.can_read_resource(p_session_hash, r.id)
        ) THEN
            v_allowed_ids := array_append(v_allowed_ids, v_rid);
        ELSE
            -- Count silently without leaking resource ID, title, or module!
            v_revoked_excluded := v_revoked_excluded + 1;
        END IF;
    END LOOP;

    SELECT jsonb_build_object(
        'userId', p.user_id,
        'displayName', p.display_name,
        'nickname', p.nickname,
        'birthday', to_char(p.birthday, 'YYYY-MM-DD'),
        'bio', p.bio
    ) INTO v_profile
    FROM account_platform.profiles p
    WHERE p.user_id = v_actor;

    SELECT jsonb_build_object(
        'theme', pp.theme,
        'language', pp.language,
        'timezone', pp.timezone,
        'dateFormat', pp.date_format,
        'hourCycle', pp.hour_cycle,
        'reducedMotion', pp.reduced_motion,
        'fontScale', pp.font_scale
    ) INTO v_prefs
    FROM account_platform.personal_preferences pp
    WHERE pp.user_id = v_actor;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', pb.id,
        'title', CASE WHEN pb.owner_id = v_actor THEN pb.title ELSE COALESCE(pub.title, pb.title)
        END,
        'status', CASE WHEN pb.owner_id = v_actor THEN pb.status ELSE 'published' END,
        'orientation', CASE WHEN pb.owner_id = v_actor THEN pb.orientation
        ELSE COALESCE(pub.orientation, pb.orientation) END,
        'published', pb.published_publication_id IS NOT NULL
    ) ORDER BY pb.id), '[]'::JSONB)
    INTO v_m01_books
    FROM photobooks.photobooks pb
    LEFT JOIN photobooks.photobook_publications pub ON pub.id = pb.published_publication_id
        AND pub.book_id = pb.id
    WHERE pb.id = ANY(v_allowed_ids)
        AND (pb.owner_id = v_actor OR (pb.status = 'published' AND pub.id IS NOT NULL));

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', de.id,
        'eventDate', to_char(de.event_date, 'YYYY-MM-DD'),
        'title', de.title,
        'body', de.body,
        'status', de.status
    ) ORDER BY de.id), '[]'::JSONB)
    INTO v_m01_diary
    FROM photobooks.diary_entries de
    WHERE de.id = ANY(v_allowed_ids)
        AND (de.owner_id = v_actor OR de.status = 'published');

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', m.id,
        'title', m.title,
        'mimeType', m.mime_type,
        'createdAt', m.created_at
    ) ORDER BY m.id), '[]'::JSONB)
    INTO v_m02_media
    FROM media_library.media m
    WHERE m.id = ANY(v_allowed_ids);

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', pl.id,
        'name', pl.name,
        'categories', pl.categories,
        'isArchived', pl.is_archived
    ) ORDER BY pl.id), '[]'::JSONB)
    INTO v_m03_places
    FROM food_places.places pl
    WHERE pl.id = ANY(v_allowed_ids);

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', tr.id,
        'title', tr.title
    ) ORDER BY tr.id), '[]'::JSONB)
    INTO v_m04_trips
    FROM travel_planner.trips tr
    WHERE tr.id = ANY(v_allowed_ids);

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', ev.id,
        'title', ev.title,
        'category', ev.category,
        'status', ev.status,
        'isAllDay', ev.is_all_day,
        'startDate', to_char(ev.start_date, 'YYYY-MM-DD'),
        'endDate', to_char(ev.end_date, 'YYYY-MM-DD'),
        'timeZone', ev.time_zone
    ) ORDER BY ev.id), '[]'::JSONB)
    INTO v_m05_events
    FROM couple_calendar.events ev
    WHERE ev.id = ANY(v_allowed_ids);

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', an.id,
        'name', an.name,
        'originalDate', to_char(an.original_date, 'YYYY-MM-DD'),
        'referenceTimezone', an.reference_timezone,
        'feb29Policy', an.feb_29_policy
    ) ORDER BY an.id), '[]'::JSONB)
    INTO v_m05_anniv
    FROM couple_calendar.anniversaries an
    WHERE an.id = ANY(v_allowed_ids);

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', g.id,
        'title', i.title,
        'state', g.state,
        'method', g.method,
        'target', g.target,
        'currentValue', g.current_value,
        'unit', g.unit
    ) ORDER BY g.id), '[]'::JSONB)
    INTO v_m06_goals
    FROM bucket_list.goals g
    JOIN bucket_list.items i ON i.id = g.id
    WHERE g.id = ANY(v_allowed_ids);

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', ex.id,
        'title', ex.title,
        'amount', ex.amount,
        'currency', ex.currency,
        'spentOn', to_char(ex.spent_on, 'YYYY-MM-DD'),
        'status', ex.status
    ) ORDER BY ex.id), '[]'::JSONB)
    INTO v_m07_expenses
    FROM budget_savings.expenses ex
    WHERE ex.id = ANY(v_allowed_ids)
        AND (p_manifest.scope = 'personal' OR ex.status = 'confirmed');

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', f.id,
        'title', f.title,
        'currency', f.currency,
        'target', f.target,
        'state', f.state
    ) ORDER BY f.id), '[]'::JSONB)
    INTO v_m07_funds
    FROM budget_savings.funds f
    WHERE f.id = ANY(v_allowed_ids);

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', sm.id,
        'title', sm.title,
        'occurredOn', to_char(sm.occurred_on, 'YYYY-MM-DD'),
        'state', sm.state
    ) ORDER BY sm.id), '[]'::JSONB)
    INTO v_m08_moments
    FROM special_moments.moments sm
    WHERE sm.id = ANY(v_allowed_ids);

    -- M08 letters: ONLY delivered letters with opened state or authored by caller (never unreleased secret bodies).
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', l.id,
        'title', l.title,
        'state', l.state,
        'deliveredAt', l.delivered_at
    ) ORDER BY l.id), '[]'::JSONB)
    INTO v_m08_letters
    FROM special_moments.love_letters l
    WHERE l.id = ANY(v_allowed_ids)
        AND (
        l.author_id = v_actor
        OR (l.state = 'delivered' AND EXISTS (
        SELECT 1 FROM special_moments.letter_recipient_state rs
        WHERE rs.letter_id = l.id AND rs.recipient_id = v_actor AND rs.opened_at IS NOT NULL
    ))
    );

    -- M08 capsules: ONLY opened metadata (NEVER unopened Sealed content or secret metadata!).
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', c.id,
        'state', c.state,
        'unlockAt', c.unlock_at,
        'opened', TRUE
    ) ORDER BY c.id), '[]'::JSONB)
    INTO v_m08_capsules
    FROM special_moments.time_capsules c
    WHERE c.id = ANY(v_allowed_ids)
        AND EXISTS (
        SELECT 1 FROM special_moments.time_capsule_recipients rr
        WHERE rr.capsule_id = c.id AND rr.recipient_id = v_actor AND rr.opened_at IS NOT NULL
    );

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', cm.id,
        'sourceModule', cm.source_module,
        'targetType', cm.target_type,
        'targetId', cm.target_id,
        'body', cm.body,
        'createdAt', cm.created_at
    ) ORDER BY cm.id), '[]'::JSONB)
    INTO v_m09_comments
    FROM couple_interaction.comments
    cm
    WHERE cm.author_id = v_actor
        AND cm.state = 'active'
        AND cm.target_id = ANY(v_allowed_ids)
        AND app_internal.m09_target_extra_acl(v_actor, cm.source_module, cm.target_type, cm.target_id)
        AND EXISTS (
        SELECT 1 FROM app_internal.m09_resolve_target(p_session_hash, cm.source_module, cm.target_type,
        cm.target_id) rt
        WHERE rt.allowed_view
    );

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', t.id,
        'sourceModule', t.source_module,
        'sourceType', t.source_type,
        'state', t.state,
        'expiresAt', t.expires_at
    ) ORDER BY t.id), '[]'::JSONB)
    INTO v_trash
    FROM account_platform.trashed_items t
    WHERE t.owner_id = v_actor AND t.state = 'trashed';

    RETURN jsonb_build_object(
        'manifest', jsonb_build_object(
        'jobId', p_job.id,
        'scope', p_manifest.scope,
        'accountId', v_actor,
        'spaceId', p_manifest.space_id,
        'generatedAt', clock_timestamp(),
        'revokedExcludedCount', v_revoked_excluded,
        'excludesSecrets', TRUE,
        'excludesCredentials', TRUE,
        'excludesUnopenedSealed', TRUE,
        'includedCounts', jsonb_build_object(
        'photobooks', jsonb_array_length(v_m01_books),
        'diaryEntries', jsonb_array_length(v_m01_diary),
        'media', jsonb_array_length(v_m02_media),
        'places', jsonb_array_length(v_m03_places),
        'trips', jsonb_array_length(v_m04_trips),
        'events', jsonb_array_length(v_m05_events),
        'anniversaries', jsonb_array_length(v_m05_anniv),
        'goals', jsonb_array_length(v_m06_goals),
        'expenses', jsonb_array_length(v_m07_expenses),
        'funds', jsonb_array_length(v_m07_funds),
        'moments', jsonb_array_length(v_m08_moments),
        'letters', jsonb_array_length(v_m08_letters),
        'capsules', jsonb_array_length(v_m08_capsules),
        'comments', jsonb_array_length(v_m09_comments)
    )
    ),
        'profile', v_profile,
        'preferences', v_prefs,
        'modules', jsonb_build_object(
        'M01', jsonb_build_object('photobooks', v_m01_books, 'diaryEntries', v_m01_diary),
        'M02', jsonb_build_object('media', v_m02_media),
        'M03', jsonb_build_object('places', v_m03_places),
        'M04', jsonb_build_object('trips', v_m04_trips),
        'M05', jsonb_build_object('events', v_m05_events, 'anniversaries', v_m05_anniv),
        'M06', jsonb_build_object('goals', v_m06_goals),
        'M07', jsonb_build_object('expenses', v_m07_expenses, 'funds', v_m07_funds),
        'M08', jsonb_build_object('moments', v_m08_moments, 'letters', v_m08_letters, 'capsules',
        v_m08_capsules),
        'M09', jsonb_build_object('comments', v_m09_comments)
    ),
        'trashSummary', v_trash
    );
END;
$$;

CREATE FUNCTION app_internal.can_remove_cancelled_media_export_artifact(
    p_job UUID,
    p_object UUID
)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM media_library.media_export_jobs j
        WHERE j.id = p_job AND j.status = 'cancelled'
    )
        AND NOT EXISTS (
        SELECT 1 FROM media_library.media_export_artifacts f
        WHERE f.job_id = p_job OR (f.bucket = 'media-exports' AND f.object_key = p_object)
    );
$$;

CREATE FUNCTION app_internal.cancel_media_export_request(p_session_hash TEXT, p_job UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_status TEXT;
    command_id UUID;
    request_hash TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_job IS NULL THEN
        RETURN FALSE;
    END IF;

    SELECT status INTO current_status
    FROM media_library.media_export_jobs
    WHERE id = p_job AND actor_id = actor
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    IF current_status = 'cancelled' THEN
        RETURN TRUE;
    END IF;
    IF current_status NOT IN ('queued', 'processing') THEN
        RETURN FALSE;
    END IF;

    UPDATE media_library.media_export_jobs
    SET status = 'cancelled', lease_token = NULL, lease_expires_at = NULL,
        updated_at = clock_timestamp()
    WHERE id = p_job AND actor_id = actor;

    command_id := gen_random_uuid();
    request_hash := encode(app_internal.digest(convert_to('media.export.cancel:' || p_job::TEXT,
        'UTF8'), 'sha256'), 'hex');
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, command_id, 'M02', 'media.export.cancel', request_hash, p_job);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, command_id, 'M02', 'media.export.cancel', p_job);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, command_id, 'M02', p_job, 1, 'media.export.cancelled');
    RETURN TRUE;
END;
$$;

CREATE FUNCTION app_internal.claim_expired_media_export_artifacts(p_limit INTEGER DEFAULT 100)
RETURNS TABLE(
    job_id UUID,
    part_number INTEGER,
    bucket TEXT,
    object_key TEXT,
    cleanup_token UUID
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
        RAISE EXCEPTION 'invalid cleanup batch' USING ERRCODE = '22023';
    END IF;

    RETURN QUERY
    WITH candidates AS (
        SELECT f.job_id, f.part_number
        FROM media_library.media_export_artifacts f
        WHERE f.expires_at <= clock_timestamp()
        AND EXISTS (SELECT 1 FROM media_library.media_export_jobs j
        WHERE j.id = f.job_id AND j.status IN ('completed', 'failed', 'cancelled'))
        AND (f.cleanup_lease_expires_at IS NULL OR f.cleanup_lease_expires_at <= clock_timestamp())
        ORDER BY f.expires_at, f.job_id, f.part_number
        LIMIT p_limit
        FOR UPDATE SKIP LOCKED
    ), claimed AS (
        UPDATE media_library.media_export_artifacts f
        SET cleanup_token = gen_random_uuid(),
        cleanup_lease_expires_at = clock_timestamp()+INTERVAL '5 minutes'
        FROM candidates c
        WHERE f.job_id = c.job_id AND f.part_number = c.part_number
        RETURNING f.job_id, f.part_number, f.bucket, f.object_key, f.cleanup_token
    )
    SELECT c.job_id, c.part_number, c.bucket, c.object_key::TEXT, c.cleanup_token
        FROM claimed c;
END;
$$;

CREATE FUNCTION app_internal.claim_media_export_job(p_lease_seconds INTEGER DEFAULT 60)
RETURNS TABLE(
    job_id UUID,
    actor_id UUID,
    scope TEXT,
    album_id UUID,
    media_ids UUID[],
    lease_token UUID,
    attempt_count INTEGER,
    library_cursor BIGINT,
    next_part INTEGER,
    item_count BIGINT,
    exported_count BIGINT,
    skipped_count BIGINT
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_lease_seconds IS NULL OR p_lease_seconds NOT BETWEEN 15 AND 300 THEN
        RAISE EXCEPTION 'invalid export lease duration' USING ERRCODE = '22023';
    END IF;
    RETURN QUERY
    WITH candidate AS (
        SELECT j.id, gen_random_uuid() AS new_lease FROM media_library.media_export_jobs j
        WHERE j.status = 'queued' OR (j.status = 'processing' AND j.lease_expires_at <=
        clock_timestamp())
        ORDER BY j.created_at, j.id FOR UPDATE SKIP LOCKED LIMIT 1
    )
    UPDATE media_library.media_export_jobs j
    SET status = 'processing', lease_token = c.new_lease, last_lease_token = c.new_lease,
        lease_expires_at = clock_timestamp()+make_interval(secs => p_lease_seconds),
        exported_count = CASE WHEN j.scope = 'library' THEN
    (SELECT count(*) FROM media_library.media_export_items i
        WHERE i.job_id = j.id AND i.state = 'exported') ELSE 0 END,
        skipped_count = CASE WHEN j.scope = 'library' THEN
    (SELECT count(*) FROM media_library.media_export_items i
        WHERE i.job_id = j.id AND i.state = 'skipped') ELSE 0 END,
        attempt_count = j.attempt_count+1, updated_at = clock_timestamp()
    FROM candidate c WHERE j.id = c.id
    RETURNING j.id, j.actor_id, j.scope, j.album_id, j.media_ids, j.lease_token, j.attempt_count,
        j.library_cursor,
        COALESCE((SELECT max(cp.part_number)+1 FROM media_library.media_export_part_checkpoints cp
        WHERE cp.job_id = j.id), 1), j.item_count, j.exported_count, j.skipped_count;
END;
$$;

CREATE FUNCTION app_internal.claim_media_export_orphan_cleanup(p_limit INTEGER)
RETURNS TABLE(job_id UUID, object_key UUID, cleanup_token UUID)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
        RAISE EXCEPTION 'invalid cleanup batch' USING ERRCODE = '22023';
    END IF;
    RETURN QUERY
    WITH candidates AS (
        SELECT c.job_id, c.object_key FROM media_library.media_export_orphan_cleanup c
        WHERE (c.lease_expires_at IS NULL OR c.lease_expires_at <= clock_timestamp())
        AND (c.upload_lease IS NULL OR (c.created_at <= clock_timestamp()-INTERVAL '10 minutes'
        AND NOT EXISTS (SELECT 1 FROM media_library.media_export_jobs j
        WHERE j.id = c.job_id
        AND j.status = 'processing' AND j.lease_token = c.upload_lease
        AND j.lease_expires_at > clock_timestamp())))
        AND NOT EXISTS (SELECT 1 FROM media_library.media_export_artifacts f
        WHERE f.object_key = c.object_key)
        AND NOT EXISTS (SELECT 1 FROM media_library.media_export_part_checkpoints p
        WHERE p.object_key = c.object_key)
        ORDER BY c.created_at, c.object_key FOR UPDATE SKIP LOCKED LIMIT p_limit
    )
    UPDATE media_library.media_export_orphan_cleanup c SET cleanup_token = gen_random_uuid(),
        lease_expires_at = clock_timestamp()+INTERVAL '120 seconds'
    FROM candidates x WHERE c.job_id = x.job_id AND c.object_key = x.object_key
    RETURNING c.job_id, c.object_key, c.cleanup_token;
END;
$$;

CREATE FUNCTION app_internal.commit_media_export_upload()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    DELETE FROM media_library.media_export_orphan_cleanup
    WHERE job_id = NEW.job_id AND object_key = NEW.object_key AND cleanup_token IS NULL;
    IF EXISTS (SELECT 1 FROM media_library.media_export_orphan_cleanup
        WHERE object_key = NEW.object_key)
    THEN
        RAISE EXCEPTION 'export object unavailable';
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.complete_media_export_job(
    p_job UUID,
    p_lease UUID,
    p_object UUID,
    p_byte_size BIGINT,
    p_sha256 TEXT,
    p_media_ids UUID[],
    p_expires TIMESTAMP WITH TIME ZONE
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    current_job media_library.media_export_jobs%ROWTYPE;
BEGIN
    IF p_job IS NULL OR p_lease IS NULL OR p_object IS NULL
        OR p_byte_size IS NULL OR p_byte_size NOT BETWEEN 1 AND 524288000
        OR p_sha256 IS NULL OR p_sha256 !~ '^[a-f0-9]{64}$'
        OR p_media_ids IS NULL OR cardinality(p_media_ids) NOT BETWEEN 1
        AND 65534
        OR array_position(p_media_ids, NULL) IS NOT NULL
        OR cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_media_ids) x)) <> cardinality(
        p_media_ids)
        OR p_expires IS NULL OR p_expires <= clock_timestamp()
        OR p_expires > clock_timestamp()+INTERVAL '24 hours' THEN
        RAISE EXCEPTION 'invalid media export artifact' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO current_job FROM media_library.media_export_jobs j
        WHERE j.id = p_job FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'media export lease unavailable' USING ERRCODE = '42501';
    END IF;
    IF current_job.status = 'completed' THEN
        RETURN EXISTS (
            SELECT 1 FROM media_library.media_export_artifacts f
            WHERE f.job_id = p_job AND f.bucket = 'media-exports' AND f.object_key = p_object
            AND f.byte_size = p_byte_size AND f.sha256 = p_sha256
            AND f.media_ids = p_media_ids AND f.expires_at = p_expires
        );
    END IF;
    IF current_job.status <> 'processing' OR current_job.lease_token <> p_lease
        OR current_job.lease_expires_at <= clock_timestamp()
        OR NOT (p_media_ids <@ current_job.media_ids) THEN
        RAISE EXCEPTION 'media export lease unavailable' USING ERRCODE = '42501';
    END IF;
    IF EXISTS (SELECT 1 FROM unnest(p_media_ids) x
        WHERE NOT app_internal.media_actor_can_export(current_job.actor_id, x))
        OR (current_job.scope = 'album' AND NOT EXISTS (
        SELECT 1 FROM account_platform.resources r WHERE r.id = current_job.album_id
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
        AND (r.owner_id = current_job.actor_id OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE g.resource_id = r.id AND g.grantee_id = current_job.actor_id
        AND g.revoked_at IS NULL
        AND g.role IN ('viewer', 'commenter', 'editor')
        AND (s.state = 'active' OR (s.state IN ('disconnecting', 'frozen')
        AND d.processing_until > statement_timestamp()))
    ))
    )) THEN
        RAISE EXCEPTION 'media export authorization changed' USING ERRCODE = '42501';
    END IF;
    INSERT INTO media_library.media_export_artifacts(job_id, bucket, object_key, byte_size, sha256,
        media_ids, expires_at)
    VALUES (p_job, 'media-exports', p_object, p_byte_size, p_sha256, p_media_ids, p_expires);
    UPDATE media_library.media_export_jobs SET status = 'completed', exported_count = cardinality(
        p_media_ids),
        skipped_count = item_count-cardinality(p_media_ids), completed_at = clock_timestamp(),
        updated_at = clock_timestamp(), lease_token = NULL, lease_expires_at = NULL
        WHERE id = p_job;
    RETURN TRUE;
END;
$_$;

CREATE FUNCTION app_internal.complete_media_export_library_part(
    p_job UUID,
    p_lease UUID,
    p_part INTEGER,
    p_object UUID,
    p_byte_size BIGINT,
    p_sha256 TEXT,
    p_exported_ids UUID[],
    p_skipped_ids UUID[],
    p_cursor BIGINT,
    p_expires TIMESTAMP WITH TIME ZONE
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    current_job media_library.media_export_jobs%ROWTYPE;
    prior media_library.media_export_part_checkpoints%ROWTYPE;
    expected_count BIGINT;
    current_part INTEGER;
BEGIN
    IF p_job IS NULL OR p_lease IS NULL OR p_part IS NULL OR p_part < 1
        OR p_exported_ids IS NULL OR p_skipped_ids IS NULL OR p_cursor IS NULL
        OR cardinality(p_exported_ids) > 1000 OR cardinality(p_skipped_ids) > 1000
        OR array_position(p_exported_ids, NULL) IS NOT NULL OR array_position(p_skipped_ids, NULL)
        IS NOT NULL
        OR cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_exported_ids) x)) <> cardinality(
        p_exported_ids)
        OR cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_skipped_ids) x)) <> cardinality(
        p_skipped_ids)
        OR p_exported_ids && p_skipped_ids
        OR p_expires IS NULL OR p_expires <= clock_timestamp()
        OR p_expires > clock_timestamp()+INTERVAL '24 hours'
        OR (cardinality(p_exported_ids) = 0 AND (p_object IS NOT NULL
        OR p_byte_size IS NOT NULL OR p_sha256 IS NOT NULL))
        OR (cardinality(p_exported_ids) > 0 AND (p_object IS NULL OR p_byte_size NOT BETWEEN 1
        AND 524288000
        OR p_sha256 IS NULL OR p_sha256 !~ '^[a-f0-9]{64}$')) THEN
        RAISE EXCEPTION 'invalid media export part' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO current_job FROM media_library.media_export_jobs
        WHERE id = p_job FOR UPDATE;
    IF NOT FOUND OR current_job.scope <> 'library' THEN
        RAISE EXCEPTION 'media export unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM media_library.media_export_part_checkpoints
    WHERE job_id = p_job AND part_number = p_part;
    IF FOUND THEN
        RETURN prior.cursor_after = p_cursor AND prior.object_key IS NOT DISTINCT
            FROM p_object
            AND prior.byte_size IS NOT DISTINCT FROM p_byte_size AND prior.sha256 IS NOT DISTINCT
            FROM p_sha256
            AND prior.exported_ids = p_exported_ids AND prior.skipped_ids = p_skipped_ids;
    END IF;
    IF current_job.status <> 'processing' OR current_job.lease_token <> p_lease
        OR current_job.lease_expires_at <= clock_timestamp()
        OR p_cursor <= current_job.library_cursor OR p_cursor > current_job.item_count THEN
        RAISE EXCEPTION 'media export lease unavailable' USING ERRCODE = '42501';
    END IF;
    SELECT COALESCE(max(part_number), 0)+1 INTO current_part
    FROM media_library.media_export_part_checkpoints WHERE job_id = p_job;
    IF current_part <> p_part THEN
        RAISE EXCEPTION 'media export part order conflict' USING ERRCODE = '23505';
    END IF;
    SELECT count(*) INTO expected_count FROM media_library.media_export_items i
    WHERE i.job_id = p_job AND i.ordinal > current_job.library_cursor
        AND i.ordinal <= p_cursor AND i.state = 'pending';
    IF expected_count <> cardinality(p_exported_ids)+cardinality(p_skipped_ids)
        OR (SELECT count(*) FROM media_library.media_export_items i
        WHERE i.job_id = p_job
        AND i.ordinal > current_job.library_cursor AND i.ordinal <= p_cursor
        AND i.state = 'pending'
        AND (i.media_id = ANY(p_exported_ids) OR i.media_id = ANY(p_skipped_ids))) <> expected_count
        THEN
        RAISE EXCEPTION 'media export snapshot page mismatch' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM unnest(p_exported_ids) x
        WHERE NOT app_internal.media_actor_can_export(current_job.actor_id, x)) THEN
        RAISE EXCEPTION 'media export authorization changed' USING ERRCODE = '42501';
    END IF;
    INSERT INTO media_library.media_export_part_checkpoints(job_id, part_number, cursor_after,
        object_key, byte_size,
        sha256, exported_ids, skipped_ids)
    VALUES (p_job, p_part, p_cursor, p_object, p_byte_size, p_sha256, p_exported_ids, p_skipped_ids);
    IF cardinality(p_exported_ids) > 0 THEN
        INSERT INTO media_library.media_export_artifacts(job_id, part_number, bucket, object_key,
            byte_size, sha256, media_ids, expires_at)
        VALUES (p_job, p_part, 'media-exports', p_object, p_byte_size, p_sha256, p_exported_ids,
            p_expires);
    END IF;
    UPDATE media_library.media_export_items SET state = 'exported', part_number = p_part
    WHERE job_id = p_job AND media_id = ANY(p_exported_ids) AND state = 'pending';
    UPDATE media_library.media_export_items SET state = 'skipped', part_number = p_part
    WHERE job_id = p_job AND media_id = ANY(p_skipped_ids) AND state = 'pending';
    UPDATE media_library.media_export_jobs j SET library_cursor = p_cursor,
        exported_count = (SELECT count(*) FROM media_library.media_export_items i
        WHERE i.job_id = p_job AND i.state = 'exported'),
        skipped_count = (SELECT count(*) FROM media_library.media_export_items i
        WHERE i.job_id = p_job AND i.state = 'skipped'),
        status = CASE WHEN NOT EXISTS (SELECT 1 FROM media_library.media_export_items i
        WHERE i.job_id = p_job AND i.state = 'pending') THEN 'completed'
        ELSE 'processing' END,
        completed_at = CASE WHEN NOT EXISTS (SELECT 1 FROM media_library.media_export_items i
        WHERE i.job_id = p_job AND i.state = 'pending') THEN clock_timestamp()
        ELSE NULL END,
        lease_token = CASE WHEN NOT EXISTS (SELECT 1 FROM media_library.media_export_items i
        WHERE i.job_id = p_job AND i.state = 'pending') THEN NULL ELSE p_lease END,
        lease_expires_at = CASE WHEN NOT EXISTS (SELECT 1 FROM media_library.media_export_items i
        WHERE i.job_id = p_job AND i.state = 'pending') THEN NULL ELSE clock_timestamp()+INTERVAL
        '120 seconds' END,
        updated_at = clock_timestamp() WHERE j.id = p_job;
    RETURN TRUE;
END;
$_$;

CREATE FUNCTION app_internal.create_media_export_request(
    p_session_hash TEXT,
    p_command UUID,
    p_scope TEXT,
    p_album UUID,
    p_media_ids UUID[]
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    selected_ids UUID[];
    fingerprint TEXT;
    prior app_internal.command_receipts%ROWTYPE;
    result UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_scope NOT IN ('selection', 'album', 'library')
        OR p_media_ids IS NULL THEN
        RAISE EXCEPTION 'invalid media export request' USING ERRCODE = '22023';
    END IF;

    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'media export unavailable' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_session_hash
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'media export unavailable' USING ERRCODE = '42501';
    END IF;

    IF p_scope = 'selection' THEN
        IF p_album IS NOT NULL OR cardinality(p_media_ids) NOT BETWEEN 1
            AND 100
            OR array_position(p_media_ids, NULL) IS NOT NULL
            OR cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_media_ids) x)) <> cardinality(
            p_media_ids) THEN
            RAISE EXCEPTION 'invalid media export selection' USING ERRCODE = '22023';
        END IF;
        IF EXISTS (
            SELECT 1 FROM unnest(p_media_ids) requested(id)
            WHERE NOT app_internal.media_can_download_original(p_session_hash, requested.id)
            OR EXISTS (SELECT 1 FROM account_platform.resources r WHERE r.id = requested.id
            AND r.deleted_at IS NOT NULL)
        ) THEN
            RAISE EXCEPTION 'media export unavailable' USING ERRCODE = '42501';
        END IF;
        SELECT array_agg(x ORDER BY x) INTO selected_ids FROM unnest(p_media_ids) x;
    ELSIF p_scope = 'album' THEN
        IF p_album IS NULL OR cardinality(p_media_ids) <> 0
            OR NOT EXISTS (
            SELECT 1 FROM account_platform.resources r JOIN media_library.albums a ON a.id = r.id
            WHERE r.id = p_album AND r.module = 'M02' AND r.kind = 'album'
            AND r.deleted_at IS NULL AND app_internal.can_read_resource(p_session_hash, r.id)
        ) THEN
            RAISE EXCEPTION 'media export unavailable' USING ERRCODE = '42501';
        END IF;
        SELECT array_agg(page.id ORDER BY page.id) INTO selected_ids
        FROM (
            SELECT m.id FROM media_library.album_items am
            JOIN media_library.media m ON m.id = am.media_id
            JOIN account_platform.resources r ON r.id = m.id AND r.deleted_at IS NULL
            WHERE am.album_id = p_album AND app_internal.media_can_download_original(p_session_hash,
            m.id)
            ORDER BY m.id LIMIT 1001
        ) page;
        IF COALESCE(cardinality(selected_ids), 0) = 0 THEN
            RAISE EXCEPTION 'media export unavailable' USING ERRCODE = '42501';
        END IF;
        IF cardinality(selected_ids) > 1000 THEN
            RAISE EXCEPTION 'album export exceeds bounded request size'
                USING ERRCODE = '22023';
        END IF;
    ELSE
        IF p_album IS NOT NULL OR cardinality(p_media_ids) <> 0 THEN
            RAISE EXCEPTION 'invalid library export request' USING ERRCODE = '22023';
        END IF;
        SELECT array_agg(page.id ORDER BY page.id) INTO selected_ids
        FROM (
            SELECT m.id FROM media_library.media m
            JOIN account_platform.resources r ON r.id = m.id AND r.deleted_at IS NULL
            WHERE (r.owner_id = actor OR EXISTS (
            SELECT 1 FROM account_platform.resource_grants g
            WHERE g.resource_id = r.id AND g.grantee_id = actor
            AND g.revoked_at IS NULL AND g.can_download
        ))
            AND app_internal.media_actor_can_export(actor, m.id)
            ORDER BY m.id LIMIT 65535
        ) page;
        IF COALESCE(cardinality(selected_ids), 0) = 0 THEN
            RAISE EXCEPTION 'media export unavailable' USING ERRCODE = '42501';
        END IF;
        IF cardinality(selected_ids) > 65534 THEN
            RAISE EXCEPTION 'library export exceeds ZIP32 entry capacity'
                USING ERRCODE = '22023';
        END IF;
    END IF;

    fingerprint := encode(sha256(convert_to(
        jsonb_build_array(p_scope, p_album, selected_ids)::TEXT, 'UTF8'
    )), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.export.request'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '23505';
        END IF;
        RETURN prior.result_ref;
    END IF;

    INSERT INTO media_library.media_export_jobs(actor_id, scope, album_id, media_ids, item_count)
    VALUES (actor, p_scope, p_album, selected_ids, cardinality(selected_ids))
    RETURNING id INTO result;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M02', 'media.export.request', fingerprint, result);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', 'media.export.request', result);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M02', result, 1, 'media.export.requested');
    RETURN result;
END;
$$;

CREATE FUNCTION app_internal.create_media_export_request(
    p_session_hash TEXT,
    p_command UUID,
    p_scope TEXT,
    p_album UUID,
    p_media_ids UUID[],
    p_variant_choices JSONB
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    result UUID;
    selected_ids UUID[];
    normalized_choices JSONB;
    fingerprint TEXT;
    snapshot_count BIGINT;
    prior app_internal.command_receipts%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_scope NOT IN ('selection', 'album', 'library')
        OR p_media_ids IS NULL OR p_variant_choices IS NULL
        OR jsonb_typeof(p_variant_choices) <> 'array'
        OR jsonb_array_length(p_variant_choices) > 1000 THEN
        RAISE EXCEPTION 'invalid media export request' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(p_variant_choices) choice
        WHERE jsonb_typeof(choice) <> 'object' OR NOT (choice ?& ARRAY['mediaId', 'variantId'])
        OR EXISTS (SELECT 1 FROM jsonb_object_keys(choice) KEY WHERE KEY NOT IN ('mediaId',
        'variantId'))
        OR jsonb_typeof(choice->'mediaId') <> 'string' OR jsonb_typeof(choice->'variantId') <>
        'string'
        OR choice->>'mediaId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        OR choice->>'variantId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    ) OR (SELECT count(*) FROM jsonb_array_elements(p_variant_choices)) <>
    (SELECT count(DISTINCT (choice->>'mediaId')::UUID) FROM jsonb_array_elements(p_variant_choices)
        choice) THEN
        RAISE EXCEPTION 'invalid media export variant choices' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(jsonb_object_agg(media_id::TEXT, variant_id::TEXT), '{}'::JSONB)
    INTO normalized_choices
    FROM (SELECT (choice->>'mediaId')::UUID media_id, (choice->>'variantId')::UUID variant_id
        FROM jsonb_array_elements(p_variant_choices) choice) c;

    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'media export unavailable' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = p_session_hash
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'media export unavailable' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command FOR UPDATE;
    IF FOUND THEN
        IF prior.module <> 'M02' OR prior.action <> 'media.export.request' THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '23505';
        END IF;
        SELECT j.id, j.media_ids INTO result, selected_ids FROM media_library.media_export_jobs j
        WHERE j.id = prior.result_ref AND j.actor_id = actor AND j.scope = p_scope
            AND j.album_id IS NOT DISTINCT FROM p_album;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '23505';
        END IF;
        IF p_scope = 'library' THEN
            IF cardinality(p_media_ids) <> 0 OR p_album IS NOT NULL
                OR jsonb_array_length(p_variant_choices) <> 0 THEN
                RAISE EXCEPTION 'invalid library export request' USING ERRCODE = '22023';
            END IF;
            selected_ids := '{}'::UUID[];
        ELSIF p_scope = 'selection' THEN
            IF (SELECT array_agg(x ORDER BY x) FROM unnest(p_media_ids) x) IS DISTINCT
                FROM selected_ids THEN
                RAISE EXCEPTION 'command conflict' USING ERRCODE = '23505';
            END IF;
        ELSIF cardinality(p_media_ids) <> 0 THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '23505';
        END IF;
        fingerprint := encode(sha256(convert_to(
            jsonb_build_array(p_scope, p_album, selected_ids, normalized_choices)::TEXT, 'UTF8'
        )), 'hex');
        IF prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '23505';
        END IF;
        IF EXISTS (
            SELECT 1 FROM jsonb_each_text(normalized_choices) c(media_id, variant_id)
            WHERE NOT ((c.media_id::UUID) = ANY(selected_ids)
            AND app_internal.media_can_download_original(p_session_hash, c.media_id::UUID)
            AND EXISTS (SELECT 1 FROM media_library.media_variants v
            JOIN app_internal.binary_objects b
            ON b.id = v.id AND b.purpose = 'variant'
            WHERE v.id = c.variant_id::UUID AND v.media_id = c.media_id::UUID
            AND v.state = 'ready'))
        ) THEN
            RAISE EXCEPTION 'media export variant unavailable' USING ERRCODE = '42501';
        END IF;
        RETURN result;
    END IF;

    IF p_scope = 'library' THEN
        IF p_album IS NOT NULL OR cardinality(p_media_ids) <> 0 OR jsonb_array_length(
            p_variant_choices) <> 0 THEN
            RAISE EXCEPTION 'invalid library export request' USING ERRCODE = '22023';
        END IF;
        INSERT INTO media_library.media_export_jobs(actor_id, scope, album_id, media_ids, item_count)
        VALUES (actor, 'library', NULL, '{}'::UUID[], 0) RETURNING id INTO result;
        INSERT INTO media_library.media_export_items(job_id, ordinal, media_id)
        SELECT result, row_number() OVER (ORDER BY m.id), m.id
        FROM media_library.media m JOIN account_platform.resources r ON r.id = m.id
            AND r.deleted_at IS NULL
        WHERE app_internal.media_actor_can_export(actor, m.id)
        ORDER BY m.id;
        SELECT count(*) INTO snapshot_count FROM media_library.media_export_items
            WHERE job_id = result;
        UPDATE media_library.media_export_jobs SET item_count = snapshot_count,
            status = CASE WHEN snapshot_count = 0 THEN 'completed'
            ELSE status END,
            completed_at = CASE WHEN snapshot_count = 0 THEN clock_timestamp()
            ELSE NULL END
        WHERE id = result;
        selected_ids := '{}'::UUID[];
        fingerprint := encode(sha256(convert_to(
            jsonb_build_array(p_scope, p_album, '{}'::UUID[], normalized_choices)::TEXT, 'UTF8'
        )), 'hex');
    ELSE
        result := app_internal.create_media_export_request(
            p_session_hash, p_command, p_scope, p_album, p_media_ids
        );
        SELECT media_ids INTO selected_ids FROM media_library.media_export_jobs
            WHERE id = result FOR UPDATE;
        IF EXISTS (
            SELECT 1 FROM jsonb_each_text(normalized_choices) c(media_id, variant_id)
            WHERE NOT ((c.media_id::UUID) = ANY(selected_ids)
            AND app_internal.media_can_download_original(p_session_hash, c.media_id::UUID)
            AND EXISTS (SELECT 1 FROM media_library.media_variants v
            JOIN app_internal.binary_objects b
            ON b.id = v.id AND b.purpose = 'variant'
            WHERE v.id = c.variant_id::UUID AND v.media_id = c.media_id::UUID
            AND v.state = 'ready'))
        ) THEN
            RAISE EXCEPTION 'media export variant unavailable' USING ERRCODE = '42501';
        END IF;
        fingerprint := encode(sha256(convert_to(
            jsonb_build_array(p_scope, p_album, selected_ids, normalized_choices)::TEXT, 'UTF8'
        )), 'hex');
    END IF;

    UPDATE media_library.media_export_jobs SET variant_choices = normalized_choices
        WHERE id = result;
    IF p_scope = 'library' THEN
        INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
            result_ref)
        VALUES (actor, p_command, 'M02', 'media.export.request', fingerprint, result);
        INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
            resource_id)
        VALUES (gen_random_uuid(), actor, p_command, 'M02', 'media.export.request', result);
        INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
            source_revision, event_type)
        VALUES (gen_random_uuid(), actor, p_command, 'M02', result, 1, 'media.export.requested');
    ELSE
        UPDATE app_internal.command_receipts SET request_hash = fingerprint
        WHERE actor_id = actor AND command_id = p_command;
    END IF;
    RETURN result;
END;
$_$;

CREATE FUNCTION app_internal.fail_media_export_job(p_job UUID, p_lease UUID)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    UPDATE media_library.media_export_jobs SET status = 'failed', updated_at = clock_timestamp(),
        lease_token = NULL, lease_expires_at = NULL
    WHERE id = p_job AND status = 'processing' AND lease_token = p_lease
        AND lease_expires_at > clock_timestamp()
    RETURNING TRUE;
$$;

CREATE FUNCTION app_internal.fail_media_export_library_part(
    p_job UUID,
    p_lease UUID,
    p_object UUID DEFAULT NULL::UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    current_job media_library.media_export_jobs%ROWTYPE;
BEGIN
    IF p_job IS NULL OR p_lease IS NULL THEN
        RAISE EXCEPTION 'invalid library export failure' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO current_job FROM media_library.media_export_jobs
        WHERE id = p_job FOR UPDATE;
    IF NOT FOUND OR current_job.scope <> 'library' THEN
        RETURN FALSE;
    END IF;
    IF current_job.last_lease_token IS DISTINCT FROM p_lease THEN
        RETURN FALSE;
    END IF;
    IF current_job.status = 'processing' AND current_job.lease_token = p_lease
        AND current_job.lease_expires_at > clock_timestamp() THEN
        UPDATE media_library.media_export_jobs SET status = 'failed', updated_at = clock_timestamp(),
            lease_token = NULL, lease_expires_at = NULL WHERE id = p_job;
        current_job.status := 'failed';
    ELSIF current_job.status NOT IN ('failed', 'cancelled') THEN
        RETURN FALSE;
    END IF;

    IF p_object IS NULL THEN
        RETURN TRUE;
    END IF;
    IF EXISTS (SELECT 1 FROM media_library.media_export_artifacts
        WHERE bucket = 'media-exports' AND object_key = p_object)
        OR EXISTS (SELECT 1 FROM media_library.media_export_part_checkpoints
        WHERE object_key = p_object) THEN
        RETURN FALSE;
    END IF;
    INSERT INTO media_library.media_export_orphan_cleanup(job_id, object_key)
    VALUES (p_job, p_object) ON CONFLICT (object_key) DO NOTHING;
    RETURN EXISTS (SELECT 1 FROM media_library.media_export_orphan_cleanup
        WHERE job_id = p_job AND object_key = p_object);
END;
$$;

CREATE FUNCTION app_internal.finish_expired_media_export_artifact_cleanup(
    p_job UUID,
    p_part INTEGER,
    p_token UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    removed INTEGER;
BEGIN
    DELETE FROM media_library.media_export_artifacts f
    WHERE f.job_id = p_job AND f.part_number = p_part
        AND f.expires_at <= clock_timestamp()
        AND f.cleanup_token = p_token
        AND f.cleanup_lease_expires_at > clock_timestamp();
    GET DIAGNOSTICS removed = ROW_COUNT;
    RETURN removed = 1;
END;
$$;

CREATE FUNCTION app_internal.finish_media_export_orphan_cleanup(
    p_job UUID,
    p_object UUID,
    p_token UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_job IS NULL OR p_object IS NULL OR p_token IS NULL THEN
        RAISE EXCEPTION 'invalid orphan cleanup receipt' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM media_library.media_export_artifacts
        WHERE bucket = 'media-exports' AND object_key = p_object)
        OR EXISTS (SELECT 1 FROM media_library.media_export_part_checkpoints
        WHERE object_key = p_object) THEN
        RETURN FALSE;
    END IF;
    DELETE FROM media_library.media_export_orphan_cleanup
    WHERE job_id = p_job AND object_key = p_object AND cleanup_token = p_token
        AND lease_expires_at > clock_timestamp();
    RETURN FOUND;
END;
$$;

CREATE FUNCTION app_internal.list_media_export_progress(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    scope TEXT,
    status TEXT,
    item_count BIGINT,
    exported_count BIGINT,
    skipped_count BIGINT,
    created_at TIMESTAMP WITH TIME ZONE,
    completed_at TIMESTAMP WITH TIME ZONE,
    expires_at TIMESTAMP WITH TIME ZONE,
    parts JSONB
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT j.id, j.scope,
        CASE WHEN j.status = 'completed' AND j.exported_count > 0 AND NOT EXISTS (
        SELECT 1 FROM media_library.media_export_artifacts live WHERE live.job_id = j.id
        AND live.expires_at > statement_timestamp()) THEN 'expired'
        ELSE j.status END,
        j.item_count, j.exported_count, j.skipped_count, j.created_at, j.completed_at,
        max(f.expires_at),
        COALESCE(jsonb_agg(jsonb_build_object('partNumber', f.part_number, 'expiresAt', f.expires_at)
        ORDER BY f.part_number) FILTER (WHERE f.job_id IS NOT NULL), '[]'::JSONB)
    FROM media_library.media_export_jobs j LEFT JOIN media_library.media_export_artifacts f ON f.job_id
        = j.id
    WHERE j.actor_id = app_internal.session_actor(p_session_hash)
    GROUP BY j.id ORDER BY j.created_at DESC, j.id DESC LIMIT 50;
$$;

CREATE FUNCTION app_internal.list_media_export_requests(p_session_hash TEXT)
RETURNS TABLE(
    id UUID,
    scope TEXT,
    status TEXT,
    item_count INTEGER,
    created_at TIMESTAMP WITH TIME ZONE,
    completed_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT j.id, j.scope, j.status, j.item_count, j.created_at, j.completed_at
    FROM media_library.media_export_jobs j
    WHERE j.actor_id = app_internal.session_actor(p_session_hash)
    ORDER BY j.created_at DESC, j.id DESC
    LIMIT 50;
$$;

CREATE FUNCTION app_internal.list_media_export_snapshot_page(
    p_job UUID,
    p_lease UUID,
    p_after BIGINT,
    p_limit INTEGER
)
RETURNS TABLE(ordinal BIGINT, media_id UUID)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_job IS NULL OR p_lease IS NULL OR p_after IS NULL OR p_after < 0
        OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 200 THEN
        RAISE EXCEPTION 'invalid media export page' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM media_library.media_export_jobs j
        WHERE j.id = p_job
        AND j.scope = 'library' AND j.status = 'processing' AND j.lease_token = p_lease
        AND j.lease_expires_at > clock_timestamp()) THEN
        RAISE EXCEPTION 'media export lease unavailable' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY SELECT i.ordinal, i.media_id FROM media_library.media_export_items i
    WHERE i.job_id = p_job AND i.ordinal > p_after AND i.state = 'pending'
    ORDER BY i.ordinal LIMIT p_limit;
END;
$$;

CREATE FUNCTION app_internal.list_media_export_variant_choices(
    p_session_hash TEXT,
    p_media_ids UUID[]
)
RETURNS TABLE(
    media_id UUID,
    media_title TEXT,
    variant_id UUID,
    mime_type TEXT,
    byte_size BIGINT
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_media_ids IS NULL OR cardinality(p_media_ids) > 1000
        OR array_position(p_media_ids, NULL) IS NOT NULL
        OR cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_media_ids) x)) <> cardinality(
        p_media_ids) THEN
        RAISE EXCEPTION 'invalid media export variant lookup' USING ERRCODE = '22023';
    END IF;
    IF app_internal.session_actor(p_session_hash) IS NULL THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT v.media_id, m.title, v.id, v.mime_type, v.byte_size
    FROM media_library.media_variants v
    JOIN app_internal.binary_objects b ON b.id = v.id AND b.purpose = 'variant'
    JOIN media_library.media m ON m.id = v.media_id
    WHERE v.media_id = ANY(p_media_ids) AND v.state = 'ready'
        AND app_internal.media_can_download_original(p_session_hash, v.media_id)
    ORDER BY v.media_id, v.created_at, v.id;
END;
$$;

CREATE FUNCTION app_internal.queue_media_export_orphan_cleanup(p_job UUID, p_object UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_job IS NULL OR p_object IS NULL THEN
        RAISE EXCEPTION 'invalid media export orphan' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM media_library.media_export_jobs WHERE id = p_job) THEN
        RETURN FALSE;
    END IF;
    IF EXISTS (SELECT 1 FROM media_library.media_export_artifacts
        WHERE bucket = 'media-exports' AND object_key = p_object)
        OR EXISTS (SELECT 1 FROM media_library.media_export_part_checkpoints
        WHERE object_key = p_object) THEN
        RETURN FALSE;
    END IF;
    INSERT INTO media_library.media_export_orphan_cleanup(job_id, object_key)
    VALUES (p_job, p_object) ON CONFLICT (object_key) DO NOTHING;
    RETURN EXISTS (SELECT 1 FROM media_library.media_export_orphan_cleanup
        WHERE job_id = p_job AND object_key = p_object);
END;
$$;

CREATE FUNCTION app_internal.read_media_export_artifact(p_session_hash TEXT, p_job UUID)
RETURNS TABLE(
    bucket TEXT,
    object_key UUID,
    byte_size BIGINT,
    sha256 TEXT,
    expires_at TIMESTAMP WITH TIME ZONE,
    exported_count BIGINT,
    skipped_count BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT f.bucket, f.object_key, f.byte_size, f.sha256, f.expires_at, j.exported_count, j.skipped_count
    FROM media_library.media_export_jobs j JOIN media_library.media_export_artifacts f ON f.job_id =
        j.id AND f.part_number = 0
    JOIN account_platform.accounts a ON a.id = j.actor_id AND a.state = 'active'
    WHERE j.id = p_job AND j.actor_id = app_internal.session_actor(p_session_hash)
        AND j.status = 'completed' AND f.expires_at > clock_timestamp()
        AND (j.scope <> 'album' OR app_internal.can_read_resource(p_session_hash, j.album_id))
        AND NOT EXISTS (SELECT 1 FROM unnest(f.media_ids) x
        WHERE NOT app_internal.media_can_download_original(p_session_hash, x))
$$;

CREATE FUNCTION app_internal.read_media_export_artifact_part(
    p_session_hash TEXT,
    p_job UUID,
    p_part INTEGER
)
RETURNS TABLE(
    bucket TEXT,
    object_key UUID,
    byte_size BIGINT,
    sha256 TEXT,
    expires_at TIMESTAMP WITH TIME ZONE,
    exported_count BIGINT,
    skipped_count BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT f.bucket, f.object_key, f.byte_size, f.sha256, f.expires_at, j.exported_count, j.skipped_count
    FROM media_library.media_export_jobs j JOIN media_library.media_export_artifacts f ON f.job_id =
        j.id
    JOIN account_platform.accounts a ON a.id = j.actor_id AND a.state = 'active'
    WHERE j.id = p_job AND j.scope = 'library' AND j.actor_id = app_internal.session_actor(
        p_session_hash)
        AND j.status = 'completed' AND f.part_number = p_part AND f.expires_at > clock_timestamp()
        AND NOT EXISTS (SELECT 1 FROM unnest(f.media_ids) x
        WHERE NOT app_internal.media_can_download_original(p_session_hash, x))
$$;

CREATE FUNCTION app_internal.record_media_export_progress(
    p_job UUID,
    p_lease UUID,
    p_exported BIGINT,
    p_skipped BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    requested BIGINT;
BEGIN
    SELECT item_count INTO requested FROM media_library.media_export_jobs
    WHERE id = p_job AND status = 'processing' AND lease_token = p_lease
        AND lease_expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND OR p_exported IS NULL OR p_skipped IS NULL OR p_exported < 0
        OR p_skipped < 0
        OR p_exported+p_skipped > requested THEN
        RAISE EXCEPTION 'media export lease unavailable' USING ERRCODE = '42501';
    END IF;
    UPDATE media_library.media_export_jobs SET exported_count = p_exported, skipped_count =
        p_skipped,
        lease_expires_at = clock_timestamp()+INTERVAL '120 seconds', updated_at = clock_timestamp()
    WHERE id = p_job;
    RETURN TRUE;
END;
$$;

CREATE FUNCTION app_internal.release_expired_media_export_artifact_cleanup(
    p_job UUID,
    p_part INTEGER,
    p_token UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    released INTEGER;
BEGIN
    UPDATE media_library.media_export_artifacts f
    SET cleanup_token = NULL, cleanup_lease_expires_at = NULL
    WHERE f.job_id = p_job AND f.part_number = p_part
        AND f.cleanup_token = p_token;
    GET DIAGNOSTICS released = ROW_COUNT;
    RETURN released = 1;
END;
$$;

CREATE FUNCTION app_internal.release_media_export_orphan_cleanup(
    p_job UUID,
    p_object UUID,
    p_token UUID
)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    UPDATE media_library.media_export_orphan_cleanup SET cleanup_token = NULL, lease_expires_at =
        NULL
    WHERE job_id = p_job AND object_key = p_object AND cleanup_token = p_token
    RETURNING TRUE
$$;

CREATE FUNCTION app_internal.reserve_media_export_upload(
    p_job UUID,
    p_lease UUID,
    p_object UUID
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    PERFORM 1 FROM media_library.media_export_jobs WHERE id = p_job
        AND status = 'processing' AND lease_token = p_lease AND lease_expires_at > clock_timestamp()
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'export lease unavailable';
    END IF;
    INSERT INTO media_library.media_export_orphan_cleanup(job_id, object_key, upload_lease)
    VALUES (p_job, p_object, p_lease);
END;
$$;

CREATE FUNCTION app_internal.resolve_media_export_source(
    p_job UUID,
    p_lease UUID,
    p_media UUID
)
RETURNS TABLE(
    binary_id UUID,
    bucket TEXT,
    object_key UUID,
    byte_size BIGINT,
    sha256 TEXT,
    original_name TEXT,
    mime_type TEXT,
    title TEXT,
    album_title TEXT,
    memory_date TEXT,
    tags JSONB,
    source_variant_id UUID
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT b.id, b.bucket, b.object_key, b.byte_size, b.sha256, m.original_name,
        COALESCE(v.mime_type, m.mime_type), m.title,
        CASE WHEN j.scope = 'album' AND EXISTS (
        SELECT 1 FROM account_platform.resources ar WHERE ar.id = j.album_id
        AND ar.module = 'M02'
        AND ar.kind = 'album' AND ar.deleted_at IS NULL AND ar.access_mode = 'standard'
        AND (ar.owner_id = j.actor_id OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants ag JOIN account_platform.couple_spaces s ON s.id
        = ag.space_id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE ag.resource_id = ar.id AND ag.grantee_id = j.actor_id
        AND ag.revoked_at IS NULL
        AND ag.role IN ('viewer', 'commenter', 'editor')
        AND (s.state = 'active' OR (s.state IN ('disconnecting', 'frozen')
        AND d.processing_until > statement_timestamp()))
    ))
    ) THEN (SELECT a.title FROM media_library.albums a WHERE a.id = j.album_id) END,
        CASE WHEN m.memory_date IS NULL THEN NULL ELSE to_char(m.memory_date, 'YYYY-MM-DD') END,
        COALESCE((SELECT jsonb_agg(jsonb_build_object('id', t.id, 'value', t.value)
        ORDER BY t.value COLLATE "C", t.id) FROM media_library.media_tags mt
        JOIN media_library.tags t ON t.id = mt.tag_id
        WHERE mt.media_id = m.id), '[]'::JSONB), requested.variant_id
    FROM media_library.media_export_jobs j
    JOIN account_platform.accounts account ON account.id = j.actor_id
        AND account.state = 'active'
    JOIN account_platform.resources r ON r.id = p_media AND r.module = 'M02'
        AND r.kind = 'media'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    JOIN media_library.media m ON m.id = r.id
    LEFT JOIN media_library.media_copy_sources copy ON copy.copy_id = m.id
    LEFT JOIN LATERAL (SELECT (j.variant_choices->>p_media::TEXT)::UUID variant_id) requested ON
        TRUE
    LEFT JOIN media_library.media_variants v ON v.id = requested.variant_id
        AND v.media_id = m.id AND v.state = 'ready'
    JOIN app_internal.binary_objects b ON (
        (requested.variant_id IS NULL AND b.purpose = 'original' AND (b.resource_id = m.id
        OR b.id = copy.binary_id))
        OR (requested.variant_id IS NOT NULL AND v.id IS NOT NULL AND b.id = requested.variant_id
        AND b.purpose = 'variant')
    )
    WHERE j.id = p_job AND j.status = 'processing' AND j.lease_token = p_lease
        AND j.lease_expires_at > clock_timestamp()
        AND ((j.scope = 'library' AND EXISTS (SELECT 1 FROM media_library.media_export_items i
        WHERE i.job_id = j.id AND i.media_id = p_media))
        OR (j.scope <> 'library' AND p_media = ANY(j.media_ids)))
        AND app_internal.media_actor_can_export(j.actor_id, m.id)
        AND (requested.variant_id IS NULL OR EXISTS (SELECT 1 FROM app_internal.binary_objects vb
        WHERE vb.id = requested.variant_id AND vb.resource_id = m.id
        AND vb.purpose = 'variant'))
    ORDER BY b.created_at DESC, b.id DESC LIMIT 1;
$$;
