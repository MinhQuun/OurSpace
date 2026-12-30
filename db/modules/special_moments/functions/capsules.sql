-- Special Moments / Capsules

CREATE FUNCTION app_internal.act_on_time_capsule(
    p_session_hash TEXT,
    p_id UUID,
    p_action TEXT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    result JSONB;
    visible JSONB;
BEGIN
    result := app_internal.m08_capsule_action_locked(p_session_hash, p_id, p_action);
    IF result IS NULL OR p_action <> 'open' OR NOT (result ? 'items') THEN
        RETURN result;
    END IF;
    SELECT jsonb_agg(CASE WHEN it->>'kind' IN ('photo', 'video') THEN
        jsonb_build_object('position', it->'position', 'kind', CASE
        WHEN app_internal.m08_open_asset(p_session_hash, p_id, (it->>'position')::INT) IS NOT NULL
        THEN it->>'kind' ELSE 'unavailable' END)
        ELSE it-'media_resource_id' END ORDER BY (it->>'position')::INT)
    INTO visible FROM jsonb_array_elements(result->'items') it;
    RETURN jsonb_set(result, '{items}', visible);
END
$$;

CREATE FUNCTION app_internal.add_capsule_collaborator(
    p_session TEXT,
    p_command UUID,
    p_capsule UUID,
    p_collaborator UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    item special_moments.time_capsules%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL OR p_collaborator IS NULL
        OR NOT app_internal.m08_capsule_writable(p_session, p_capsule) THEN
        RAISE EXCEPTION 'capsule collaborator denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO item FROM special_moments.time_capsules WHERE id = p_capsule FOR UPDATE;
    IF NOT FOUND OR item.owner_id <> actor OR p_collaborator = actor THEN
        RAISE EXCEPTION 'capsule collaborator denied' USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM account_platform.couple_memberships m
        JOIN account_platform.accounts a ON a.id = m.account_id AND a.state = 'active'
        WHERE m.space_id = item.space_id AND m.account_id = p_collaborator) THEN
        RAISE EXCEPTION 'capsule collaborator denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_capsule, p_collaborator)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'capsule.collaborator.add'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'capsule command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    INSERT INTO special_moments.time_capsule_collaborators(capsule_id, collaborator_id)
    VALUES (p_capsule, p_collaborator) ON CONFLICT DO NOTHING;
    UPDATE special_moments.time_capsules SET updated_at = clock_timestamp()
        WHERE id = p_capsule;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'capsule.collaborator.add', fingerprint, p_capsule);
    PERFORM app_internal.m08_audit(actor, p_command, 'capsule.collaborator.add', p_capsule);
    RETURN p_capsule;
END
$$;

CREATE FUNCTION app_internal.m08_capsule_space(p_id UUID)
RETURNS UUID
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE WHEN app_internal.m08_reveal_policy(c.space_id) = 'Allowed' THEN c.space_id
    WHEN NOT EXISTS (
        SELECT c.owner_id
        UNION SELECT t.collaborator_id FROM special_moments.time_capsule_collaborators t
        WHERE t.capsule_id = c.id
        EXCEPT SELECT a.account_id FROM special_moments.reconnect_consents a
        WHERE a.space_id = app_internal.m08_new_pair(c.space_id)
        AND a.resource_id = c.id AND a.revision = c.version
    ) THEN app_internal.m08_new_pair(c.space_id) END
    FROM special_moments.time_capsules c
    JOIN account_platform.resources r ON r.id = c.id AND r.deleted_at IS NULL
        AND r.access_mode = 'conditional'
    WHERE c.id = p_id AND c.state = 'sealed' AND c.cancelled_at IS NULL
        AND c.revoked_at IS NULL
        AND c.sealed_at IS NOT NULL AND c.unlock_at IS NOT NULL
        AND (c.content IS NOT NULL OR EXISTS (
        SELECT FROM special_moments.time_capsule_snapshots v
        WHERE v.capsule_id = c.id AND v.sealed_version = c.version
        AND v.original_unlock_at = c.unlock_at
        AND jsonb_array_length(v.manifest) > 0 AND v.snapshot->'items' = v.manifest
        AND v.sha256 = encode(sha256(convert_to(v.snapshot::TEXT, 'UTF8')), 'hex')
    ))
$$;

CREATE FUNCTION app_internal.confirm_capsule(
    p_session TEXT,
    p_command UUID,
    p_capsule UUID,
    p_revision BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    item special_moments.time_capsules%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL OR p_revision IS NULL
        OR p_revision < 1
        OR NOT app_internal.m08_capsule_writable(p_session, p_capsule) THEN
        RAISE EXCEPTION 'capsule confirmation denied' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO item FROM special_moments.time_capsules WHERE id = p_capsule FOR UPDATE;
    IF NOT FOUND OR item.version <> p_revision THEN
        RAISE EXCEPTION 'capsule confirmation conflict' USING ERRCODE = '40001';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_capsule, p_revision)::TEXT, 'UTF8')),
        'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'capsule.confirm'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'capsule command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN TRUE;
    END IF;
    INSERT INTO special_moments.time_capsule_confirmations(capsule_id, collaborator_id, revision)
    VALUES (p_capsule, actor, p_revision) ON CONFLICT DO NOTHING;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'capsule.confirm', fingerprint, p_capsule);
    PERFORM app_internal.m08_audit(actor, p_command, 'capsule.confirm', p_capsule);
    RETURN TRUE;
END
$$;

CREATE FUNCTION app_internal.create_capsule_draft(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_title TEXT,
    p_unlock_at TIMESTAMP WITH TIME ZONE,
    p_timezone TEXT,
    p_reveal_mode TEXT,
    p_anniversary UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    pair record;
    target_space UUID;
    target_partner UUID;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_title IS NULL
        OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR (p_unlock_at IS NULL) <> (p_timezone IS
        NULL)
        OR (p_unlock_at IS NOT NULL AND (NOT isfinite(p_unlock_at)
        OR p_unlock_at <= app_internal.m08_now()
        OR NOT EXISTS (SELECT FROM pg_catalog.pg_timezone_names WHERE name = p_timezone)))
        OR p_reveal_mode NOT IN ('secret', 'countdown')
        OR (p_anniversary IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM couple_calendar.anniversaries a
        JOIN account_platform.resources r ON r.id = a.id AND r.module = 'M05'
        AND r.kind = 'anniversary'
        AND r.deleted_at IS NULL
        WHERE a.id = p_anniversary AND app_internal.can_read_resource(p_session, a.id))) THEN
        RAISE EXCEPTION 'invalid capsule draft' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, btrim(p_title),
        extract(epoch FROM p_unlock_at), p_timezone, p_reveal_mode, p_anniversary)::TEXT, 'UTF8')),
        'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'capsule.draft.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'capsule command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO pair FROM app_internal.m08_partner(actor);
    IF NOT FOUND THEN
        RAISE EXCEPTION 'capsule space denied' USING ERRCODE = '42501';
    END IF;
    target_space := pair.space_id;
    IF app_internal.lock_active_space_write(p_session, target_space) IS DISTINCT
        FROM actor THEN
        RAISE EXCEPTION 'capsule space denied' USING ERRCODE = '42501';
    END IF;
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (p_id, 'M08', 'time_capsule', actor, 'conditional');
    INSERT INTO special_moments.time_capsules(id, owner_id, recipient_id, space_id, anniversary_id,
        title,
        content, unlock_at, timezone, reveal_mode, state, sealed_at)
    VALUES (p_id, actor, NULL, target_space, p_anniversary, btrim(p_title), NULL, p_unlock_at,
        p_timezone,
        p_reveal_mode, 'draft', NULL);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'capsule.draft.create', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'capsule.draft.create', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.fill_capsule_snapshot_hash()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    NEW.sha256 := encode(sha256(convert_to(NEW.snapshot::TEXT, 'UTF8')), 'hex');
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.guard_capsule_snapshot_row()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    RAISE EXCEPTION 'sealed capsule snapshot is immutable' USING ERRCODE = '23514';
END
$$;

