-- Special Moments / Access

CREATE FUNCTION app_internal.m08_audit(
    p_actor UUID,
    p_command UUID,
    p_action TEXT,
    p_resource UUID
)
RETURNS void
LANGUAGE sql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), p_actor, p_command, 'M08', p_action, p_resource)
$$;

CREATE FUNCTION app_internal.m08_can_edit(p_session TEXT, p_resource UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM account_platform.resources r
        CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session) actor) a
        WHERE r.id = p_resource AND r.module = 'M08' AND r.deleted_at IS NULL
        AND a.actor IS NOT NULL
        AND (r.owner_id = a.actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        JOIN account_platform.accounts ga ON ga.id = a.actor AND ga.state = 'active'
        JOIN account_platform.accounts oa ON oa.id = r.owner_id AND oa.state = 'active'
        WHERE g.resource_id = r.id AND g.grantee_id = a.actor AND g.revoked_at IS NULL
        AND g.role = 'editor'
    ))
    )
$$;

CREATE FUNCTION app_internal.m08_capture_cover()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    NEW.snapshot := NEW.snapshot || jsonb_build_object('cover',
        (SELECT c.cover FROM special_moments.time_capsules c WHERE c.id = NEW.capsule_id));
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.m08_change_link(
    h TEXT,
    cmd UUID,
    p_id UUID,
    k TEXT,
    source UUID,
    attach BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    request_key TEXT;
    prior app_internal.command_receipts%ROWTYPE;
BEGIN
    IF actor IS NULL OR cmd IS NULL OR source IS NULL OR attach IS NULL
        OR k IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || cmd::TEXT, 0));
    PERFORM FROM special_moments.love_letters WHERE id = p_id FOR UPDATE;
    PERFORM FROM special_moments.secret_surprises WHERE id = p_id FOR UPDATE;
    PERFORM FROM account_platform.resources WHERE id = p_id AND owner_id = actor FOR UPDATE;
    IF NOT app_internal.m08_link_target(h, p_id, k) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    request_key := encode(sha256(convert_to(jsonb_build_array(p_id, k, source, attach)::TEXT, 'UTF8')),
        'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.action <> 'story.link' OR prior.module <> 'M08' OR prior.request_hash <>
            request_key THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF attach THEN
        IF NOT EXISTS (SELECT FROM app_internal.m08_source_rows(h, k, source)) THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
        INSERT INTO special_moments.story_links(story_id, kind, source_id)
        VALUES (p_id, k, source) ON CONFLICT DO NOTHING;
    ELSE
        DELETE FROM special_moments.story_links WHERE story_id = p_id
            AND kind = k AND link_id = source;
    END IF;
    IF FOUND THEN
        UPDATE special_moments.love_letters SET version = version+1, updated_at = clock_timestamp()
        WHERE id = p_id AND state = 'draft';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M08', 'story.link', request_key, p_id);
    PERFORM app_internal.m08_audit(actor, cmd, CASE WHEN attach THEN 'story.attach'
        ELSE 'story.detach' END, p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.m08_check_live_transition()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    PERFORM FROM account_platform.resources WHERE id = NEW.id AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF NEW.state IN ('scheduled', 'sealed', 'revealed') AND NOT app_internal.m08_lock_pair(NEW.space_id)
        THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.m08_compose(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_title TEXT,
    p_body TEXT,
    p_previous UUID,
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
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_id IS NULL
        OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1
        AND 200
        OR p_body IS NULL OR length(p_body) > 30000 THEN
        RAISE EXCEPTION 'invalid letter' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, btrim(p_title), p_body,
        p_previous, p_anniversary)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'letter.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'letter command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF p_previous IS NOT NULL AND NOT EXISTS (
        SELECT FROM special_moments.love_letters l
        JOIN app_internal.m08_partner(actor) p ON p.partner_id = l.recipient_id
        WHERE l.id = p_previous AND l.state = 'delivered' AND l.author_id = actor
        AND app_internal.can_read_resource(p_session, l.id)
    ) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_anniversary IS NOT NULL AND NOT EXISTS (
        SELECT FROM app_internal.list_anniversaries(p_session) a WHERE a.id = p_anniversary
    ) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (p_id, 'M08', 'letter', actor, 'standard');
    INSERT INTO special_moments.love_letters(id, author_id, title, state, previous_id,
        anniversary_id)
    VALUES (p_id, actor, btrim(p_title), 'draft', p_previous, p_anniversary);
    INSERT INTO special_moments.letter_revisions(letter_id, revision, title, body, created_by)
    VALUES (p_id, 1, btrim(p_title), p_body, actor);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'letter.create', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'letter.create', p_id);
    RETURN p_id;
END
$$;

CREATE FUNCTION app_internal.m08_partner(p_actor UUID)
RETURNS TABLE(space_id UUID, partner_id UUID)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT s.id, other.account_id
    FROM account_platform.couple_spaces s
    JOIN account_platform.couple_memberships mine ON mine.space_id = s.id
        AND mine.account_id = p_actor
    JOIN account_platform.couple_memberships other ON other.space_id = s.id
        AND other.account_id <> p_actor
    JOIN account_platform.accounts a ON a.id = p_actor AND a.state = 'active'
    JOIN account_platform.accounts b ON b.id = other.account_id AND b.state = 'active'
    WHERE s.state = 'active'
    ORDER BY s.created_at LIMIT 1
$$;

CREATE FUNCTION app_internal.m08_reveal_policy(p_space UUID)
RETURNS TEXT
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE WHEN 2 = (SELECT count(*) FROM account_platform.couple_memberships m
        JOIN account_platform.couple_spaces s ON s.id = m.space_id
        AND s.state = 'active'
        JOIN account_platform.accounts a ON a.id = m.account_id AND a.state = 'active'
        WHERE m.space_id = p_space AND NOT EXISTS (
        SELECT FROM account_platform.space_disconnects d WHERE d.space_id = m.space_id
    )) THEN 'Allowed' ELSE 'PausedDueToDisconnect' END
$$;

CREATE FUNCTION app_internal.m08_followup_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF NEW.previous_id IS NOT NULL AND NEW.recipient_id IS NOT NULL
        AND NOT EXISTS (
        SELECT FROM special_moments.love_letters l WHERE l.id = NEW.previous_id
        AND l.state = 'delivered' AND l.author_id = NEW.author_id AND l.recipient_id = NEW.recipient_id
    ) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.m08_interaction_source_visible(h TEXT, target UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    resource account_platform.resources%ROWTYPE;
BEGIN
    IF actor IS NULL OR target IS NULL THEN
        RETURN FALSE;
    END IF;
    SELECT * INTO resource FROM account_platform.resources
    WHERE id = target AND module = 'M08' AND deleted_at IS NULL;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    IF resource.kind = 'time_capsule' THEN
        -- Includes the live space/consents, sealed revision, trusted time,
        -- cancellation, current recipient and that recipient's opening only.
        IF NOT EXISTS (SELECT FROM app_internal.available_time_capsules(h, target) t
            WHERE t.id = target AND t.opened) THEN
            RETURN FALSE;
        END IF;
        -- A thread can discuss any item. Suppress it when even one pinned
        -- source is no longer readable, including after M02 Trash or revoke.
        RETURN EXISTS (
            SELECT FROM special_moments.time_capsules c
            LEFT JOIN special_moments.time_capsule_snapshots s ON s.capsule_id = c.id
            WHERE c.id = target AND (c.content IS NOT NULL OR (
            jsonb_typeof(s.snapshot->'media') = 'array'
            AND s.snapshot->'media' = app_internal.m08_open_plan(h, target)
        ))
        );
    END IF;
    IF NOT app_internal.can_read_resource(h, target) THEN
        RETURN FALSE;
    END IF;
    IF resource.kind = 'letter' THEN
        RETURN EXISTS (SELECT FROM special_moments.love_letters l
            JOIN special_moments.letter_recipient_state rs ON rs.letter_id = l.id
            AND rs.recipient_id = actor
            WHERE l.id = target AND l.state = 'delivered' AND l.recipient_id = actor
            AND l.space_id = app_internal.m08_member_space(l.author_id, actor));
    END IF;
    IF resource.kind = 'surprise' THEN
        RETURN EXISTS (SELECT FROM special_moments.secret_surprises s
            WHERE s.id = target AND s.state = 'revealed' AND s.recipient_id = actor
            AND s.space_id = app_internal.m08_member_space(s.owner_id, actor));
    END IF;
    IF NOT EXISTS (SELECT FROM account_platform.resource_grants g
        WHERE g.resource_id = target AND g.revoked_at IS NULL
        AND actor IN (resource.owner_id, g.grantee_id)
        AND g.space_id = app_internal.m08_member_space(resource.owner_id, g.grantee_id)) THEN
        RETURN FALSE;
    END IF;
    RETURN (resource.kind = 'moment' AND EXISTS (SELECT FROM special_moments.moments
        WHERE id = target AND state = 'published'))
        OR (resource.kind = 'milestone' AND EXISTS (SELECT FROM special_moments.milestones
        WHERE id = target AND state = 'published'));
END
$$;

CREATE FUNCTION app_internal.m08_lock_access(p_session TEXT, p_id UUID, p_edit BOOLEAN)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_session);
    creator UUID;
    pair UUID;
    res_kind TEXT;
    shared_space UUID;
BEGIN
    SELECT owner_id, kind INTO creator, res_kind FROM account_platform.resources
    WHERE id = p_id AND module = 'M08' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR actor IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF creator <> actor THEN
        SELECT g.space_id INTO pair FROM account_platform.resource_grants g
        WHERE g.resource_id = p_id AND g.grantee_id = actor AND g.revoked_at IS NULL
            AND (g.role = 'editor' OR (NOT p_edit AND g.role IN ('viewer', 'commenter')))
        ORDER BY g.id LIMIT 1 FOR SHARE;
        IF NOT FOUND OR NOT app_internal.m08_lock_pair(pair) THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    ELSE
        -- Owner mutating a shared M08 item (including perspectives/collection links)
        -- must also be blocked once its governing Space is Frozen.
        SELECT g.space_id INTO shared_space FROM account_platform.resource_grants g
        WHERE g.resource_id = p_id AND g.revoked_at IS NULL
        ORDER BY g.granted_at DESC LIMIT 1 FOR SHARE;
        IF shared_space IS NULL THEN
            IF res_kind = 'moment' THEN
                SELECT m.space_id INTO shared_space FROM special_moments.moments m
                    WHERE m.id = p_id;
            ELSIF res_kind = 'collection' THEN
                SELECT c.space_id INTO shared_space FROM special_moments.collections c
                    WHERE c.id = p_id;
            ELSIF res_kind = 'milestone' THEN
                SELECT ms.space_id INTO shared_space FROM special_moments.milestones ms
                    WHERE ms.id = p_id;
            END IF;
        END IF;
        IF shared_space IS NOT NULL AND NOT app_internal.m08_lock_pair(shared_space) THEN
            RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    IF NOT app_internal.can_read_resource(p_session, p_id)
        OR (p_edit AND NOT app_internal.m08_can_edit(p_session, p_id)) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
END;
$$;

CREATE FUNCTION app_internal.m08_lock_pair(p_space UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    PERFORM FROM account_platform.accounts WHERE id IN
    (SELECT account_id FROM account_platform.couple_memberships WHERE space_id = p_space)
    ORDER BY id FOR SHARE;
    PERFORM FROM account_platform.couple_spaces WHERE id = p_space
        AND state = 'active' FOR SHARE;
    RETURN FOUND AND app_internal.m08_reveal_policy(p_space) = 'Allowed';
END
$$;

CREATE FUNCTION app_internal.m08_media_source(p_session TEXT, p_media UUID, p_kind TEXT)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object('binary', b.id, 'digest', b.sha256, 'media', p_media, 'kind', p_kind)
    FROM (
        SELECT * FROM app_internal.read_media_preview_source(p_session, p_media)
        WHERE p_kind = 'photo'
        UNION ALL
        SELECT * FROM app_internal.read_media_video_source(p_session, p_media)
        WHERE p_kind = 'video'
    ) source JOIN app_internal.binary_objects b USING (bucket, object_key, byte_size, sha256)
    JOIN account_platform.resources res ON res.id = p_media AND res.module = 'M02'
        AND res.kind = 'media' AND res.deleted_at IS NULL
    WHERE b.byte_size > 0 AND b.purpose = 'original'
        AND NOT EXISTS (SELECT FROM app_internal.binary_objects extra
        WHERE extra.id <> b.id AND extra.resource_id = p_media AND extra.purpose = 'original')
$$;

CREATE FUNCTION app_internal.m08_member_space(p_actor UUID, p_partner UUID)
RETURNS UUID
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT s.id FROM account_platform.couple_spaces s
    JOIN account_platform.couple_memberships a ON a.space_id = s.id
        AND a.account_id = p_actor
    JOIN account_platform.couple_memberships b ON b.space_id = s.id
        AND b.account_id = p_partner
    JOIN account_platform.accounts pa ON pa.id = p_actor AND pa.state = 'active'
    JOIN account_platform.accounts pb ON pb.id = p_partner AND pb.state = 'active'
    WHERE s.state = 'active' AND p_actor <> p_partner
    LIMIT 1
$$;

CREATE FUNCTION app_internal.m08_notify(
    p_recipient UUID,
    p_space UUID,
    p_type TEXT,
    p_source UUID,
    p_title TEXT,
    p_link TEXT
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF p_recipient IS NULL OR NOT EXISTS (SELECT 1 FROM account_platform.accounts
        WHERE id = p_recipient AND state = 'active') THEN
        RETURN;
    END IF;
    INSERT INTO account_platform.notifications(recipient_id, space_id, notification_type,
        source_module, source_id,
        title_key, link_href, dedup_key)
    VALUES (p_recipient, p_space, p_type, 'M08', p_source, p_title, p_link,
        'm08:' || p_type || ':' || p_source::TEXT || ':' || extract(epoch
        FROM clock_timestamp())::BIGINT::TEXT)
    ON CONFLICT DO NOTHING;
END
$$;

CREATE FUNCTION app_internal.m08_now()
RETURNS TIMESTAMP WITH TIME ZONE
LANGUAGE sql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT clock_timestamp()
$$;

CREATE FUNCTION app_internal.m08_picker(h TEXT, p_id UUID, k TEXT, term TEXT)
RETURNS TABLE(id UUID, label TEXT, preview BOOLEAN)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF NOT app_internal.m08_link_target(h, p_id, k) OR length(term) > 160 THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY SELECT x.id, x.label, x.preview FROM app_internal.m08_source_rows(h, k, NULL) x
    WHERE strpos(lower(x.label), lower(term)) > 0
        AND NOT EXISTS (SELECT FROM special_moments.story_links s WHERE s.story_id = p_id
        AND s.kind = k AND s.source_id = x.id)
    ORDER BY lower(x.label), x.id LIMIT 40;
END
$$;

CREATE FUNCTION app_internal.m08_resume_item(
    p_session TEXT,
    p_command UUID,
    p_id UUID,
    p_revision BIGINT,
    p_target UUID,
    p_confirmed BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    candidate record;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    allowed BOOLEAN;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_confirmed IS DISTINCT FROM TRUE OR p_command IS NULL
        OR p_id IS NULL OR p_revision IS NULL OR p_target IS NULL
        OR app_internal.lock_active_space_write(p_session, p_target) IS DISTINCT
        FROM actor THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_id, p_revision, p_target)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'item.resume' OR prior.request_hash <>
            fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN jsonb_build_object('recorded', TRUE, 'replay', TRUE);
    END IF;
    SELECT * INTO candidate FROM app_internal.m08_pending_resume(p_session) p
    WHERE p.id = p_id AND p.revision = p_revision AND p.target_space = p_target;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF candidate.kind = 'capsule' THEN
        PERFORM FROM special_moments.time_capsules WHERE id = p_id FOR UPDATE;
    ELSIF candidate.kind = 'letter' THEN
        PERFORM FROM special_moments.love_letters WHERE id = p_id FOR UPDATE;
    ELSE
        PERFORM FROM special_moments.secret_surprises WHERE id = p_id FOR UPDATE;
    END IF;
    PERFORM FROM account_platform.resources WHERE id = p_id AND deleted_at IS NULL FOR SHARE;
    IF NOT FOUND OR NOT EXISTS (SELECT FROM app_internal.m08_pending_resume(p_session) p
        WHERE p.id = p_id AND p.revision = p_revision AND p.target_space = p_target) THEN
        RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
    END IF;
    INSERT INTO special_moments.reconnect_consents(space_id, account_id, command_id, resource_id,
        revision)
    VALUES (p_target, actor, p_command, p_id, p_revision) ON CONFLICT DO NOTHING;
    IF candidate.kind = 'letter' THEN
        UPDATE special_moments.love_letters SET space_id = p_target, version = version+1, updated_at
            = clock_timestamp()
        WHERE id = p_id AND author_id = actor AND state = 'scheduled'
            AND version = p_revision
            AND app_internal.m08_member_space(actor, recipient_id) = p_target;
        allowed := FOUND;
    ELSIF candidate.kind = 'surprise' THEN
        UPDATE special_moments.secret_surprises SET space_id = p_target, version = version+1,
            updated_at = clock_timestamp()
        WHERE id = p_id AND owner_id = actor AND state = 'scheduled'
            AND version = p_revision
            AND app_internal.m08_member_space(actor, recipient_id) = p_target;
        allowed := FOUND;
    ELSE
        allowed := COALESCE(app_internal.m08_capsule_space(p_id) = p_target, FALSE);
    END IF;
    IF NOT allowed AND candidate.kind <> 'capsule' THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'item.resume', fingerprint, p_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'item.resume', p_id);
    RETURN jsonb_build_object('recorded', TRUE, 'resumed', allowed);
END
$$;

CREATE FUNCTION app_internal.m08_role(p_session TEXT, p_resource UUID)
RETURNS TEXT
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE WHEN r.owner_id = a.actor THEN 'owner' ELSE COALESCE((
        SELECT g.role FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = r.id AND g.grantee_id = a.actor AND g.revoked_at IS NULL
        ORDER BY CASE g.role WHEN 'editor' THEN 1 WHEN 'viewer' THEN 2
        ELSE 3 END LIMIT 1), 'none') END
    FROM account_platform.resources r
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session) actor) a
    WHERE r.id = p_resource AND r.deleted_at IS NULL AND a.actor IS NOT NULL
