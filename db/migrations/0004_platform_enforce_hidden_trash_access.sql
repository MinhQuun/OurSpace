-- Stage 14.08 / PO V1.0 OP-01 (2026-12-30):
-- 1. Hide trashed entries with hidden_at IS NOT NULL from M03 collections,
--    live export trashSummary, and Privacy Inspector can_restore.
-- 2. Harden app_internal.hide_trashed_item with explicit denied (42501),
--    advisory xact lock on (actor, command), and FOR SHARE account/session checks.
-- Physical purge functions remain revoked from ourspace_runtime.

CREATE OR REPLACE FUNCTION food_places.read_collections(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID := (q->>'collection')::UUID;
    result JSONB;
BEGIN
    IF target IS NULL THEN
        SELECT jsonb_build_object('lists', COALESCE(jsonb_agg(
            CASE WHEN r.deleted_at IS NULL THEN food_places.access_info(h, c.id)
            ELSE jsonb_build_object('id', c.id, 'version', r.version, 'deleted', r.deleted_at,
            'deadline', r.deleted_at+INTERVAL '30 days') END
            || jsonb_build_object('name', c.name, 'wishlist', c.is_wishlist,
            'description', c.description, 'archived', c.is_archived)
            ORDER BY c.name, c.id), '[]')) INTO result
        FROM food_places.collections c JOIN account_platform.resources r ON r.id = c.id
        WHERE app_internal.can_read_resource(h, c.id)
            OR (
                r.owner_id = actor AND r.deleted_at IS NOT NULL
                AND NOT EXISTS (
                    SELECT 1 FROM account_platform.trashed_items ti
                    WHERE ti.source_id = c.id AND ti.source_module = 'M03'
                        AND ti.hidden_at IS NOT NULL
                )
            );
        RETURN result;
    END IF;
    IF NOT app_internal.can_read_resource(h, target) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    -- Never expose raw positions or count invisible memberships.
    SELECT food_places.access_info(h, c.id) || jsonb_build_object(
        'name', c.name, 'description', c.description, 'wishlist', c.is_wishlist, 'archived', c.is_archived,
        'entries', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('place', p.id, 'name', p.name, 'branch', p.details->>
        'branch',
        'mine', e.added_by = actor, 'revision', e.revision, 'priority', e.priority, 'note', e.note)
        ORDER BY e.position)
        FROM food_places.collection_entries e JOIN food_places.places p ON p.id = e.place_id
        WHERE e.collection_id = c.id AND app_internal.can_read_resource(h, p.id)
    ), '[]')) INTO result FROM food_places.collections c WHERE c.id = target;
    IF result IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    RETURN result;
END
$$;