CREATE FUNCTION app_internal.guard_time_capsule_snapshot()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF OLD.state IN ('draft', 'ready') THEN
        IF NEW.id <> OLD.id OR NEW.owner_id <> OLD.owner_id OR NEW.space_id <> OLD.space_id THEN
            RAISE EXCEPTION 'capsule identity is immutable' USING ERRCODE = '23514';
        END IF;
        IF OLD.cancelled_at IS NOT NULL OR OLD.revoked_at IS NOT NULL THEN
            RAISE EXCEPTION 'cancelled capsule is immutable' USING ERRCODE = '23514';
        END IF;
        NEW.updated_at := clock_timestamp();
        NEW.version := OLD.version+1;
        RETURN NEW;
    END IF;
    IF (NEW.id, NEW.owner_id, NEW.recipient_id, NEW.space_id, NEW.anniversary_id, NEW.title,
        NEW.content, NEW.unlock_at, NEW.timezone, NEW.sealed_at, NEW.cover, NEW.reveal_mode) IS
        DISTINCT FROM
    (OLD.id, OLD.owner_id, OLD.recipient_id, OLD.space_id, OLD.anniversary_id, OLD.title,
        OLD.content, OLD.unlock_at, OLD.timezone, OLD.sealed_at, OLD.cover, OLD.reveal_mode)
        OR OLD.cancelled_at IS NOT NULL OR OLD.revoked_at IS NOT NULL
        OR (OLD.opened_at IS NOT NULL AND NEW.opened_at IS DISTINCT
        FROM OLD.opened_at) THEN
        RAISE EXCEPTION 'sealed capsule is immutable' USING ERRCODE = '23514';
    END IF;
    NEW.updated_at := clock_timestamp();
    -- For legacy single-recipient capsules, reading does not change the sealed revision.
    NEW.version := CASE WHEN (to_jsonb(NEW)-ARRAY['updated_at', 'opened_at', 'archived_at'])
    = (to_jsonb(OLD)-ARRAY['updated_at', 'opened_at', 'archived_at']) THEN OLD.version
        ELSE OLD.version+1 END;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.list_my_capsules(p_session TEXT)
RETURNS TABLE(
    id UUID,
    title TEXT,
    state TEXT,
    reveal_mode TEXT,
    unlock_at TIMESTAMP WITH TIME ZONE,
    timezone TEXT,
    sealed_at TIMESTAMP WITH TIME ZONE,
    version BIGINT,
    anniversary_id UUID,
    recipient_count BIGINT,
    item_count BIGINT,
    created_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT c.id, c.title, CASE WHEN c.cancelled_at IS NOT NULL THEN 'cancelled'
    WHEN c.revoked_at IS NOT NULL THEN 'revoked' ELSE c.state END, c.reveal_mode, c.unlock_at, c.timezone,
        c.sealed_at, c.version,
        CASE WHEN app_internal.can_read_resource(p_session, c.anniversary_id) THEN c.anniversary_id
        END,
        (SELECT count(*) FROM special_moments.time_capsule_recipients r
        WHERE r.capsule_id = c.id),
        (SELECT count(*) FROM special_moments.time_capsule_items i
        WHERE i.capsule_id = c.id),
        c.created_at
    FROM special_moments.time_capsules c
    JOIN account_platform.resources r ON r.id = c.id AND r.deleted_at IS NULL
    JOIN account_platform.couple_spaces s ON s.id = c.space_id AND s.state = 'active'
    WHERE c.owner_id = app_internal.session_actor(p_session) OR
    (c.state IN ('draft', 'ready') AND EXISTS (SELECT FROM special_moments.time_capsule_collaborators
        tc
        WHERE tc.capsule_id = c.id AND tc.collaborator_id = app_internal.session_actor(p_session)))
    ORDER BY c.created_at DESC, c.id DESC
$$;

CREATE FUNCTION app_internal.m08_archive_capsule(h TEXT, cmd UUID, target UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    live UUID;
    stamp TIMESTAMPTZ;
BEGIN
    IF actor IS NULL OR target IS NULL OR cmd IS NULL THEN
        RETURN FALSE;
    END IF;
    IF NOT EXISTS (
        SELECT FROM app_internal.available_time_capsules(h, target) d
        WHERE d.opened
    ) THEN
        RETURN FALSE;
    END IF;
    PERFORM FROM special_moments.time_capsules WHERE id = target FOR UPDATE;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    live := app_internal.m08_capsule_space(target);
    IF live IS NULL OR app_internal.lock_active_space_write(h, live) IS DISTINCT
        FROM actor THEN
        RETURN FALSE;
    END IF;
    PERFORM FROM account_platform.resources WHERE id = target AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND OR NOT EXISTS (
        SELECT FROM app_internal.available_time_capsules(h, target) d
        WHERE d.opened
    ) THEN
        RETURN FALSE;
    END IF;
    stamp := app_internal.m08_now();
    UPDATE special_moments.time_capsule_recipients SET archived_at = stamp
    WHERE capsule_id = target AND recipient_id = actor AND opened_at IS NOT NULL
        AND archived_at IS NULL;
    IF NOT FOUND THEN
        UPDATE special_moments.time_capsules SET archived_at = stamp
        WHERE id = target AND recipient_id = actor AND content IS NOT NULL
            AND opened_at IS NOT NULL AND archived_at IS NULL;
        IF NOT FOUND THEN
            RETURN TRUE;
        END IF;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M08', 'capsule.archive', encode(sha256(convert_to(target::TEXT, 'UTF8')),
        'hex'), target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M08', 'capsule.archive', target);
    RETURN TRUE;
END
$$;

CREATE FUNCTION app_internal.m08_capsule_action_locked(
    p_session_hash TEXT,
    p_id UUID,
    p_action TEXT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    item special_moments.time_capsules%ROWTYPE;
    action_id UUID := gen_random_uuid();
    result JSONB;
    acted_at TIMESTAMPTZ;
    recipient_row BOOLEAN;
    snap JSONB;
    live UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RETURN NULL;
    END IF;
    IF p_action = 'open' THEN
        SELECT c.* INTO item FROM special_moments.time_capsules c
        WHERE c.id = p_id AND (EXISTS (SELECT 1 FROM special_moments.time_capsule_recipients r
            WHERE r.capsule_id = c.id AND r.recipient_id = actor) OR c.recipient_id = actor)
        FOR UPDATE;
    ELSE
        SELECT c.* INTO item FROM special_moments.time_capsules c
        WHERE c.id = p_id AND (c.owner_id = actor OR (p_action = 'cancel'
            AND EXISTS (
            SELECT FROM special_moments.time_capsule_collaborators tc
            WHERE tc.capsule_id = c.id AND tc.collaborator_id = actor))) FOR UPDATE;
    END IF;
    IF NOT FOUND OR item.state <> 'sealed' THEN
        RETURN NULL;
    END IF;
    IF p_action = 'open' THEN
        IF app_internal.m08_capsule_space(item.id) IS NULL THEN
            RETURN NULL;
        END IF;
        IF app_internal.lock_active_space_write(p_session_hash, app_internal.m08_capsule_space(item.id))
        IS DISTINCT FROM actor THEN
            RETURN NULL;
        END IF;
    ELSE
        PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
        IF NOT FOUND THEN
            RETURN NULL;
        END IF;
        PERFORM 1 FROM account_platform.sessions WHERE account_id = actor
            AND token_hash = p_session_hash
            AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
        IF NOT FOUND THEN
            RETURN NULL;
        END IF;
    END IF;
    IF app_internal.session_actor(p_session_hash) IS DISTINCT FROM actor THEN
        RETURN NULL;
    END IF;
    acted_at := app_internal.m08_now();
    CASE p_action
    WHEN 'open' THEN
    PERFORM 1 FROM account_platform.resources WHERE id = p_id AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM app_internal.available_time_capsules(p_session_hash,
        p_id))
    THEN RETURN NULL;
    END IF;
    SELECT snapshot INTO snap FROM special_moments.time_capsule_snapshots
        WHERE capsule_id = p_id;
    result := jsonb_build_object('opened', TRUE, 'title', item.title, 'content', item.content);
    IF snap IS NOT NULL THEN
        result := result || jsonb_build_object('items', COALESCE(snap->'items', '[]'::JSONB));
    END IF;
    SELECT EXISTS (SELECT 1 FROM special_moments.time_capsule_recipients r
        WHERE r.capsule_id = item.id AND r.recipient_id = actor) INTO recipient_row;
    IF recipient_row THEN
        IF EXISTS (SELECT 1 FROM special_moments.time_capsule_recipients r
            WHERE r.capsule_id = item.id AND r.recipient_id = actor
            AND r.opened_at IS NOT NULL) THEN
            RETURN result;
        END IF;
        UPDATE special_moments.time_capsule_recipients SET opened_at = acted_at
        WHERE capsule_id = item.id AND recipient_id = actor;
    ELSE
        IF item.opened_at IS NOT NULL THEN
            RETURN result;
        END IF;
        UPDATE special_moments.time_capsules SET opened_at = acted_at
            WHERE id = p_id;
    END IF;
    WHEN 'cancel' THEN
        result := '{"cancelled":true}';
        IF item.cancelled_at IS NOT NULL THEN
            RETURN result;
        END IF;
        IF item.revoked_at IS NOT NULL OR acted_at >= item.unlock_at THEN
            RETURN NULL;
        END IF;
        IF EXISTS (SELECT FROM special_moments.time_capsule_collaborators
            WHERE capsule_id = p_id) THEN
            live := app_internal.m08_capsule_space(p_id);
            IF live IS NULL OR app_internal.lock_active_space_write(p_session_hash, live) IS
                DISTINCT FROM actor
                OR NOT EXISTS (SELECT FROM special_moments.time_capsule_confirmations
                WHERE capsule_id = p_id AND collaborator_id = actor
                AND revision = item.version-1)
            THEN
                RETURN NULL;
            END IF;
            INSERT INTO special_moments.time_capsule_cancel_confirmations AS old_vote
            (capsule_id, collaborator_id, command_id, consent_space, sealed_revision)
            VALUES (p_id, actor, action_id, live, item.version)
            ON CONFLICT (capsule_id, collaborator_id) DO UPDATE
            SET command_id = EXCLUDED.command_id, consent_space = live, sealed_revision = item.version,
                confirmed_at = clock_timestamp()
            WHERE (old_vote.consent_space, old_vote.sealed_revision) IS DISTINCT
                FROM (live, item.version);
            IF EXISTS (
                SELECT item.owner_id
                UNION SELECT collaborator_id FROM special_moments.time_capsule_collaborators
                WHERE capsule_id = p_id
                EXCEPT SELECT collaborator_id FROM special_moments.time_capsule_cancel_confirmations
                WHERE capsule_id = p_id
                AND consent_space = live AND sealed_revision = item.version
            ) THEN
                RETURN jsonb_build_object('cancelled', FALSE, 'pendingConsent', TRUE);
            END IF;
        END IF;
        IF app_internal.m08_now() >= item.unlock_at THEN
            RETURN NULL;
        END IF;
        UPDATE special_moments.time_capsules SET cancelled_at = acted_at
            WHERE id = p_id;
        WHEN 'revoke' THEN
            result := '{"revoked":true}';
            IF item.revoked_at IS NOT NULL THEN
                RETURN result;
            END IF;
            IF item.cancelled_at IS NOT NULL OR EXISTS (
                SELECT FROM special_moments.time_capsule_collaborators
                WHERE capsule_id = p_id
            ) THEN
                RETURN NULL;
            END IF;
            UPDATE special_moments.time_capsules SET revoked_at = acted_at
                WHERE id = p_id;
        ELSE
            RETURN NULL;
        END CASE;
        INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
            result_ref)
        VALUES (actor, action_id, 'M08', 'capsule.' || p_action,
            encode(sha256(convert_to(p_id::TEXT || ':' || p_action, 'UTF8')), 'hex'), p_id);
        INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
            resource_id)
        VALUES (gen_random_uuid(), actor, action_id, 'M08', 'capsule.' || p_action, p_id);
        RETURN result;
        END
