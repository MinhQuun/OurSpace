-- Special Moments / Delivery

CREATE FUNCTION app_internal.m08_check_seal_members()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    member UUID;
BEGIN
    FOR member IN
    SELECT recipient_id FROM special_moments.time_capsule_recipients
        WHERE capsule_id = NEW.id
    UNION SELECT collaborator_id FROM special_moments.time_capsule_collaborators
        WHERE capsule_id = NEW.id
    ORDER BY 1
    LOOP
        PERFORM FROM account_platform.accounts a JOIN account_platform.couple_memberships m ON m.account_id
            = a.id
        WHERE m.space_id = NEW.space_id AND a.id = member AND a.state = 'active' FOR SHARE OF a, m;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'draft unavailable' USING ERRCODE = '42501';
        END IF;
    END LOOP;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.m08_open_asset(
    p_session TEXT,
    p_capsule UUID,
    p_position INTEGER
)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT pin FROM app_internal.available_time_capsules(p_session, p_capsule) eligible
    JOIN special_moments.time_capsule_snapshots s ON s.capsule_id = eligible.id
    CROSS JOIN LATERAL jsonb_array_elements(s.snapshot->'media') pin
    WHERE eligible.opened AND (pin->>'position')::INTEGER = p_position
        AND pin-'position' = app_internal.m08_media_source(p_session, (pin->>'media')::UUID, pin->>
        'kind')
$$;

CREATE FUNCTION app_internal.m08_open_plan(h TEXT, target UUID)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    doc JSONB;
    pins JSONB;
    already BOOLEAN;
BEGIN
    IF target IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT a.opened, s.snapshot INTO already, doc
    FROM app_internal.available_time_capsules(h, target) a
    LEFT JOIN special_moments.time_capsule_snapshots s ON s.capsule_id = a.id;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF doc IS NULL THEN
        RETURN '[]'::JSONB;
    END IF;
    SELECT COALESCE(jsonb_agg(pin ORDER BY (pin->>'position')::INT), '[]'::JSONB) INTO pins
    FROM jsonb_array_elements(doc->'media') pin
    WHERE pin-'position' = app_internal.m08_media_source(h, (pin->>'media')::UUID, pin->>'kind');
    IF NOT already AND pins = '[]'::JSONB AND NOT EXISTS (
        SELECT FROM jsonb_array_elements(doc->'items') i WHERE i->>'kind' IN ('text', 'link')
    ) THEN
        RETURN NULL;
    END IF;
    RETURN pins;
END
$$;

CREATE FUNCTION app_internal.m08_reveal_due(p_id UUID, v BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    item special_moments.secret_surprises;
    cmd UUID;
BEGIN
    SELECT * INTO item FROM special_moments.secret_surprises WHERE id = p_id FOR UPDATE;
    IF NOT FOUND OR item.state <> 'scheduled' OR item.version <> v
        OR item.cancelled_at IS NOT NULL
        OR item.reveal_at > app_internal.m08_now() THEN
        RETURN FALSE;
    END IF;
    IF NOT app_internal.m08_lock_pair(item.space_id)
        OR app_internal.m08_member_space(item.owner_id, item.recipient_id) IS DISTINCT
        FROM item.space_id
    THEN
        RETURN FALSE;
    END IF;
    PERFORM FROM account_platform.resources WHERE id = p_id AND owner_id = item.owner_id
        AND deleted_at IS NULL AND module = 'M08' AND kind = 'surprise' FOR UPDATE;
    IF NOT FOUND OR EXISTS (SELECT FROM account_platform.resource_grants
        WHERE resource_id = p_id AND revoked_at IS NOT NULL) THEN
        RETURN FALSE;
    END IF;
    SELECT event_id INTO cmd FROM app_internal.outbox WHERE source_module = 'M08'
        AND source_id = p_id
        AND source_revision = v AND event_type = 'surprise.due' AND completed_at IS NULL;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    UPDATE special_moments.secret_surprises SET state = 'revealed', revealed_at = app_internal.m08_now
        (),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_id;
    INSERT INTO account_platform.resource_grants(id, resource_id, granted_by, grantee_id, space_id,
        role)
    VALUES (gen_random_uuid(), p_id, item.owner_id, item.recipient_id, item.space_id, 'viewer');
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (item.owner_id, cmd, 'M08', 'surprise.reveal',
        encode(sha256(convert_to(jsonb_build_array(p_id, v)::TEXT, 'UTF8')), 'hex'), p_id);
    PERFORM app_internal.m08_audit(item.owner_id, cmd, 'surprise.reveal', p_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), item.owner_id, cmd, 'M08', p_id, v+1, 'surprise.revealed');
    RETURN TRUE;