CREATE OR REPLACE FUNCTION app_internal.build_live_export_bundle(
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
    WHERE t.owner_id = v_actor AND t.state = 'trashed' AND t.hidden_at IS NULL;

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

CREATE OR REPLACE FUNCTION app_internal.inspect_effective_resource_access(
    p_session_hash TEXT,
    p_resource UUID
)
RETURNS TABLE(
    resource_id UUID,
    resource_version BIGINT,
    module TEXT,
    kind TEXT,
    access_mode TEXT,
    role TEXT,
    space_state TEXT,
    is_frozen BOOLEAN,
    base_read_allowed BOOLEAN,
    read_reason TEXT,
    can_view BOOLEAN,
    can_edit BOOLEAN,
    can_comment BOOLEAN,
    can_react BOOLEAN,
    can_download BOOLEAN,
    can_share BOOLEAN,
    can_export BOOLEAN,
    can_restore BOOLEAN,
    requires_domain_policy BOOLEAN,
    linked_resources_independent BOOLEAN
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH caller AS (
        SELECT app_internal.session_actor(p_session_hash) AS actor
    ),
        inspected AS (
        -- Select role and governing space_state from the SAME winning grant row
        -- so a Frozen Space's editor role can never be paired with an Active Space.
        SELECT
        r.*,
        caller.actor,
        app_internal.can_read_resource(p_session_hash, r.id) AS readable,
        CASE
        WHEN r.owner_id = caller.actor THEN 'owner'
        ELSE chosen.role
        END AS effective_role,
        CASE
        WHEN r.owner_id = caller.actor THEN owner_space.space_state
        ELSE chosen.space_state
        END AS governing_space_state
        FROM account_platform.resources r
        CROSS JOIN caller
        LEFT JOIN LATERAL (
        SELECT g.role, s.state AS space_state
        FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
        WHERE r.owner_id <> caller.actor
        AND g.resource_id = r.id
        AND g.grantee_id = caller.actor
        AND g.revoked_at IS NULL
        AND g.role IN ('editor', 'commenter', 'viewer')
        AND (
        s.state = 'active'
        OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > statement_timestamp())
    )
        ORDER BY
        (s.state = 'active') DESC,
        CASE g.role WHEN 'editor' THEN 1 WHEN 'commenter' THEN 2 ELSE 3 END,
        g.id
        LIMIT 1
    ) chosen ON TRUE
        LEFT JOIN LATERAL (
        SELECT s.state AS space_state
        FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        WHERE r.owner_id = caller.actor
        AND g.resource_id = r.id
        AND g.revoked_at IS NULL
        ORDER BY (s.state <> 'active') DESC, g.granted_at DESC, g.id
        LIMIT 1
    ) owner_space ON TRUE
        WHERE r.id = p_resource AND caller.actor IS NOT NULL
    ),
        computed AS (
        SELECT
        r.*,
        (r.governing_space_state IS NOT NULL AND r.governing_space_state <> 'active') AS frozen,
        (r.readable AND r.deleted_at IS NULL AND r.access_mode <> 'conditional') AS allow_view
        FROM inspected r
        WHERE r.owner_id = r.actor OR r.readable
    )
    SELECT
    c.id AS resource_id,
        c.version AS resource_version,
        c.module,
        c.kind,
        c.access_mode,
        c.effective_role AS role,
        c.governing_space_state AS space_state,
        c.frozen AS is_frozen,
        c.readable AS base_read_allowed,
        CASE
    WHEN c.deleted_at IS NOT NULL THEN 'source_deleted'
    WHEN c.access_mode = 'conditional' THEN 'domain_conditions_required'
    WHEN c.readable THEN 'base_acl_allowed'
    ELSE 'denied'
    END AS read_reason,
        c.allow_view AS can_view,
        (c.allow_view AND NOT c.frozen AND c.effective_role IN ('owner', 'editor')) AS can_edit,
        (c.allow_view AND NOT c.frozen AND c.effective_role IN ('owner', 'editor', 'commenter')) AS
        can_comment,
        (c.allow_view AND NOT c.frozen AND c.effective_role IN ('owner', 'editor', 'commenter')) AS
        can_react,
        -- Download and export are fail-closed (never inferred from generic grantee roles).
    (c.allow_view AND c.effective_role = 'owner') AS can_download,
        (c.owner_id = c.actor AND c.deleted_at IS NULL AND NOT c.frozen
        AND c.access_mode = 'standard') AS can_share,
        (c.allow_view AND c.effective_role = 'owner') AS can_export,
        (c.owner_id = c.actor AND c.deleted_at IS NOT NULL AND NOT c.frozen
        AND NOT EXISTS (
            SELECT 1 FROM account_platform.trashed_items ti
            WHERE ti.source_id = c.id AND ti.hidden_at IS NOT NULL
        )) AS can_restore,
        -- Publish, RSVP, Approval, Mutual Completion, Seal, Reveal require domain-specific checks.
    (c.module IN ('M01', 'M05', 'M06', 'M07', 'M08', 'M09') OR c.access_mode = 'conditional') AS
        requires_domain_policy,
        TRUE AS linked_resources_independent
    FROM computed c;
$$;

CREATE OR REPLACE FUNCTION app_internal.hide_trashed_item(
    p_session_hash TEXT,
    p_command UUID,
    p_item UUID,
    p_module TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_session_hash);
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    res UUID;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_command IS NULL OR p_item IS NULL THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(
        hashtextextended('trash_hide:' || actor::TEXT || ':' || p_command::TEXT, 0)
    );
    PERFORM 1 FROM account_platform.accounts
        WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions
        WHERE token_hash = p_session_hash AND account_id = actor
            AND revoked_at IS NULL AND expires_at > clock_timestamp()
        FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;

    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_item, p_module)::TEXT, 'UTF8')), 'hex');
    PERFORM 1 FROM account_platform.trashed_items
        WHERE id = p_item AND owner_id = actor FOR UPDATE;
    SELECT * INTO prior FROM app_internal.command_receipts
        WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M10' OR prior.action <> 'trash.item.hide'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;

    UPDATE account_platform.trashed_items t SET hidden_at = clock_timestamp()
    WHERE t.id = p_item AND t.owner_id = actor AND t.state = 'trashed'
        AND t.hidden_at IS NULL AND (p_module IS NULL OR p_module = t.source_module)
        AND app_internal.trash_item_purgeable(
            t.id, t.source_module, t.source_type, t.source_id, t.trashed_at, t.expires_at,
            CASE WHEN t.source_module = 'M09' THEN app_internal.m09_now()
                ELSE clock_timestamp() END
        )
    RETURNING t.id INTO res;
    IF res IS NULL THEN
        RAISE EXCEPTION 'item not available' USING ERRCODE = '23505';
    END IF;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M10', 'trash.item.hide', fingerprint, res);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M10', 'trash.item.hide', res);
    RETURN res;
END
$$;

REVOKE ALL ON FUNCTION app_internal.hide_trashed_item(TEXT, UUID, UUID, TEXT) FROM PUBLIC;

DO $roles$
BEGIN
    IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
        REVOKE EXECUTE ON FUNCTION app_internal.purge_trashed_item(TEXT, UUID, UUID),
            app_internal.purge_expired_trashed_items(TEXT),
            app_internal.m08_purge_trash(TEXT, UUID, UUID) FROM ourspace_runtime;
        GRANT EXECUTE ON FUNCTION app_internal.hide_trashed_item(TEXT, UUID, UUID, TEXT)
            TO ourspace_runtime;
    END IF;
END
$roles$;