$$;

CREATE FUNCTION app_internal.read_my_capsule(p_session TEXT, p_capsule UUID)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'id', c.id, 'cover', c.cover, 'owner_id', c.owner_id, 'title', c.title, 'state', c.state,
        'reveal_mode', c.reveal_mode,
        'unlock_at', c.unlock_at, 'timezone', c.timezone, 'version', c.version, 'anniversary_id',
        CASE WHEN app_internal.can_read_resource(p_session, c.anniversary_id) THEN c.anniversary_id
        END,
        'sealed_at', c.sealed_at, 'cancelled_at', c.cancelled_at, 'revoked_at', c.revoked_at,
        'items', CASE WHEN c.state IN ('draft', 'ready') THEN COALESCE((
        SELECT jsonb_agg(jsonb_build_object('position', i.position, 'kind', i.kind, 'text', i.text_content,
        'media_resource_id', CASE WHEN src.allowed THEN i.media_resource_id END,
        'unavailable', i.media_resource_id IS NOT NULL AND NOT src.allowed, 'link_url', i.link_url)
        ORDER BY i.position)
        FROM special_moments.time_capsule_items i
        CROSS JOIN LATERAL (SELECT app_internal.m08_media_source(p_session, i.media_resource_id, i.kind)
        IS NOT NULL AS allowed) src
        WHERE i.capsule_id = c.id), '[]'::JSONB) ELSE '[]'::JSONB END,
        'recipients', COALESCE((SELECT jsonb_agg(r.recipient_id ORDER BY r.recipient_id)
        FROM special_moments.time_capsule_recipients r WHERE r.capsule_id = c.id), '[]'::JSONB),
        'collaborators', COALESCE((SELECT jsonb_agg(tc.collaborator_id
        ORDER BY tc.collaborator_id)
        FROM special_moments.time_capsule_collaborators tc WHERE tc.capsule_id = c.id), '[]'::JSONB),
        'confirmed_by', COALESCE((SELECT jsonb_agg(cf.collaborator_id)
        FROM special_moments.time_capsule_confirmations cf
        WHERE cf.capsule_id = c.id AND cf.revision = c.version), '[]'::JSONB),
        'confirmed_revisions', COALESCE((SELECT jsonb_agg(DISTINCT cf.revision)
        FROM special_moments.time_capsule_confirmations cf
        WHERE cf.capsule_id = c.id AND cf.revision = c.version), '[]'::JSONB))
    FROM special_moments.time_capsules c
    JOIN account_platform.resources res ON res.id = c.id AND res.deleted_at IS NULL
    JOIN account_platform.couple_spaces s ON s.id = c.space_id AND s.state = 'active'
    WHERE c.id = p_capsule AND (c.owner_id = app_internal.session_actor(p_session)
        OR c.state IN ('draft', 'ready') AND EXISTS (SELECT 1 FROM special_moments.time_capsule_collaborators
        tc
        WHERE tc.capsule_id = c.id AND tc.collaborator_id = app_internal.session_actor(p_session)))
$$;

CREATE FUNCTION app_internal.m08_capsule_layout(
    h TEXT,
    cmd UUID,
    target UUID,
    revision BIGINT,
    design TEXT,
    first_pos INTEGER,
    second_pos INTEGER
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    c special_moments.time_capsules%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    IF actor IS NULL OR cmd IS NULL OR target IS NULL OR revision IS NULL
        OR revision < 1 OR
    (design IS NOT NULL AND (design NOT IN ('paper', 'blossom', 'night')
        OR first_pos IS NOT NULL OR second_pos IS NOT NULL)) OR
    (design IS NULL AND (first_pos IS NULL OR second_pos IS NULL OR first_pos = second_pos
        OR first_pos NOT BETWEEN 0 AND 99 OR second_pos NOT BETWEEN 0
        AND 99)) THEN
        RAISE EXCEPTION 'invalid layout' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || cmd::TEXT, 0));
    SELECT * INTO c FROM special_moments.time_capsules WHERE id = target FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.m08_capsule_writable(h, target) THEN
        RAISE EXCEPTION 'draft unavailable' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(target, revision, design, first_pos,
        second_pos)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'capsule.layout'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF c.version <> revision THEN
        RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
    END IF;
    IF design IS NULL THEN
        IF (SELECT count(*) FROM special_moments.time_capsule_items
            WHERE capsule_id = target AND position IN (first_pos, second_pos)) <> 2 THEN
            RAISE EXCEPTION 'invalid order' USING ERRCODE = '22023';
        END IF;
        -- The unique constraint is immediate. Position 100 is never a client slot.
        UPDATE special_moments.time_capsule_items SET position = 100
            WHERE capsule_id = target AND position = first_pos;
        UPDATE special_moments.time_capsule_items SET position = first_pos
            WHERE capsule_id = target AND position = second_pos;
        UPDATE special_moments.time_capsule_items SET position = second_pos
            WHERE capsule_id = target AND position = 100;
    END IF;
    UPDATE special_moments.time_capsules SET cover = COALESCE(design, cover), state = 'draft'
        WHERE id = target;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M08', 'capsule.layout', fingerprint, target);
    PERFORM app_internal.m08_audit(actor, cmd, 'capsule.layout', target);
    RETURN target;