END
$$;

CREATE FUNCTION app_internal.m08_seal_verified(
    p_session TEXT,
    p_command UUID,
    p_capsule UUID,
    p_confirmed BOOLEAN,
    p_revision BIGINT,
    p_plan JSONB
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
    manifest JSONB;
    snap JSONB;
    new_version BIGINT;
    recipients JSONB;
    legacy_recipient UUID;
    recipient_count INTEGER;
    item_count INTEGER;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL OR p_confirmed IS DISTINCT
        FROM TRUE
        OR p_revision IS NULL OR p_plan IS NULL THEN
        RAISE EXCEPTION 'capsule seal denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_capsule, p_revision, TRUE)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'capsule.seal.full'
            OR prior.request_hash <> fingerprint
            OR NOT EXISTS (SELECT FROM special_moments.time_capsules c
            JOIN account_platform.resources res ON res.id = c.id AND res.deleted_at IS NULL
            WHERE c.id = p_capsule AND c.owner_id = actor AND c.state = 'sealed'
            AND c.revoked_at IS NULL
            AND c.cancelled_at IS NULL AND app_internal.m08_capsule_space(c.id) IS NOT NULL) THEN
            RAISE EXCEPTION 'capsule command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO item FROM special_moments.time_capsules WHERE id = p_capsule FOR UPDATE;
    IF NOT FOUND OR item.owner_id <> actor OR item.state NOT IN ('draft', 'ready')
        OR NOT app_internal.m08_capsule_writable(p_session, p_capsule)
        OR app_internal.m08_reveal_policy(item.space_id) <> 'Allowed' THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF item.version <> p_revision THEN
        RAISE EXCEPTION 'stale' USING ERRCODE = '40001';
    END IF;
    IF item.unlock_at IS NULL OR NOT isfinite(item.unlock_at) OR item.unlock_at <= app_internal.m08_now
        ()
        OR NOT EXISTS (SELECT FROM pg_catalog.pg_timezone_names WHERE name = item.timezone)
        OR (item.anniversary_id IS NOT NULL AND NOT app_internal.can_read_resource(p_session, item.anniversary_id))
        THEN
        RAISE EXCEPTION 'invalid seal' USING ERRCODE = '22023';
    END IF;
    PERFORM FROM account_platform.resources WHERE id IN (
        SELECT media_resource_id FROM special_moments.time_capsule_items
        WHERE capsule_id = p_capsule
    ) ORDER BY id FOR SHARE;
    PERFORM FROM account_platform.resource_grants WHERE resource_id IN (
        SELECT media_resource_id FROM special_moments.time_capsule_items
        WHERE capsule_id = p_capsule
    ) ORDER BY id FOR SHARE;
    IF p_plan IS DISTINCT FROM app_internal.m08_capsule_plan(p_session, p_capsule, p_revision) THEN
        RAISE EXCEPTION 'media changed' USING ERRCODE = '40001';
    END IF;
    IF EXISTS (SELECT FROM special_moments.time_capsule_recipients rr
        WHERE rr.capsule_id = p_capsule AND NOT EXISTS (
        SELECT FROM account_platform.couple_memberships cm WHERE cm.space_id = item.space_id
        AND cm.account_id = rr.recipient_id)) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    SELECT count(*) INTO recipient_count FROM special_moments.time_capsule_recipients
        WHERE capsule_id = p_capsule;
    IF recipient_count < 1 THEN
        RAISE EXCEPTION 'capsule needs recipient' USING ERRCODE = '22023';
    END IF;
    SELECT count(*) INTO item_count FROM special_moments.time_capsule_items
        WHERE capsule_id = p_capsule;
    IF item_count < 1 THEN
        RAISE EXCEPTION 'capsule needs item' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM special_moments.time_capsule_confirmations
        WHERE capsule_id = p_capsule AND collaborator_id = actor AND revision = item.version) THEN
        RAISE EXCEPTION 'capsule confirmation required' USING ERRCODE = '42501';
    END IF;
    IF EXISTS (SELECT 1 FROM special_moments.time_capsule_collaborators tc
        WHERE tc.capsule_id = p_capsule AND NOT EXISTS (
        SELECT 1 FROM special_moments.time_capsule_confirmations cf
        WHERE cf.capsule_id = p_capsule AND cf.collaborator_id = tc.collaborator_id
        AND cf.revision = item.version)) THEN
        RAISE EXCEPTION 'capsule collaborator confirmation required'
            USING ERRCODE = '42501';
    END IF;
    SELECT jsonb_agg(jsonb_build_object('position', i.position, 'kind', i.kind, 'text', i.text_content,
        'media_resource_id', i.media_resource_id, 'link_url', i.link_url)
        ORDER BY i.position)
    INTO manifest FROM special_moments.time_capsule_items i WHERE i.capsule_id = p_capsule;
    SELECT jsonb_agg(jsonb_build_object('recipient_id', r.recipient_id)
        ORDER BY r.recipient_id)
    INTO recipients FROM special_moments.time_capsule_recipients r
        WHERE r.capsule_id = p_capsule;
    SELECT r.recipient_id INTO legacy_recipient FROM special_moments.time_capsule_recipients r
    WHERE r.capsule_id = p_capsule AND r.recipient_id <> item.owner_id
        ORDER BY r.recipient_id LIMIT 1;
    snap := jsonb_build_object('schema', 'm08.capsule.v1', 'id', p_capsule, 'title', item.title,
        'unlock_at', item.unlock_at, 'timezone', item.timezone, 'reveal_mode', item.reveal_mode,
        'media', p_plan, 'items', COALESCE(manifest, '[]'::JSONB), 'recipients', COALESCE(recipients,
        '[]'::JSONB));
    UPDATE special_moments.time_capsules
    SET state = 'sealed', sealed_at = clock_timestamp(), recipient_id = legacy_recipient,
        updated_at = clock_timestamp()
    WHERE id = p_capsule RETURNING version INTO new_version;
    INSERT INTO special_moments.time_capsule_snapshots(capsule_id, sealed_version,
        original_unlock_at, manifest, snapshot)
    VALUES (p_capsule, new_version, item.unlock_at, COALESCE(manifest, '[]'::JSONB), snap);
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_capsule;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'capsule.seal.full', fingerprint, p_capsule);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M08', 'capsule.seal.full', p_capsule);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M08', p_capsule, new_version, 'capsule.sealed');
    RETURN p_capsule;
END
$$;

CREATE FUNCTION app_internal.m08_validate_delivery_grant()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF EXISTS (SELECT FROM special_moments.love_letters l WHERE l.id = NEW.resource_id
        AND (l.state, l.recipient_id, l.space_id, l.author_id, NEW.role) IS DISTINCT
        FROM
        ('delivered'::TEXT, NEW.grantee_id, NEW.space_id, NEW.granted_by, 'viewer'::TEXT))
        OR EXISTS (SELECT FROM special_moments.secret_surprises s WHERE s.id = NEW.resource_id
        AND (s.state, s.recipient_id, s.space_id, s.owner_id, NEW.role) IS DISTINCT
        FROM
        ('revealed'::TEXT, NEW.grantee_id, NEW.space_id, NEW.granted_by, 'viewer'::TEXT)) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.seal_time_capsule(
    p_session TEXT,
    p_command UUID,
    p_capsule UUID,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT app_internal.m08_seal_verified(p_session, p_command, p_capsule, p_confirmed,
        (SELECT CASE WHEN state = 'sealed' THEN version-1 ELSE version END
        FROM special_moments.time_capsules WHERE id = p_capsule), '[]'::JSONB)
$$;
