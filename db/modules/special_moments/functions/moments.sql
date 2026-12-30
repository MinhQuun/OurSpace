-- Special Moments / Moments

CREATE FUNCTION app_internal.add_collection_moment(
    p_session TEXT,
    p_command UUID,
    p_collection UUID,
    p_moment UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    target UUID;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_collection IS NULL OR p_moment IS NULL
        OR NOT app_internal.m08_can_edit(p_session, p_collection)
        OR NOT app_internal.m08_can_read_moment(p_session, p_moment) THEN
        RAISE EXCEPTION 'invalid collection membership' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_collection, p_moment)::TEXT, 'UTF8')),
        'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'collection.moment.add'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'collection command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    PERFORM app_internal.m08_lock_access(p_session, p_collection, TRUE);
    PERFORM app_internal.m08_lock_access(p_session, p_moment, FALSE);
    INSERT INTO special_moments.collection_memberships(collection_id, moment_id, added_by)
    VALUES (p_collection, p_moment, actor) ON CONFLICT DO NOTHING;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'collection.moment.add', fingerprint, p_collection);
    PERFORM app_internal.m08_audit(actor, p_command, 'collection.moment.add', p_collection);
    RETURN p_collection;
END
$$;

CREATE FUNCTION app_internal.add_moment_perspective(
    p_session TEXT,
    p_command UUID,
    p_moment UUID,
    p_body TEXT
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
    IF actor IS NULL OR p_command IS NULL OR p_moment IS NULL OR p_body IS NULL
        OR length(p_body) > 20000
        OR NOT app_internal.m08_can_read_moment(p_session, p_moment) THEN
        RAISE EXCEPTION 'invalid perspective' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_moment, p_body)::TEXT, 'UTF8')),
        'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'moment.perspective'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'perspective command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    PERFORM app_internal.m08_lock_access(p_session, p_moment, FALSE);
    INSERT INTO special_moments.moment_perspectives(moment_id, author_id, body, version)
    VALUES (p_moment, actor, p_body, 1)
    ON CONFLICT (moment_id, author_id) DO UPDATE
    SET body = EXCLUDED.body, version = special_moments.moment_perspectives.version+1, updated_at =
        clock_timestamp();
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'moment.perspective', fingerprint, p_moment);
    PERFORM app_internal.m08_audit(actor, p_command, 'moment.perspective', p_moment);
    RETURN p_moment;
END
$$;