END
$$;

CREATE FUNCTION app_internal.m08_capsule_notices()
RETURNS INTEGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    job record;
    c special_moments.time_capsules%ROWTYPE;
    target UUID;
    sent INTEGER := 0;
    added INTEGER;
    v_now TIMESTAMPTZ;
BEGIN
    v_now := app_internal.m08_now();
    FOR job IN
    SELECT o.*
    FROM app_internal.outbox o
    JOIN special_moments.time_capsules t ON t.id = o.source_id
    WHERE o.source_module = 'M08' AND o.event_type = 'capsule.due'
        AND o.completed_at IS NULL
        AND (
        (o.available_at <= v_now AND t.unlock_at <= v_now)
        OR t.state <> 'sealed' OR t.cancelled_at IS NOT NULL OR t.revoked_at IS NOT NULL
        OR t.version <> o.source_revision
    )
    ORDER BY o.available_at, o.event_id
    LIMIT 50
    FOR UPDATE OF o SKIP LOCKED
    LOOP
        BEGIN
            SELECT * INTO c FROM special_moments.time_capsules WHERE id = job.source_id FOR UPDATE
                NOWAIT;
            target := app_internal.m08_capsule_space(c.id);
            IF c.version = job.source_revision AND target IS NOT NULL
                AND c.unlock_at <= app_internal.m08_now()
                AND app_internal.m08_lock_pair(target) AND target = app_internal.m08_capsule_space(c.id)
                THEN
                INSERT INTO account_platform.notifications(
                    recipient_id, space_id, notification_type, source_module, source_id,
                    title_key, body_key, link_href, priority, is_essential, dedup_key
                )
                SELECT
                m.account_id,
                    target,
                    'm08_capsule_ready',
                    'M08',
                    c.id,
                    'Có hộp thời gian đến hẹn',
                    CASE WHEN q.is_quiet THEN 'quiet.recorded' END,
                    '/special-moments/capsules/' || c.id,
                    CASE WHEN q.is_quiet THEN 'low' ELSE 'normal' END,
                    FALSE,
                    'm08:capsule:' || c.id
                FROM account_platform.couple_memberships m
                LEFT JOIN account_platform.notification_preferences p ON p.account_id = m.account_id
                CROSS JOIN LATERAL (SELECT app_internal.m09_is_quiet_hours(m.account_id, v_now) AS
                    is_quiet) q
                WHERE m.space_id = target
                    AND p.enabled IS NOT FALSE
                    AND p.type_preferences->'m08_capsule_ready' IS DISTINCT
                    FROM 'false'::JSONB
                    AND p.type_preferences->'space' IS DISTINCT FROM 'false'::JSONB
                    AND (
                    EXISTS (
                    SELECT 1 FROM special_moments.time_capsule_recipients rr
                    WHERE rr.capsule_id = c.id AND rr.recipient_id = m.account_id
                    AND rr.opened_at IS NULL
                )
                    OR (
                    c.content IS NOT NULL AND c.recipient_id = m.account_id
                    AND c.opened_at IS NULL
                    AND NOT EXISTS (
                    SELECT 1 FROM special_moments.time_capsule_recipients rr
                    WHERE rr.capsule_id = c.id
                )
                )
                )
                ON CONFLICT DO NOTHING;
                GET DIAGNOSTICS added = ROW_COUNT;
                sent := sent + added;
            END IF;
            UPDATE app_internal.outbox SET completed_at = clock_timestamp(), attempts = attempts + 1
            WHERE event_id = job.event_id;
        EXCEPTION
            WHEN OTHERS THEN
                UPDATE app_internal.outbox SET attempts = attempts + 1, available_at = app_internal.m08_now
                    () + INTERVAL '1 minute'
                WHERE event_id = job.event_id;
            END;
        END LOOP;
        RETURN sent;
    END
$$;

CREATE FUNCTION app_internal.m08_capsule_plan(
    p_session TEXT,
    p_capsule UUID,
    p_revision BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    item record;
    pin JSONB;
    plan JSONB := '[]';
BEGIN
    IF NOT EXISTS (SELECT FROM special_moments.time_capsules c
        JOIN account_platform.resources r ON r.id = c.id AND r.deleted_at IS NULL
        WHERE c.id = p_capsule AND c.owner_id = app_internal.session_actor(p_session)
        AND c.state IN ('draft', 'ready') AND c.version = p_revision
        AND c.cancelled_at IS NULL AND c.revoked_at IS NULL
        AND app_internal.m08_reveal_policy(c.space_id) = 'Allowed') THEN
        RAISE EXCEPTION 'draft unavailable' USING ERRCODE = '40001';
    END IF;
    FOR item IN SELECT * FROM special_moments.time_capsule_items
    WHERE capsule_id = p_capsule AND kind IN ('photo', 'video') ORDER BY position
    LOOP
        pin := app_internal.m08_media_source(p_session, item.media_resource_id, item.kind);
        IF pin IS NULL THEN
            RAISE EXCEPTION 'media unavailable' USING ERRCODE = '22023';
        END IF;
        plan := plan || jsonb_build_array(pin || jsonb_build_object('position', item.position));
    END LOOP;
    RETURN plan;
END
$$;

CREATE FUNCTION app_internal.m08_capsule_writable(p_session TEXT, p_capsule UUID)
RETURNS BOOLEAN
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM special_moments.time_capsules c
        JOIN account_platform.resources r ON r.id = c.id AND r.deleted_at IS NULL
        AND r.access_mode = 'conditional'
        JOIN account_platform.couple_spaces s ON s.id = c.space_id
        AND s.state = 'active'
        CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session) AS actor) a
        WHERE c.id = p_capsule AND c.state IN ('draft', 'ready') AND a.actor IS NOT NULL
        AND (c.owner_id = a.actor OR EXISTS (SELECT 1 FROM special_moments.time_capsule_collaborators
        tc
        WHERE tc.capsule_id = c.id AND tc.collaborator_id = a.actor))
        AND app_internal.lock_active_space_write(p_session, c.space_id) IS NOT DISTINCT
        FROM a.actor)
$$;

CREATE FUNCTION app_internal.m08_change_capsule(
    h TEXT,
    cmd UUID,
    target UUID,
    revision BIGINT,
    op TEXT,
    data JSONB
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    c special_moments.time_capsules%ROWTYPE;
    actor UUID := app_internal.session_actor(h);
BEGIN
    IF actor IS NULL OR cmd IS NULL OR revision IS NULL OR revision < 1 THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || cmd::TEXT, 0));
    SELECT * INTO c FROM special_moments.time_capsules WHERE id = target FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.m08_capsule_writable(h, target) THEN
        RAISE EXCEPTION 'draft unavailable' USING ERRCODE = '42501';
    END IF;
    IF c.version <> revision AND NOT EXISTS (
        SELECT FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd AND result_ref = target
    ) THEN
        RAISE EXCEPTION 'stale draft' USING ERRCODE = '40001';
    END IF;
    CASE op
    WHEN 'item' THEN
    IF data->>'kind' IN ('photo', 'video') AND
    app_internal.m08_media_source(h, (data->>'mediaResourceId')::UUID, data->>'kind') IS NULL THEN
    RAISE EXCEPTION 'source unavailable' USING ERRCODE = '42501';
    END IF;
    RETURN app_internal.set_capsule_item(h, cmd, target, (data->>'position')::INT, data->>'kind',
        data->>'text', (data->>'mediaResourceId')::UUID, data->>'linkUrl');
    WHEN 'removeItem' THEN
        RETURN app_internal.remove_capsule_item(h, cmd, target, (data->>'position')::INT);
        WHEN 'recipients' THEN
            RETURN app_internal.set_capsule_recipients(h, cmd, target,
                ARRAY(SELECT value::UUID FROM jsonb_array_elements_text(data->'recipientIds')));
            WHEN 'collaborator' THEN
                RETURN app_internal.add_capsule_collaborator(h, cmd, target, (data->>
                    'collaboratorId')::UUID);
            ELSE
                RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
            END CASE;
            END