$$;

CREATE FUNCTION app_internal.m08_standard_resource_owner(p_session TEXT, p_resource UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (SELECT 1 FROM account_platform.resources r
        WHERE r.id = p_resource AND r.module = 'M08' AND r.owner_id = app_internal.session_actor(
        p_session)
        AND r.deleted_at IS NULL)
$$;

CREATE FUNCTION app_internal.m08_context(p_session TEXT)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object('actor', actor, 'partner', (
        SELECT partner_id FROM app_internal.m08_partner(actor)
        WHERE app_internal.m08_reveal_policy(space_id) = 'Allowed'
    ), 'anniversaries', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('id', id, 'name', name, 'day', original_date, 'elapsed',
        days_elapsed)
        ORDER BY original_date, id) FROM app_internal.list_anniversaries(p_session)
    ), '[]'::JSONB)) FROM (SELECT app_internal.session_actor(p_session) actor) me
        WHERE actor IS NOT NULL
$$;

CREATE FUNCTION app_internal.m08_link_target(h TEXT, p_id UUID, k TEXT)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (SELECT FROM account_platform.resources r
        WHERE r.id = p_id AND r.owner_id = app_internal.session_actor(h)
        AND r.deleted_at IS NULL AND r.module = 'M08' AND r.access_mode = 'standard'
        AND CASE r.kind
        WHEN 'surprise' THEN k IN ('goal', 'task', 'expense', 'place', 'trip', 'activity', 'media',
        'letter', 'capsule')
        AND EXISTS (SELECT FROM special_moments.secret_surprises s
        WHERE s.id = p_id
        AND s.state IN ('draft', 'preparing', 'scheduled') AND app_internal.m08_reveal_policy(s.space_id)
        = 'Allowed')
        WHEN 'letter' THEN k IN ('media', 'moment') AND EXISTS (
        SELECT FROM special_moments.love_letters l WHERE l.id = p_id
        AND l.state = 'draft')
        WHEN 'milestone' THEN k NOT IN ('task', 'expense', 'letter', 'capsule')
        WHEN 'moment' THEN k NOT IN ('moment', 'task', 'letter', 'capsule')
        ELSE FALSE END)
$$;

CREATE FUNCTION app_internal.m08_new_pair(p_origin UUID)
RETURNS UUID
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT s.id FROM account_platform.space_disconnects d
    JOIN account_platform.couple_spaces old ON old.id = d.space_id
        AND old.state = 'frozen'
    JOIN account_platform.couple_spaces s ON s.id <> d.space_id AND s.created_at >= d.initiated_at
    WHERE d.space_id = p_origin AND app_internal.m08_reveal_policy(s.id) = 'Allowed'
        AND 2 = (SELECT count(*) FROM account_platform.couple_memberships a
        JOIN account_platform.couple_memberships b ON a.account_id = b.account_id
        WHERE a.space_id = p_origin AND b.space_id = s.id)
$$;