CREATE FUNCTION app_internal.create_collection(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_title TEXT,
    p_description TEXT,
    p_shared BOOLEAN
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
        OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR COALESCE(length(p_description), 0) > 4000
        THEN
        RAISE EXCEPTION 'invalid collection' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, btrim(p_title), COALESCE(
        p_description, ''),
        COALESCE(p_shared, FALSE))::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'collection.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'collection command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF COALESCE(p_shared, FALSE) THEN
        SELECT * INTO pair FROM app_internal.m08_partner(actor);
        IF NOT FOUND THEN
            RAISE EXCEPTION 'shared collection denied' USING ERRCODE = '42501';
        END IF;
        target_space := pair.space_id;
        target_partner := pair.partner_id;
    END IF;
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (p_id, 'M08', 'collection', actor, 'standard');
    INSERT INTO special_moments.collections(id, owner_id, space_id, title, description)
    VALUES (p_id, actor, target_space, btrim(p_title), COALESCE(p_description, ''));
    IF target_partner IS NOT NULL THEN
        INSERT INTO account_platform.resource_grants(id, resource_id, granted_by, grantee_id,
            space_id, role)
        VALUES (gen_random_uuid(), p_id, actor, target_partner, target_space, 'viewer');
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'collection.create', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'collection.create', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.create_milestone(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_title TEXT,
    p_description TEXT,
    p_occurred_on DATE,
    p_anniversary UUID,
    p_shared BOOLEAN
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
        OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR COALESCE(length(p_description), 0) >
        12000
        OR ((p_occurred_on IS NULL) = (p_anniversary IS NULL))
        OR (p_anniversary IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM couple_calendar.anniversaries a
        JOIN account_platform.resources r ON r.id = a.id AND r.module = 'M05'
        AND r.kind = 'anniversary'
        AND r.deleted_at IS NULL
        WHERE a.id = p_anniversary AND app_internal.can_read_resource(p_session, a.id))) THEN
        RAISE EXCEPTION 'invalid milestone' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, btrim(p_title), COALESCE(
        p_description, ''),
        p_occurred_on, p_anniversary, COALESCE(p_shared, FALSE))::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'milestone.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'milestone command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF COALESCE(p_shared, FALSE) THEN
        SELECT * INTO pair FROM app_internal.m08_partner(actor);
        IF NOT FOUND AND COALESCE(p_shared, FALSE) THEN
            RAISE EXCEPTION 'shared milestone denied' USING ERRCODE = '42501';
        END IF;
        IF FOUND THEN
            target_space := pair.space_id;
            target_partner := pair.partner_id;
        END IF;
    END IF;
    IF p_shared AND target_partner IS NULL THEN
        RAISE EXCEPTION 'shared milestone denied' USING ERRCODE = '42501';
    END IF;
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (p_id, 'M08', 'milestone', actor, 'standard');
    INSERT INTO special_moments.milestones(id, owner_id, space_id, title, description, occurred_on,
        anniversary_id)
    VALUES (p_id, actor, target_space, btrim(p_title), COALESCE(p_description, ''), p_occurred_on,
        p_anniversary);
    IF target_partner IS NOT NULL THEN
        INSERT INTO account_platform.resource_grants(id, resource_id, granted_by, grantee_id,
            space_id, role)
        VALUES (gen_random_uuid(), p_id, actor, target_partner, target_space, 'viewer');
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'milestone.create', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'milestone.create', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.create_moment(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_title TEXT,
    p_body TEXT,
    p_occurred_on DATE,
    p_occurred_time TIME WITHOUT TIME ZONE,
    p_timezone TEXT,
    p_state TEXT,
    p_shared BOOLEAN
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
    IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_occurred_on IS NULL
        OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 160
        OR COALESCE(length(p_body), 0) > 20000 OR p_state NOT IN ('draft', 'published')
        OR (p_timezone IS NOT NULL AND (p_occurred_time IS NULL OR NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = p_timezone))) THEN
        RAISE EXCEPTION 'invalid moment' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, btrim(p_title), COALESCE(p_body,
        ''),
        p_occurred_on, p_occurred_time, p_timezone, p_state, COALESCE(p_shared, FALSE))::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'moment.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'moment command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF COALESCE(p_shared, FALSE) THEN
        SELECT * INTO pair FROM app_internal.m08_partner(actor);
        IF NOT FOUND THEN
            RAISE EXCEPTION 'shared moment denied' USING ERRCODE = '42501';
        END IF;
        target_space := pair.space_id;
        target_partner := pair.partner_id;
    END IF;
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (p_id, 'M08', 'moment', actor, 'standard');
    INSERT INTO special_moments.moments(id, owner_id, space_id, title, body, occurred_on,
        occurred_time, timezone, state)
    VALUES (p_id, actor, target_space, btrim(p_title), COALESCE(p_body, ''), p_occurred_on,
        p_occurred_time, p_timezone, p_state);
    IF target_partner IS NOT NULL THEN
        INSERT INTO account_platform.resource_grants(id, resource_id, granted_by, grantee_id,
            space_id, role)
        VALUES (gen_random_uuid(), p_id, actor, target_partner, target_space, 'viewer');
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'moment.create', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'moment.create', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.m08_can_read_moment(p_session TEXT, p_moment UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (SELECT 1 FROM special_moments.moments m
        JOIN account_platform.resources r ON r.id = m.id AND r.deleted_at IS NULL
        WHERE m.id = p_moment AND (
        m.owner_id = app_internal.session_actor(p_session)
        OR app_internal.can_read_resource(p_session, m.id)))
$$;

CREATE FUNCTION app_internal.list_milestones(p_session TEXT)
RETURNS TABLE(
    id UUID,
    owner_id UUID,
    title TEXT,
    description TEXT,
    occurred_on DATE,
    anniversary_id UUID,
    anniversary_date DATE,
    state TEXT,
    shared BOOLEAN,
    version BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.owner_id, m.title, m.description, m.occurred_on, a.id, a.original_date,
        m.state, m.space_id IS NOT NULL, m.version
    FROM special_moments.milestones m
    LEFT JOIN couple_calendar.anniversaries a ON a.id = m.anniversary_id
        AND app_internal.can_read_resource(p_session, a.id)
    WHERE app_internal.can_read_resource(p_session, m.id)
    ORDER BY COALESCE(m.occurred_on, a.original_date) DESC NULLS LAST, m.created_at DESC, m.id DESC
$$;

CREATE FUNCTION app_internal.list_moments(
    p_session TEXT,
    p_include_archived BOOLEAN DEFAULT TRUE
)
RETURNS TABLE(
    id UUID,
    owner_id UUID,
    title TEXT,
    body TEXT,
    occurred_on DATE,
    occurred_time TIME WITHOUT TIME ZONE,
    timezone TEXT,
    state TEXT,
    shared BOOLEAN,
    version BIGINT,
    created_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE,
    perspective_count BIGINT
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.owner_id, m.title, m.body, m.occurred_on, m.occurred_time, m.timezone, m.state,
        m.space_id IS NOT NULL, m.version, m.created_at, m.updated_at,
        (SELECT count(*) FROM special_moments.moment_perspectives p
        WHERE p.moment_id = m.id)
    FROM special_moments.moments m
    JOIN account_platform.resources r ON r.id = m.id AND r.deleted_at IS NULL
    WHERE (m.owner_id = app_internal.session_actor(p_session)
        OR app_internal.can_read_resource(p_session, m.id))
        AND (COALESCE(p_include_archived, TRUE) OR m.state <> 'archived')
    ORDER BY m.occurred_on DESC, m.created_at DESC, m.id DESC
$$;

CREATE FUNCTION app_internal.m08_edit_milestone(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_title TEXT,
    p_description TEXT,
    p_state TEXT,
    p_expected_version BIGINT,
    p_day DATE,
    p_source UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    item special_moments.milestones%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_expected_version IS NULL
        OR p_expected_version < 1
        OR NOT app_internal.m08_can_edit(p_session, p_id)
        OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 160
        OR COALESCE(length(p_description), 0) > 12000 OR p_state NOT IN ('draft', 'published',
        'archived') THEN
        RAISE EXCEPTION 'invalid milestone update' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, btrim(p_title), COALESCE(
        p_description, ''),
        p_state, p_expected_version, p_day, p_source)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'milestone.edit'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'milestone command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO item FROM special_moments.milestones WHERE id = p_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.m08_lock_access(p_session, p_id, TRUE);
    IF (p_day IS NULL) = (p_source IS NULL) THEN
        RAISE EXCEPTION 'choose one date' USING ERRCODE = '22023';
    END IF;
    IF p_source IS NOT NULL THEN
        PERFORM FROM account_platform.resources WHERE id = p_source
            AND module = 'M05' AND kind = 'anniversary'
            AND deleted_at IS NULL FOR SHARE;
        IF NOT FOUND OR NOT app_internal.can_read_resource(p_session, p_source) THEN
            RAISE EXCEPTION 'source unavailable' USING ERRCODE = '42501';
        END IF;
    END IF;
    IF item.version <> p_expected_version THEN
        RAISE EXCEPTION 'milestone conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE special_moments.milestones
    SET occurred_on = p_day, anniversary_id = p_source, title = btrim(p_title), description =
        COALESCE(p_description, ''), state = p_state,
        archived_at = CASE WHEN p_state = 'archived' THEN COALESCE(archived_at, clock_timestamp())
        ELSE NULL END,
        updated_at = clock_timestamp(), version = version+1
    WHERE id = p_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'milestone.edit', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'milestone.edit', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.m08_personal_history(h TEXT)
RETURNS TABLE(action TEXT, recorded_at TIMESTAMP WITH TIME ZONE)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT e.action, e.recorded_at FROM app_internal.audit_events e
    WHERE e.module = 'M08' AND e.actor_id = app_internal.session_actor(h)
        AND e.action IN ('export.create', 'backup.create', 'backup.restore', 'trash.item.create',
        'trash.item.restore',
        'capsule.ask', 'capsule.keep', 'capsule.cancel', 'capsule.open', 'capsule.archive',
        'capsule.seal.full',
        'letter.schedule', 'letter.deliver', 'letter.cancel', 'letter.open', 'moment.create',
        'moment.update',
        'moment.share', 'moment.revoke', 'moment.perspective', 'story.attach', 'story.detach',
        'item.resume')
    ORDER BY e.recorded_at DESC, e.event_id LIMIT 50
$$;

CREATE FUNCTION app_internal.m08_share_moment(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_expected BIGINT,
    p_role TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_session);
    target UUID;
    partner UUID;
    request_key TEXT;
    prior app_internal.command_receipts%ROWTYPE;
    current_rev BIGINT;
BEGIN
    IF actor IS NULL OR p_command IS NULL OR p_role IS NULL OR p_role NOT IN ('viewer', 'editor',
        'private') THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    SELECT version INTO current_rev FROM special_moments.moments WHERE id = p_id
        AND owner_id = actor FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.m08_lock_access(p_session, p_id, TRUE);
    request_key := encode(sha256(convert_to(jsonb_build_array(p_id, p_expected, p_role)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'moment.share'
            OR prior.request_hash <> request_key THEN
            RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
        END IF;
        RETURN p_id;
    END IF;
    IF current_rev IS DISTINCT FROM p_expected THEN
        RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
    END IF;
    IF p_role <> 'private' THEN
        SELECT space_id, partner_id INTO target, partner FROM app_internal.m08_partner(actor);
        IF target IS NULL OR NOT app_internal.m08_lock_pair(target) THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
    WHERE resource_id = p_id AND revoked_at IS NULL;
    IF target IS NOT NULL THEN
        INSERT INTO account_platform.resource_grants(id, resource_id, granted_by, grantee_id,
            space_id, role)
        VALUES (gen_random_uuid(), p_id, actor, partner, target, p_role);
    END IF;
    UPDATE special_moments.moments SET space_id = target, version = version+1, updated_at =
        clock_timestamp()
    WHERE id = p_id;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'moment.share', request_key, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'moment.share.' || p_role, p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.m08_story_links(h TEXT, p_id UUID)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target account_platform.resources%ROWTYPE;
    actor UUID := app_internal.session_actor(h);
BEGIN
    SELECT * INTO target FROM account_platform.resources r WHERE r.id = p_id
        AND r.module = 'M08'
        AND r.kind IN ('moment', 'milestone', 'surprise', 'letter')
        AND r.deleted_at IS NULL;
    IF NOT FOUND OR actor IS NULL OR NOT app_internal.can_read_resource(h, p_id)
        OR (target.kind = 'surprise' AND actor <> target.owner_id) THEN
        RETURN NULL;
    END IF;
    IF target.kind = 'letter' AND actor <> target.owner_id AND NOT EXISTS (
        SELECT FROM special_moments.letter_recipient_state s
        JOIN special_moments.love_letters l ON s.letter_id = l.id
        WHERE s.letter_id = p_id AND s.recipient_id = actor AND s.opened_at IS NOT NULL
        AND l.state = 'delivered' AND app_internal.m08_reveal_policy(l.space_id) = 'Allowed'
    ) THEN
        RETURN NULL;
    END IF;
    RETURN (SELECT COALESCE(jsonb_agg(jsonb_build_object('kind', l.kind, 'id', src.id,
        'ref', CASE WHEN actor = target.owner_id THEN l.link_id END,
        'label', src.label, 'preview', COALESCE(src.preview, FALSE))
        ORDER BY l.created_at, l.source_id), '[]')
        FROM special_moments.story_links l
        LEFT JOIN LATERAL app_internal.m08_source_rows(h, l.kind, l.source_id) src ON TRUE
        WHERE l.story_id = p_id AND (src.id IS NOT NULL OR actor = target.owner_id));
END
$$;

CREATE FUNCTION app_internal.m08_write_perspective(
    p_session TEXT,
    p_command UUID,
    p_moment UUID,
    p_body TEXT,
    p_expected BIGINT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    existing special_moments.moment_perspectives%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_moment IS NULL OR p_expected IS NULL
        OR p_expected < 0 OR NULLIF(btrim(p_body), '') IS NULL OR length(p_body) > 20000
        OR NOT app_internal.m08_can_read_moment(p_session, p_moment) THEN
        RAISE EXCEPTION 'invalid perspective' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_moment, p_body, p_expected)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'moment.perspective'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'perspective command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    PERFORM app_internal.m08_lock_access(p_session, p_moment, FALSE);
    SELECT * INTO existing FROM special_moments.moment_perspectives
        WHERE moment_id = p_moment AND author_id = actor;
    IF COALESCE(existing.version, 0) <> p_expected THEN
        RAISE EXCEPTION 'perspective changed' USING ERRCODE = '40001';
    END IF;
    INSERT INTO special_moments.moment_perspectives(moment_id, author_id, body, version)
    VALUES (p_moment, actor, p_body, 1)
    ON CONFLICT (moment_id, author_id) DO UPDATE
    SET body = EXCLUDED.body, version = special_moments.moment_perspectives.version+1, updated_at =
        clock_timestamp();
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'moment.perspective', fingerprint, p_moment);
    PERFORM app_internal.m08_audit(actor, p_command, 'moment.perspective', p_moment);
    RETURN p_moment;
END
$$;

CREATE FUNCTION app_internal.remove_collection_moment(
    p_session TEXT,
    p_command UUID,
    p_collection UUID,
    p_moment UUID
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
    IF actor IS NULL OR p_command IS NULL OR NOT app_internal.m08_can_edit(p_session, p_collection)
        THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_collection, p_moment)::TEXT, 'UTF8')),
        'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'collection.moment.remove'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'collection command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    PERFORM app_internal.m08_lock_access(p_session, p_collection, TRUE);
    PERFORM app_internal.m08_lock_access(p_session, p_moment, FALSE);
    DELETE FROM special_moments.collection_memberships WHERE collection_id = p_collection
        AND moment_id = p_moment;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'collection.moment.remove', fingerprint, p_collection);
    PERFORM app_internal.m08_audit(actor, p_command, 'collection.moment.remove', p_collection);
    RETURN p_collection;
END
$$;

CREATE FUNCTION app_internal.update_milestone(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_title TEXT,
    p_description TEXT,
    p_state TEXT,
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
    item special_moments.milestones%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_expected_version IS NULL
        OR p_expected_version < 1
        OR NOT app_internal.m08_can_edit(p_session, p_id)
        OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 160
        OR COALESCE(length(p_description), 0) > 12000 OR p_state NOT IN ('draft', 'published',
        'archived') THEN
        RAISE EXCEPTION 'invalid milestone update' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, btrim(p_title), COALESCE(
        p_description, ''),
        p_state, p_expected_version)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'milestone.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'milestone command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO item FROM special_moments.milestones WHERE id = p_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.m08_lock_access(p_session, p_id, TRUE);
    IF item.version <> p_expected_version THEN
        RAISE EXCEPTION 'milestone conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE special_moments.milestones
    SET title = btrim(p_title), description = COALESCE(p_description, ''), state = p_state,
        archived_at = CASE WHEN p_state = 'archived' THEN COALESCE(archived_at, clock_timestamp())
        ELSE NULL END,
        updated_at = clock_timestamp(), version = version+1
    WHERE id = p_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'milestone.update', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'milestone.update', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.update_moment(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_title TEXT,
    p_body TEXT,
    p_occurred_on DATE,
    p_occurred_time TIME WITHOUT TIME ZONE,
    p_timezone TEXT,
    p_state TEXT,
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
    item special_moments.moments%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_expected_version IS NULL
        OR p_expected_version < 1
        OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 160 OR COALESCE(length(p_body), 0) > 20000
        OR p_occurred_on IS NULL OR p_state NOT IN ('draft', 'published', 'archived')
        OR (p_state = 'archived' AND p_expected_version IS NULL)
        OR (p_timezone IS NOT NULL AND (p_occurred_time IS NULL OR NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = p_timezone))) THEN
        RAISE EXCEPTION 'invalid moment update' USING ERRCODE = '22023';
    END IF;
    IF NOT app_internal.m08_can_edit(p_session, p_id) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, btrim(p_title), COALESCE(p_body,
        ''),
        p_occurred_on, p_occurred_time, p_timezone, p_state, p_expected_version)::TEXT, 'UTF8')),
        'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'moment.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'moment command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO item FROM special_moments.moments WHERE id = p_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF item.space_id IS NOT NULL AND app_internal.lock_active_space_write(p_session, item.space_id)
        IS DISTINCT FROM actor THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.m08_lock_access(p_session, p_id, TRUE);
    IF item.version <> p_expected_version THEN
        RAISE EXCEPTION 'moment conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE special_moments.moments
    SET title = btrim(p_title), body = COALESCE(p_body, ''), occurred_on = p_occurred_on,
        occurred_time = p_occurred_time, timezone = p_timezone, state = p_state,
        archived_at = CASE WHEN p_state = 'archived' THEN COALESCE(archived_at, clock_timestamp())
        ELSE NULL END,
        updated_at = clock_timestamp(), version = version+1
    WHERE id = p_id;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'moment.update', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'moment.update', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.list_collection_moments(p_session TEXT, p_collection UUID)