$$;

CREATE FUNCTION app_internal.m08_checked_capsule(h TEXT, target UUID, op TEXT, verified JSONB)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    c special_moments.time_capsules%ROWTYPE;
    doc JSONB;
    visible JSONB;
    live UUID;
    actor UUID;
BEGIN
    -- The M05 compatibility endpoint cannot approve or initiate a joint cancellation.
    IF op = 'cancel' THEN
        PERFORM FROM special_moments.time_capsules WHERE id = target
            AND state = 'sealed'
            AND owner_id = app_internal.session_actor(h) FOR UPDATE;
        IF NOT FOUND OR EXISTS (SELECT FROM special_moments.time_capsule_collaborators
            WHERE capsule_id = target)
        THEN
            RETURN NULL;
        END IF;
    END IF;
    IF op IN ('cancel', 'revoke') THEN
        RETURN app_internal.act_on_time_capsule(h, target, op);
    END IF;
    actor := app_internal.session_actor(h);
    IF actor IS NULL OR op IS NULL OR op NOT IN ('prepare', 'open')
        OR target IS NULL OR verified IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT * INTO c FROM special_moments.time_capsules WHERE id = target FOR UPDATE;
    IF NOT FOUND OR c.state <> 'sealed' OR c.unlock_at > app_internal.m08_now() THEN
        RETURN NULL;
    END IF;
    live := app_internal.m08_capsule_space(target);
    IF live IS NULL OR app_internal.lock_active_space_write(h, live) IS DISTINCT
        FROM actor THEN
        RETURN NULL;
    END IF;
    PERFORM FROM account_platform.resources WHERE id = target AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    PERFORM FROM account_platform.resources WHERE id IN (
        SELECT media_resource_id FROM special_moments.time_capsule_items
        WHERE capsule_id = target
    ) ORDER BY id FOR SHARE;
    PERFORM FROM account_platform.resource_grants WHERE resource_id IN (
        SELECT media_resource_id FROM special_moments.time_capsule_items
        WHERE capsule_id = target
    ) ORDER BY id FOR SHARE;
    IF verified IS DISTINCT FROM app_internal.m08_open_plan(h, target) THEN
        RETURN NULL;
    END IF;
    IF op = 'open' THEN
        RETURN app_internal.act_on_time_capsule(h, target, 'open');
    END IF;

    -- The browser must receive the payload before it can acknowledge this open.
    -- No item IDs, source IDs, digests or file locations cross that boundary.
    SELECT snapshot INTO doc FROM special_moments.time_capsule_snapshots
        WHERE capsule_id = target;
    SELECT COALESCE(jsonb_agg(CASE WHEN i->>'kind' IN ('photo', 'video') THEN
        jsonb_build_object('position', i->'position', 'kind', CASE
        WHEN EXISTS (
        SELECT FROM jsonb_array_elements(verified) pin WHERE pin->'position' = i->'position'
    ) THEN i->>'kind' ELSE 'unavailable' END)
        ELSE i-'media_resource_id' END ORDER BY (i->>'position')::INT), '[]'::JSONB)
    INTO visible FROM jsonb_array_elements(doc->'items') i;
    RETURN jsonb_build_object('title', c.title, 'content', c.content, 'items', visible,
        'unlock_at', c.unlock_at, 'timezone', c.timezone, 'cover', c.cover);
END
$$;

CREATE FUNCTION app_internal.m08_decide_cancellation(
    h TEXT,
    cmd UUID,
    target UUID,
    expected_space UUID,
    expected_revision BIGINT,
    expected_request UUID,
    approve BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    card record;
    outcome JSONB;
    fingerprint TEXT;
    event_name TEXT;
    prior app_internal.command_receipts%ROWTYPE;
BEGIN
    IF actor IS NULL OR cmd IS NULL OR target IS NULL OR expected_space IS NULL
        OR
    expected_revision IS NULL OR approve IS NULL THEN
        RETURN NULL;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || cmd::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(target, expected_space,
        expected_revision,
        expected_request, approve)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action NOT IN ('capsule.ask', 'capsule.keep',
            'capsule.agree')
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
        END IF;
        -- Replay acknowledges the command only. The UI reloads current authorizations.
        RETURN jsonb_build_object('recorded', TRUE, 'replayed', TRUE);
    END IF;
    PERFORM FROM special_moments.time_capsules WHERE id = target AND state = 'sealed' FOR UPDATE;
    IF NOT FOUND OR app_internal.m08_capsule_space(target) IS DISTINCT
        FROM expected_space THEN
        RETURN NULL;
    END IF;
    IF NOT EXISTS (SELECT FROM app_internal.m08_cancellation_cards(h) c
        WHERE c.id = target) THEN
        RETURN NULL;
    END IF;
    IF app_internal.lock_active_space_write(h, expected_space) IS DISTINCT
        FROM actor THEN
        RETURN NULL;
    END IF;
    SELECT * INTO card FROM app_internal.m08_cancellation_cards(h) c
        WHERE c.id = target;
    IF NOT FOUND OR card.space <> expected_space OR card.revision <> expected_revision
        OR card.request_id IS DISTINCT FROM expected_request THEN
        RETURN NULL;
    END IF;
    IF approve THEN
        IF card.mine AND card.request_id IS NOT NULL THEN
            RETURN NULL;
        END IF;
        outcome := app_internal.act_on_time_capsule(h, target, 'cancel');
        IF outcome IS NULL THEN
            RETURN NULL;
        END IF;
        event_name := CASE WHEN (outcome->>'cancelled')::BOOLEAN THEN 'capsule.agree'
            ELSE 'capsule.ask' END;
    ELSE
        IF expected_request IS NULL THEN
            RETURN NULL;
        END IF;
        DELETE FROM special_moments.time_capsule_cancel_confirmations
        WHERE capsule_id = target AND consent_space = expected_space
            AND sealed_revision = expected_revision;
        IF NOT FOUND THEN
            RETURN NULL;
        END IF;
        outcome := '{"kept":true}';
        event_name := 'capsule.keep';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M08', event_name, fingerprint, target);
    PERFORM app_internal.m08_audit(actor, cmd, event_name, target);
    RETURN outcome || '{"recorded":true}'::JSONB;
END
$$;

CREATE FUNCTION app_internal.m08_guard_capsule_child()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    current_state TEXT;
BEGIN
    SELECT state INTO current_state FROM special_moments.time_capsules
    WHERE id = COALESCE(NEW.capsule_id, OLD.capsule_id) FOR UPDATE;
    IF current_state IN ('draft', 'ready') THEN
        RETURN COALESCE(NEW, OLD);
    END IF;
    IF TG_TABLE_NAME = 'time_capsule_recipients' AND TG_OP = 'UPDATE' THEN
        IF (NEW.capsule_id, NEW.recipient_id, NEW.created_at) IS NOT DISTINCT
            FROM
        (OLD.capsule_id, OLD.recipient_id, OLD.created_at)
            AND (OLD.opened_at IS NULL OR OLD.opened_at IS NOT DISTINCT
            FROM NEW.opened_at) THEN
            RETURN NEW;
        END IF;
    END IF;
    RAISE EXCEPTION 'capsule no longer editable' USING ERRCODE = '40001';
END
$$;

CREATE FUNCTION app_internal.m08_guard_capsule_cover()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF OLD.state NOT IN ('draft', 'ready') OR NEW.state NOT IN ('draft', 'ready') THEN
        RAISE EXCEPTION 'sealed' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.m08_review_capsule(
    h TEXT,
    target UUID,
    revision BIGINT,
    signature UUID DEFAULT NULL::UUID
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    c special_moments.time_capsules%ROWTYPE;
    details JSONB;
BEGIN
    IF signature IS NOT NULL THEN
        PERFORM pg_advisory_xact_lock(hashtextextended(app_internal.session_actor(h)::TEXT || ':' ||
            signature::TEXT, 0));
    END IF;
    SELECT * INTO c FROM special_moments.time_capsules WHERE id = target FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.m08_capsule_writable(h, target) THEN
        RAISE EXCEPTION 'draft unavailable' USING ERRCODE = '42501';
    END IF;
    IF c.version IS DISTINCT FROM revision THEN
        RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
    END IF;
    IF c.unlock_at IS NULL OR c.unlock_at <= app_internal.m08_now()
        OR NOT EXISTS (SELECT FROM pg_catalog.pg_timezone_names WHERE name = c.timezone)
        OR NOT EXISTS (SELECT FROM special_moments.time_capsule_items
        WHERE capsule_id = target)
        OR NOT EXISTS (SELECT FROM special_moments.time_capsule_recipients
        WHERE capsule_id = target)
        OR EXISTS (SELECT FROM special_moments.time_capsule_recipients r
        WHERE r.capsule_id = target
        AND NOT EXISTS (SELECT FROM account_platform.couple_memberships m
        JOIN account_platform.accounts a ON a.id = m.account_id AND a.state = 'active'
        WHERE m.space_id = c.space_id AND m.account_id = r.recipient_id)) THEN
        RAISE EXCEPTION 'incomplete' USING ERRCODE = '22023';
    END IF;
    details := app_internal.read_my_capsule(h, target);
    IF details IS NULL OR EXISTS (SELECT FROM jsonb_array_elements(details->'items') i
        WHERE (i->>'unavailable')::BOOLEAN) THEN
        RAISE EXCEPTION 'draft unavailable' USING ERRCODE = '42501';
    END IF;
    IF signature IS NOT NULL THEN
        PERFORM app_internal.confirm_capsule(h, signature, target, revision);
        RETURN jsonb_build_object('confirmed', TRUE);
    END IF;
    RETURN details || jsonb_build_object('state', 'ready');
END
$$;

CREATE FUNCTION app_internal.m08_schedule_capsule()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type, available_at)
    SELECT gen_random_uuid(), NEW.actor_id, NEW.command_id, 'M08', c.id, c.version, 'capsule.due', c.unlock_at
    FROM special_moments.time_capsules c WHERE c.id = NEW.result_ref
        AND c.state = 'sealed'
        AND c.revoked_at IS NULL AND c.cancelled_at IS NULL
        AND (NEW.action <> 'item.resume' OR app_internal.m08_capsule_space(c.id) IS NOT NULL)
    ON CONFLICT (source_module, source_id, source_revision, event_type) DO UPDATE
    SET actor_id = EXCLUDED.actor_id, command_id = EXCLUDED.command_id,
        available_at = EXCLUDED.available_at, completed_at = NULL
    WHERE NEW.action = 'item.resume';
    IF NOT FOUND AND NEW.action <> 'item.resume' THEN
        RAISE EXCEPTION 'missing schedule' USING ERRCODE = '40001';
    END IF;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.register_time_capsule(
    p_session_hash TEXT,
    p_command UUID,
    p_recipient UUID,
    p_anniversary UUID,
    p_title TEXT,
    p_content TEXT,
    p_unlock_at TIMESTAMP WITH TIME ZONE,
    p_timezone TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    target_space UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    capsule UUID := gen_random_uuid();
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_command IS NULL OR p_recipient IS NULL OR p_title IS NULL
        OR p_content IS NULL
        OR p_unlock_at IS NULL OR NOT isfinite(p_unlock_at) OR p_timezone IS NULL
        OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR p_title !~ '[^[:space:]]'
        OR length(p_content) > 12000 OR p_content !~ '[^[:space:]]'
        OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = p_timezone) THEN
        RAISE EXCEPTION 'invalid capsule' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    IF app_internal.session_actor(p_session_hash) IS DISTINCT FROM actor THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_recipient, p_anniversary, btrim(p_title), p_content, extract(epoch
        FROM p_unlock_at), p_timezone
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'capsule.seal'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'capsule command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT s.id INTO target_space FROM account_platform.couple_spaces s
    JOIN account_platform.couple_memberships a ON a.space_id = s.id
        AND a.account_id = actor
    JOIN account_platform.couple_memberships b ON b.space_id = s.id
        AND b.account_id = p_recipient
    JOIN account_platform.accounts partner ON partner.id = b.account_id
        AND partner.state = 'active'
    WHERE s.state = 'active' AND actor <> p_recipient;
    IF target_space IS NULL OR app_internal.lock_active_space_write(p_session_hash, target_space) IS
        DISTINCT FROM actor
        OR NOT EXISTS (SELECT 1 FROM account_platform.accounts WHERE id = p_recipient
        AND state = 'active')
        OR (p_anniversary IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM couple_calendar.anniversaries a WHERE a.id = p_anniversary
        AND app_internal.can_read_resource(p_session_hash, a.id)
    )) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_unlock_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'invalid time' USING ERRCODE = '22023';
    END IF;
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (capsule, 'M08', 'time_capsule', actor, 'conditional');
    INSERT INTO special_moments.time_capsules(
        id, owner_id, recipient_id, space_id, anniversary_id, title, content, unlock_at, timezone
    ) VALUES (capsule, actor, p_recipient, target_space, p_anniversary, btrim(p_title), p_content,
        p_unlock_at, p_timezone);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'capsule.seal', fingerprint, capsule);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M08', 'capsule.seal', capsule);
    RETURN capsule;
END
$$;

CREATE FUNCTION app_internal.remove_capsule_item(
    p_session TEXT,
    p_command UUID,
    p_capsule UUID,
    p_position INTEGER
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL OR p_position IS NULL
        OR NOT app_internal.m08_capsule_writable(p_session, p_capsule) THEN
        RAISE EXCEPTION 'capsule item denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_capsule, p_position)::TEXT, 'UTF8')),
        'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'capsule.item.remove'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'capsule command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    DELETE FROM special_moments.time_capsule_items WHERE capsule_id = p_capsule
        AND position = p_position;
    UPDATE special_moments.time_capsules SET updated_at = clock_timestamp()
        WHERE id = p_capsule;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'capsule.item.remove', fingerprint, p_capsule);
    PERFORM app_internal.m08_audit(actor, p_command, 'capsule.item.remove', p_capsule);
    RETURN p_capsule;
END
$$;

CREATE FUNCTION app_internal.set_capsule_item(
    p_session TEXT,
    p_command UUID,
    p_capsule UUID,
    p_position INTEGER,
    p_kind TEXT,
    p_text TEXT,
    p_media UUID,
    p_link TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    item_id UUID;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL OR p_position IS NULL
        OR p_position < 0 OR p_position > 99 OR p_kind NOT IN ('text', 'photo', 'video', 'link')
        OR (p_kind = 'text' AND (p_text IS NULL OR length(btrim(p_text)) = 0
        OR length(p_text) > 20000
        OR p_media IS NOT NULL OR p_link IS NOT NULL))
        OR (p_kind IN ('photo', 'video') AND (p_media IS NULL OR p_text IS NOT NULL
        OR p_link IS NOT NULL
        OR NOT app_internal.can_read_resource(p_session, p_media)))
        OR (p_kind = 'link' AND (p_link IS NULL OR p_link !~
        '^https?://[^[:space:]/?#]+[^[:space:]]*$'
        OR length(regexp_replace(p_link, '^https?://', '')) > 500
        OR p_text IS NOT NULL OR p_media IS NOT NULL))
        OR NOT app_internal.m08_capsule_writable(p_session, p_capsule) THEN
        RAISE EXCEPTION 'invalid capsule item' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_capsule, p_position, p_kind,
        p_text, p_media, p_link)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'capsule.item.set'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'capsule command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    INSERT INTO special_moments.time_capsule_items(id, capsule_id, position, kind, text_content,
        media_resource_id, link_url)
    VALUES (gen_random_uuid(), p_capsule, p_position, p_kind, p_text, p_media, p_link)
    ON CONFLICT (capsule_id, position) DO UPDATE
    SET kind = EXCLUDED.kind, text_content = EXCLUDED.text_content,
        media_resource_id = EXCLUDED.media_resource_id, link_url = EXCLUDED.link_url
    RETURNING id INTO item_id;
    UPDATE special_moments.time_capsules SET updated_at = clock_timestamp()
        WHERE id = p_capsule;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'capsule.item.set', fingerprint, p_capsule);
    PERFORM app_internal.m08_audit(actor, p_command, 'capsule.item.set', p_capsule);
    RETURN p_capsule;