RETURNS TABLE(id UUID, title TEXT, occurred_on DATE, state TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.title, m.occurred_on, m.state
    FROM special_moments.collection_memberships cm
    JOIN special_moments.moments m ON m.id = cm.moment_id
    JOIN account_platform.resources r ON r.id = m.id AND r.deleted_at IS NULL
    WHERE cm.collection_id = p_collection
        AND EXISTS (SELECT 1 FROM special_moments.collections c
        JOIN account_platform.resources cr ON cr.id = c.id AND cr.deleted_at IS NULL
        WHERE c.id = p_collection AND app_internal.can_read_resource(p_session, c.id))
        AND app_internal.m08_can_read_moment(p_session, m.id)
    ORDER BY m.occurred_on DESC, m.id
$$;

CREATE FUNCTION app_internal.list_moment_perspectives(p_session TEXT, p_moment UUID)
RETURNS TABLE(
    moment_id UUID,
    author_id UUID,
    body TEXT,
    version BIGINT,
    updated_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT p.moment_id, p.author_id, p.body, p.version, p.updated_at
    FROM special_moments.moment_perspectives p
    JOIN special_moments.moments m ON m.id = p.moment_id
    WHERE p.moment_id = p_moment AND app_internal.m08_can_read_moment(p_session, p_moment)
        AND (p.author_id IN (m.owner_id, app_internal.session_actor(p_session))
        OR m.owner_id = app_internal.session_actor(p_session))
    ORDER BY p.created_at, p.author_id
$$;

CREATE FUNCTION app_internal.m08_timeline(
    p_session TEXT,
    p_day DATE,
    p_after UUID,
    p_query TEXT,
    p_month TEXT,
    p_kind TEXT,
    p_ascending BOOLEAN,
    p_detail UUID
)
RETURNS SETOF JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    WITH visible AS (
        SELECT m.id, m.occurred_on AS day, m.title, m.body story, 'moment' kind,
        to_jsonb(m)-'space_id' AS data
        FROM special_moments.moments m
        WHERE app_internal.can_read_resource(p_session, m.id)
        AND (p_kind IN ('gallery', 'all', 'moment') OR m.state = p_kind)
        AND (p_kind NOT IN ('all', 'moment') OR m.state = 'published')
        UNION ALL
        SELECT s.id, COALESCE(s.occurred_on, s.anniversary_date), s.title, s.description,
        'milestone', to_jsonb(s)
        FROM app_internal.list_milestones(p_session) s
        WHERE p_kind IN ('all', 'milestone') AND s.state = 'published'
    ), page AS (
        SELECT * FROM visible v
        WHERE v.day IS NOT NULL AND (p_detail IS NULL OR v.id = p_detail)
        AND (p_month = '' OR LEFT(v.day::TEXT, length(p_month)) = p_month)
        AND (p_query = '' OR strpos(lower(v.title || ' ' || v.story), lower(p_query)) > 0)
        AND (p_after IS NULL OR CASE WHEN p_ascending THEN (v.day, v.id) > (p_day, p_after)
        ELSE (v.day, v.id) < (p_day, p_after) END)
        ORDER BY CASE WHEN p_ascending THEN v.day END, CASE WHEN p_ascending THEN v.id END,
        v.day DESC, v.id DESC LIMIT 13
    )
    SELECT v.data || jsonb_build_object('day', v.day, 'kind', v.kind, 'role', app_internal.m08_role(
        p_session, v.id),
        'shared', EXISTS (SELECT FROM account_platform.resource_grants g
        WHERE g.resource_id = v.id
        AND g.revoked_at IS NULL AND app_internal.m08_reveal_policy(g.space_id) = 'Allowed'))
    FROM page v
    ORDER BY CASE WHEN p_ascending THEN v.day END, CASE WHEN p_ascending THEN v.id END,
        v.day DESC, v.id DESC
$$;

CREATE FUNCTION app_internal.list_collections(p_session TEXT)
RETURNS TABLE(
    id UUID,
    owner_id UUID,
    title TEXT,
    description TEXT,
    shared BOOLEAN,
    moment_count BIGINT,
    created_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT c.id, c.owner_id, c.title, c.description, c.space_id IS NOT NULL,
        (SELECT count(*) FROM app_internal.list_collection_moments(p_session, c.id)),
        c.created_at
    FROM special_moments.collections c
    JOIN account_platform.resources r ON r.id = c.id AND r.deleted_at IS NULL
    WHERE c.owner_id = app_internal.session_actor(p_session) OR app_internal.can_read_resource(
        p_session, c.id)
    ORDER BY c.created_at DESC, c.id DESC
$$;