END
$_$;

CREATE FUNCTION app_internal.set_capsule_recipients(
    p_session TEXT,
    p_command UUID,
    p_capsule UUID,
    p_recipients UUID[]
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    item special_moments.time_capsules%ROWTYPE;
    rid UUID;
    legacy_recipient UUID;
    recipient_count INTEGER;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL
        OR p_recipients IS NULL OR cardinality(p_recipients) > 2
        OR NOT app_internal.m08_capsule_writable(p_session, p_capsule) THEN
        RAISE EXCEPTION 'invalid capsule recipients' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO item FROM special_moments.time_capsules WHERE id = p_capsule FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'capsule denied' USING ERRCODE = '42501';
    END IF;
    IF cardinality(p_recipients) <> (SELECT count(DISTINCT x) FROM unnest(p_recipients) x) THEN
        RAISE EXCEPTION 'duplicate capsule recipient' USING ERRCODE = '22023';
    END IF;
    FOREACH rid IN ARRAY p_recipients LOOP
        IF NOT EXISTS (SELECT 1 FROM account_platform.couple_memberships m
            JOIN account_platform.accounts a ON a.id = m.account_id
            AND a.state = 'active'
            WHERE m.space_id = item.space_id AND m.account_id = rid) THEN
            RAISE EXCEPTION 'capsule recipient denied' USING ERRCODE = '42501';
        END IF;
    END LOOP;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_capsule, p_recipients)::TEXT, 'UTF8')),
        'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'capsule.recipients.set'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'capsule command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    DELETE FROM special_moments.time_capsule_recipients WHERE capsule_id = p_capsule;
    FOREACH rid IN ARRAY p_recipients LOOP
        INSERT INTO special_moments.time_capsule_recipients(capsule_id, recipient_id)
        VALUES (p_capsule, rid) ON CONFLICT DO NOTHING;
    END LOOP;
    SELECT u.x INTO legacy_recipient FROM unnest(p_recipients) AS u(x)
        WHERE u.x <> item.owner_id LIMIT 1;
    UPDATE special_moments.time_capsules SET recipient_id = legacy_recipient, updated_at =
        clock_timestamp()
    WHERE id = p_capsule;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'capsule.recipients.set', fingerprint, p_capsule);
    PERFORM app_internal.m08_audit(actor, p_command, 'capsule.recipients.set', p_capsule);
    RETURN p_capsule;
END
$$;

CREATE FUNCTION app_internal.update_capsule_draft(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_title TEXT,
    p_unlock_at TIMESTAMP WITH TIME ZONE,
    p_timezone TEXT,
    p_reveal_mode TEXT,
    p_expected_version BIGINT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    item special_moments.time_capsules%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_expected_version IS NULL
        OR p_expected_version < 1
        OR NOT app_internal.m08_capsule_writable(p_session, p_id)
        OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 160
        OR (p_unlock_at IS NULL) <> (p_timezone IS NULL)
        OR (p_unlock_at IS NOT NULL AND (NOT isfinite(p_unlock_at)
        OR p_unlock_at <= app_internal.m08_now()
        OR NOT EXISTS (SELECT FROM pg_catalog.pg_timezone_names WHERE name = p_timezone)))
        OR p_reveal_mode NOT IN ('secret', 'countdown') THEN
        RAISE EXCEPTION 'invalid capsule update' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, btrim(p_title),
        extract(epoch FROM p_unlock_at), p_timezone, p_reveal_mode, p_expected_version)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'capsule.draft.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'capsule command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO item FROM special_moments.time_capsules WHERE id = p_id FOR UPDATE;
    IF NOT FOUND OR item.state NOT IN ('draft', 'ready') OR item.version <> p_expected_version THEN
        RAISE EXCEPTION 'capsule conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE special_moments.time_capsules SET title = btrim(p_title), unlock_at = p_unlock_at,
        timezone = p_timezone, reveal_mode = p_reveal_mode, updated_at = clock_timestamp()
        WHERE id = p_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'capsule.draft.update', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'capsule.draft.update', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.available_time_capsules(
    p_session_hash TEXT,
    p_id UUID DEFAULT NULL::UUID
)
RETURNS TABLE(id UUID, anniversary_id UUID, opened BOOLEAN)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT c.id,
        CASE WHEN app_internal.can_read_resource(p_session_hash, c.anniversary_id) THEN c.anniversary_id
        END,
        (COALESCE((SELECT r.opened_at FROM special_moments.time_capsule_recipients r
        WHERE r.capsule_id = c.id AND r.recipient_id = app_internal.session_actor(p_session_hash)),
        c.opened_at) IS NOT NULL)
    FROM special_moments.time_capsules c
    JOIN account_platform.resources res ON res.id = c.id AND res.deleted_at IS NULL
        AND res.access_mode = 'conditional'
    JOIN account_platform.couple_spaces s ON s.id = app_internal.m08_capsule_space(c.id)
        AND s.state = 'active'
    JOIN account_platform.accounts a ON a.id = c.owner_id AND a.state = 'active'
    WHERE (p_id IS NULL OR c.id = p_id) AND c.cancelled_at IS NULL
        AND c.revoked_at IS NULL
        AND c.unlock_at <= app_internal.m08_now()
        AND app_internal.m08_reveal_policy(s.id) = 'Allowed'
        AND EXISTS (SELECT FROM account_platform.couple_memberships cm
        WHERE cm.space_id = s.id AND cm.account_id = app_internal.session_actor(p_session_hash))
        AND (EXISTS (SELECT 1 FROM special_moments.time_capsule_recipients r
        WHERE r.capsule_id = c.id AND r.recipient_id = app_internal.session_actor(p_session_hash))
        OR (c.content IS NOT NULL AND NOT EXISTS (SELECT 1 FROM special_moments.time_capsule_recipients
        r WHERE r.capsule_id = c.id)
        AND c.recipient_id = app_internal.session_actor(p_session_hash)))
    ORDER BY c.unlock_at, c.id
$$;

CREATE FUNCTION app_internal.m08_cancellation_cards(h TEXT)
RETURNS TABLE(
    id UUID,
    title TEXT,
    revision BIGINT,
    space UUID,
    unlock_at TIMESTAMP WITH TIME ZONE,
    joint BOOLEAN,
    request_id UUID,
    mine BOOLEAN
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH me AS (SELECT app_internal.session_actor(h) actor)
    SELECT c.id, c.title, c.version, s.id, c.unlock_at,
        EXISTS (SELECT FROM special_moments.time_capsule_collaborators tc
        WHERE tc.capsule_id = c.id),
        vote.command_id, c.owner_id = me.actor
    FROM special_moments.time_capsules c
    JOIN account_platform.couple_spaces s ON s.id = app_internal.m08_capsule_space(c.id)
        AND s.state = 'active'
    JOIN account_platform.couple_memberships m ON m.space_id = s.id
    JOIN me ON me.actor = m.account_id
    LEFT JOIN special_moments.time_capsule_cancel_confirmations vote
    ON vote.capsule_id = c.id AND vote.collaborator_id = c.owner_id
        AND vote.consent_space = s.id AND vote.sealed_revision = c.version
    WHERE c.unlock_at > app_internal.m08_now() AND app_internal.m08_reveal_policy(s.id) = 'Allowed'
        AND (c.owner_id = me.actor OR (vote.command_id IS NOT NULL
        AND EXISTS (
        SELECT FROM special_moments.time_capsule_collaborators tc
        JOIN special_moments.time_capsule_confirmations sig
        ON sig.capsule_id = tc.capsule_id AND sig.collaborator_id = tc.collaborator_id
        WHERE tc.capsule_id = c.id AND tc.collaborator_id = me.actor
        AND sig.revision = c.version-1
    )))
    ORDER BY c.unlock_at, c.id
$$;

CREATE FUNCTION app_internal.m08_pending_resume(p_session TEXT)
RETURNS TABLE(id UUID, kind TEXT, revision BIGINT, target_space UUID, confirmed BOOLEAN)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH me AS (SELECT app_internal.session_actor(p_session) actor),
        pending AS (
        SELECT l.id, 'letter' kind, l.version, l.space_id FROM special_moments.love_letters l, me
        WHERE l.author_id = me.actor AND l.state = 'scheduled' AND l.cancelled_at IS NULL
        UNION ALL SELECT s.id, 'surprise', s.version, s.space_id FROM special_moments.secret_surprises
        s, me
        WHERE s.owner_id = me.actor AND s.state = 'scheduled' AND s.cancelled_at IS NULL
        UNION ALL SELECT c.id, 'capsule', c.version, c.space_id FROM special_moments.time_capsules c,
        me
        WHERE c.state = 'sealed' AND c.cancelled_at IS NULL AND c.revoked_at IS NULL
        AND app_internal.m08_capsule_space(c.id) IS NULL
        AND (c.owner_id = me.actor OR EXISTS (
        SELECT FROM special_moments.time_capsule_collaborators t
        WHERE t.capsule_id = c.id AND t.collaborator_id = me.actor))
    )
    SELECT p.id, p.kind, p.version, app_internal.m08_new_pair(p.space_id), EXISTS (
        SELECT FROM special_moments.reconnect_consents a
        WHERE a.resource_id = p.id AND a.revision = p.version AND a.account_id = me.actor
        AND a.space_id = app_internal.m08_new_pair(p.space_id))
    FROM pending p JOIN account_platform.resources r ON r.id = p.id
        AND r.deleted_at IS NULL, me
    WHERE app_internal.m08_new_pair(p.space_id) IS NOT NULL
$$;

CREATE FUNCTION app_internal.m08_source_rows(h TEXT, k TEXT, requested UUID)
RETURNS TABLE(id UUID, label TEXT, preview BOOLEAN)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT d.id, d.title, FALSE FROM app_internal.list_diary_entries(h) d
    WHERE k = 'diary' AND requested IS NULL AND d.status <> 'trashed'
    UNION ALL
    SELECT d.id, d.title, FALSE FROM app_internal.read_diary_entry(h, requested) d
    WHERE k = 'diary' AND requested IS NOT NULL AND d.status <> 'trashed'
    UNION ALL
    SELECT b.id, b.title, FALSE FROM app_internal.list_photobooks(h) b
    WHERE k = 'photobook' AND (requested IS NULL OR b.id = requested)
    UNION ALL
    SELECT m.id, info.title, info.mime_type LIKE 'image/%' FROM media_library.media m
    CROSS JOIN LATERAL app_internal.read_media_detail(h, m.id) info
    WHERE k = 'media' AND (requested IS NULL OR m.id = requested)
    UNION ALL
    SELECT p.id, p.name, FALSE FROM food_places.places p
    WHERE k = 'place' AND (requested IS NULL OR p.id = requested) AND app_internal.can_read_resource
        (h, p.id)
    UNION ALL
    SELECT v.id, p.name || ' · ' || v.visited_on::TEXT, FALSE FROM food_places.visits v
    JOIN food_places.places p ON p.id = v.place_id
    WHERE k = 'visit' AND (requested IS NULL OR v.id = requested)
        AND app_internal.can_read_resource(h, v.id) AND app_internal.can_read_resource(h, p.id)
    UNION ALL
    SELECT t.id, t.title, FALSE FROM travel_planner.trips t
    WHERE k = 'trip' AND (requested IS NULL OR t.id = requested) AND app_internal.can_read_resource(
        h, t.id)
    UNION ALL
    SELECT a.id, a.title, FALSE FROM travel_planner.activities a
    WHERE k = 'activity' AND (requested IS NULL OR a.id = requested)
        AND app_internal.can_read_resource(h, a.id) AND app_internal.can_read_resource(h, a.trip_id)
    UNION ALL
    SELECT g.id, i.title, FALSE FROM bucket_list.goals g JOIN bucket_list.items i ON i.id = g.id
    WHERE k = 'goal' AND (requested IS NULL OR g.id = requested) AND app_internal.can_read_resource(
        h, g.id)
    UNION ALL
    SELECT a.id, a.title, FALSE FROM bucket_list.achievements a
    WHERE k = 'achievement' AND (requested IS NULL OR a.id = requested)
        AND app_internal.can_read_resource(h, COALESCE(a.goal_id, a.wish_id))
    UNION ALL
    SELECT t.id, t.title, FALSE FROM bucket_list.tasks t
    WHERE k = 'task' AND (requested IS NULL OR t.id = requested) AND app_internal.can_read_resource(
        h, t.goal_id)
    UNION ALL
    SELECT e.id, e.title, FALSE FROM budget_savings.expenses e
    WHERE k = 'expense' AND (requested IS NULL OR e.id = requested)
        AND app_internal.can_read_resource(h, e.id)
        AND (e.space_id IS NULL OR app_internal.can_read_resource(h, e.space_id))
    UNION ALL
    SELECT m.id, m.title, FALSE FROM special_moments.moments m
    WHERE k = 'moment' AND (requested IS NULL OR m.id = requested)
        AND m.state = 'published' AND app_internal.m08_can_read_moment(h, m.id)
    UNION ALL
    SELECT m.id, m.title, FALSE FROM app_internal.m08_mailbox(h) m
    WHERE k = 'letter' AND m.role = 'author' AND m.state <> 'cancelled'
        AND (requested IS NULL OR m.id = requested)
    UNION ALL
    SELECT c.id, c.title, FALSE FROM app_internal.list_my_capsules(h) c
    WHERE k = 'capsule' AND c.state IN ('draft', 'sealed') AND (requested IS NULL
        OR c.id = requested)
$$;

CREATE FUNCTION app_internal.m08_capsule_inbox(h TEXT)
RETURNS SETOF JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH viewer AS MATERIALIZED (
        SELECT app_internal.session_actor(h) actor, app_internal.m08_now() checked
    ), cards AS (
        SELECT c.unlock_at, jsonb_build_object('status', 'countdown', 'unlock_at', c.unlock_at,
        'seconds', ceil(extract(epoch FROM c.unlock_at-v.checked))) card
        FROM viewer v
        JOIN special_moments.time_capsule_recipients r ON r.recipient_id = v.actor
        JOIN special_moments.time_capsules c ON c.id = r.capsule_id
        JOIN account_platform.accounts a ON a.id = c.owner_id AND a.state = 'active'
        JOIN account_platform.couple_spaces s ON s.id = app_internal.m08_capsule_space(c.id)
        AND s.state = 'active'
        JOIN account_platform.couple_memberships m ON m.space_id = s.id
        AND m.account_id = v.actor
        WHERE c.unlock_at > v.checked AND c.reveal_mode = 'countdown'
        AND app_internal.m08_reveal_policy(s.id) = 'Allowed'
        UNION ALL
        SELECT c.unlock_at, jsonb_build_object('id', c.id, 'unlock_at', c.unlock_at,
        'status', CASE WHEN NOT d.opened THEN 'available'
        WHEN COALESCE(r.archived_at, c.archived_at) IS NOT NULL THEN 'archived'
        ELSE 'opened' END)
        || CASE WHEN d.opened THEN jsonb_build_object('title', c.title)
        ELSE '{}'::JSONB END
        FROM viewer v CROSS JOIN app_internal.available_time_capsules(h, NULL) d
        JOIN special_moments.time_capsules c ON c.id = d.id
        LEFT JOIN special_moments.time_capsule_recipients r ON r.capsule_id = c.id
        AND r.recipient_id = app_internal.session_actor(h)
        WHERE c.unlock_at <= v.checked
    )
    SELECT card FROM cards ORDER BY unlock_at, card->>'id'
$$;

CREATE FUNCTION app_internal.m08_capsule_choices(h TEXT, target UUID, term TEXT)
RETURNS TABLE(id UUID, label TEXT, kind TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT s.id, s.label, CASE WHEN s.preview THEN 'photo' ELSE 'video' END
    FROM app_internal.m08_source_rows(h, 'media', NULL) s
    WHERE (app_internal.read_my_capsule(h, target)->>'state') IN ('draft', 'ready')
        AND strpos(lower(s.label), lower(term)) > 0
        AND app_internal.m08_media_source(h, s.id, CASE WHEN s.preview THEN 'photo'
        ELSE 'video' END) IS NOT NULL
    ORDER BY lower(s.label), s.id LIMIT 50
$$;
