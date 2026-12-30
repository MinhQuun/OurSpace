-- Special Moments / Portability

CREATE FUNCTION app_internal.m08_apply_trash_transition()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    checked TIMESTAMPTZ;
BEGIN
    IF NEW.state = OLD.state THEN
        RETURN NEW;
    END IF;
    IF OLD.state <> 'trashed' OR NEW.state NOT IN ('restored', 'purged') THEN
        RAISE EXCEPTION 'invalid trash transition' USING ERRCODE = '23505';
    END IF;
    PERFORM FROM account_platform.resources WHERE id = OLD.source_id
        AND owner_id = OLD.owner_id
        AND kind = OLD.source_type AND module = 'M08' AND deleted_at IS NOT NULL FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'unavailable' USING ERRCODE = '23505';
    END IF;
    checked := clock_timestamp();
    IF NEW.state = 'purged' THEN
        IF checked < GREATEST(OLD.expires_at, OLD.trashed_at+INTERVAL '720 hours') THEN
            RAISE EXCEPTION 'retention active' USING ERRCODE = '23505';
        END IF;
        -- Expiry closes the restore window, not an authorization for full erasure.
        RETURN NEW;
    END IF;
    IF checked >= OLD.expires_at THEN
        RAISE EXCEPTION 'restore expired' USING ERRCODE = '23505';
    END IF;
    IF OLD.source_type = 'time_capsule' THEN
        PERFORM FROM special_moments.time_capsules c
        WHERE c.id = OLD.source_id AND c.owner_id = OLD.owner_id
            AND (c.state IN ('draft', 'ready') OR (c.state = 'sealed'
            AND c.cancelled_at IS NOT NULL
            AND (c.content IS NOT NULL OR EXISTS (
            SELECT FROM special_moments.time_capsule_snapshots s
            WHERE s.capsule_id = c.id AND s.original_unlock_at = c.unlock_at
            AND s.sealed_version = c.version-1 AND s.manifest = (s.snapshot->'items')
            AND s.sha256 = encode(sha256(convert_to(s.snapshot::TEXT, 'UTF8')), 'hex')
        )))) FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'unavailable' USING ERRCODE = '23505';
        END IF;
    ELSIF OLD.source_type = 'letter' AND NOT EXISTS (SELECT FROM special_moments.love_letters
        WHERE id = OLD.source_id AND state IN ('draft', 'cancelled')) THEN
        RAISE EXCEPTION 'unavailable' USING ERRCODE = '23505';
    ELSIF OLD.source_type = 'surprise' AND NOT EXISTS (SELECT FROM special_moments.secret_surprises
        WHERE id = OLD.source_id AND state = 'cancelled') THEN
        RAISE EXCEPTION 'unavailable' USING ERRCODE = '23505';
    END IF;
    UPDATE account_platform.resource_grants SET revoked_at = checked
    WHERE resource_id = OLD.source_id AND revoked_at IS NULL;
    UPDATE account_platform.resources SET deleted_at = NULL, version = version+1
        WHERE id = OLD.source_id;
    RETURN NEW;
END
$$;

CREATE FUNCTION app_internal.m08_backup_create(p_session TEXT, p_command UUID, p_scope TEXT)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    snapshot_id UUID := gen_random_uuid();
    payload JSONB;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_scope IS NULL OR p_scope NOT IN ('personal', 'shared')
        THEN
        RAISE EXCEPTION 'invalid backup' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_scope)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'backup.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'backup command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT jsonb_build_object('schema', 'm08.backup.v2', 'scope', p_scope,
        'items', COALESCE(jsonb_object_agg(r.id, jsonb_build_object('kind', r.kind) ||
        CASE WHEN s.capsule_id IS NULL THEN '{}'::JSONB ELSE jsonb_build_object(
        'sealed_version', s.sealed_version, 'original_unlock_at', s.original_unlock_at,
        'sha256', s.sha256, 'cancelled_at', c.cancelled_at, 'revoked_at', c.revoked_at,
        'space', app_internal.m08_capsule_space(c.id),
        'recipients', (SELECT jsonb_agg(jsonb_build_object('id', p.recipient_id,
        'opened_at', p.opened_at, 'archived_at', p.archived_at) ORDER BY p.recipient_id)
        FROM special_moments.time_capsule_recipients p WHERE p.capsule_id = r.id)
    ) END), '{}'::JSONB))
    INTO payload
    FROM account_platform.resources r
    LEFT JOIN special_moments.time_capsules c ON c.id = r.id AND c.owner_id = actor
    LEFT JOIN special_moments.time_capsule_snapshots s ON s.capsule_id = c.id
    WHERE r.owner_id = actor AND r.module = 'M08' AND r.deleted_at IS NULL
        AND (r.kind IN ('moment', 'collection', 'milestone', 'letter', 'surprise')
        OR (r.kind = 'time_capsule' AND (s.capsule_id IS NOT NULL OR c.state IN ('draft', 'ready'))))
        AND (p_scope = 'personal' OR EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces sp ON sp.id = g.space_id
        AND sp.state = 'active'
        JOIN account_platform.accounts a ON a.id = g.grantee_id AND a.state = 'active'
        WHERE g.resource_id = r.id AND g.revoked_at IS NULL
    ));
    INSERT INTO special_moments.backup_snapshots(id, account_id, scope, payload)
    VALUES (snapshot_id, actor, p_scope, payload);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'backup.create', fingerprint, snapshot_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'backup.create', snapshot_id);
    RETURN snapshot_id;
END
$$;

CREATE FUNCTION app_internal.m08_deletion_media(h TEXT, term TEXT)
RETURNS TABLE(id UUID, title TEXT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT m.id, m.title FROM media_library.media m
    JOIN account_platform.resources r ON r.id = m.id AND r.module = 'M02'
        AND r.kind = 'media'
        AND r.owner_id = app_internal.session_actor(h) AND r.deleted_at IS NULL
    WHERE length(btrim(term)) BETWEEN 1 AND 100 AND strpos(lower(m.title), lower(btrim(term))) > 0
    ORDER BY m.title, m.id LIMIT 20
$$;

CREATE FUNCTION app_internal.m08_deletion_status(h TEXT)
RETURNS TABLE(
    id UUID,
    scope TEXT,
    state TEXT,
    requested_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT d.id, CASE WHEN d.media_id IS NULL THEN 'personal' ELSE 'media' END,
        d.state, d.requested_at, d.updated_at
    FROM special_moments.deletion_requests d
    WHERE d.requester_id = app_internal.session_actor(h)
    ORDER BY d.requested_at DESC, d.id DESC
$$;

CREATE FUNCTION app_internal.m08_deletion_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.state = 'requested' THEN
            RETURN NEW;
        END IF;
    ELSIF (NEW.id, NEW.requester_id, NEW.media_id, NEW.requested_at) IS NOT DISTINCT
        FROM
    (OLD.id, OLD.requester_id, OLD.media_id, OLD.requested_at) AND (
        (OLD.state = 'requested' AND NEW.state = 'under_review')
        OR (OLD.state = 'under_review' AND NEW.state IN ('approved', 'partially_approved',
        'rejected'))
        OR (OLD.state IN ('approved', 'partially_approved') AND NEW.state = 'processing')
        OR (OLD.state = 'processing' AND NEW.state IN ('completed', 'failed'))
    ) THEN
        NEW.updated_at := clock_timestamp();
        RETURN NEW;
    END IF;
    RAISE EXCEPTION 'invalid transition' USING ERRCODE = '23514';
END
$$;

CREATE FUNCTION app_internal.m08_export_create(p_session TEXT, p_command UUID, p_scope TEXT)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    job_id UUID := gen_random_uuid();
    payload JSONB;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_scope IS NULL OR p_scope NOT IN ('personal', 'shared')
        THEN
        RAISE EXCEPTION 'invalid export' USING ERRCODE = '22023';
    END IF;
    IF p_scope = 'shared' AND NOT EXISTS (SELECT FROM app_internal.m08_partner(actor)) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_scope)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'export.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'export command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    payload := app_internal.m08_export_index(app_internal.m08_export_view(p_session, p_scope));
    IF payload IS NULL THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    INSERT INTO account_platform.export_jobs(id, account_id, scope, status, result_ref, completed_at)
    VALUES (job_id, actor, p_scope, 'completed', job_id::TEXT, clock_timestamp());
    INSERT INTO special_moments.export_requests(job_id, account_id, scope, payload)
    VALUES (job_id, actor, p_scope, payload);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'export.create', fingerprint, job_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'export.create', job_id);
    RETURN job_id;
END
$$;

CREATE FUNCTION app_internal.m08_export_index(doc JSONB)
RETURNS JSONB
LANGUAGE sql IMMUTABLE STRICT
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_object_agg(kind, COALESCE((
        SELECT jsonb_object_agg(item->>'id', encode(sha256(convert_to(item::TEXT, 'UTF8')), 'hex'))
        FROM jsonb_array_elements(doc->kind) item
    ), '{}'::JSONB))
    FROM unnest(ARRAY['moments', 'collections', 'milestones', 'letters', 'capsules']) kind
$$;

CREATE FUNCTION app_internal.m08_export_view(p_session TEXT, p_scope TEXT)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_session);
BEGIN
    IF actor IS NULL OR p_scope IS NULL OR p_scope NOT IN ('personal', 'shared')
        OR (p_scope = 'shared' AND NOT EXISTS (SELECT FROM app_internal.m08_partner(actor)))
    THEN
        RETURN NULL;
    END IF;
    RETURN jsonb_build_object(
        'moments', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', m.id, 'title', m.title,
        'body', m.body,
        'occurred_on', m.occurred_on, 'state', m.state, 'owner', m.owner_id)
        ORDER BY m.occurred_on, m.id)
        FROM special_moments.moments m JOIN account_platform.resources r ON r.id = m.id
        AND r.deleted_at IS NULL
        WHERE (m.owner_id = actor OR app_internal.can_read_resource(p_session, m.id))
        AND ((p_scope = 'shared' AND m.state = 'published'
        AND app_internal.m08_reveal_policy(m.space_id) = 'Allowed'
        AND EXISTS (SELECT FROM account_platform.resource_grants g
        WHERE g.resource_id = m.id AND g.space_id = m.space_id AND g.revoked_at IS NULL
        AND actor IN (g.granted_by, g.grantee_id)
        AND EXISTS (SELECT FROM app_internal.m08_partner(actor) p WHERE p.space_id = g.space_id)))
        OR (p_scope = 'personal' AND m.owner_id = actor))), '[]'::JSONB),
        'collections', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', c.id, 'title', c.title,
        'description', c.description, 'owner', c.owner_id) ORDER BY c.created_at, c.id)
        FROM special_moments.collections c JOIN account_platform.resources r ON r.id = c.id
        AND r.deleted_at IS NULL
        WHERE (c.owner_id = actor OR app_internal.can_read_resource(p_session, c.id))
        AND ((p_scope = 'shared' AND app_internal.m08_reveal_policy(c.space_id) = 'Allowed'
        AND EXISTS (SELECT FROM account_platform.resource_grants g
        WHERE g.resource_id = c.id AND g.space_id = c.space_id AND g.revoked_at IS NULL
        AND actor IN (g.granted_by, g.grantee_id)
        AND EXISTS (SELECT FROM app_internal.m08_partner(actor) p WHERE p.space_id = g.space_id)))
        OR (p_scope = 'personal' AND c.owner_id = actor))), '[]'::JSONB),
        'milestones', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', m.id, 'title', m.title,
        'description', m.description, 'occurred_on', m.occurred_on, 'anniversary_id',
        CASE WHEN app_internal.can_read_resource(p_session, m.anniversary_id) THEN m.anniversary_id
        END,
        'state', m.state) ORDER BY m.created_at, m.id)
        FROM special_moments.milestones m JOIN account_platform.resources r ON r.id = m.id
        AND r.deleted_at IS NULL
        WHERE (m.owner_id = actor OR app_internal.can_read_resource(p_session, m.id))
        AND ((p_scope = 'shared' AND m.state = 'published'
        AND app_internal.m08_reveal_policy(m.space_id) = 'Allowed'
        AND EXISTS (SELECT FROM account_platform.resource_grants g
        WHERE g.resource_id = m.id AND g.space_id = m.space_id AND g.revoked_at IS NULL
        AND actor IN (g.granted_by, g.grantee_id)
        AND EXISTS (SELECT FROM app_internal.m08_partner(actor) p WHERE p.space_id = g.space_id)))
        OR (p_scope = 'personal' AND m.owner_id = actor))), '[]'::JSONB),
        'letters', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', l.id, 'title', rev.title,
        'body', rev.body, 'state', l.state, 'delivered_at', l.delivered_at)
        ORDER BY l.created_at, l.id)
        FROM app_internal.m08_mailbox(p_session) l
        JOIN special_moments.letter_revisions rev ON rev.letter_id = l.id
        AND rev.revision = l.revision
        WHERE (p_scope = 'personal' AND l.author_id = actor)
        OR (p_scope = 'shared' AND l.state = 'delivered' AND EXISTS (
        SELECT FROM account_platform.resource_grants g JOIN app_internal.m08_partner(actor) pair
        ON pair.space_id = g.space_id
        WHERE g.resource_id = l.id AND g.grantee_id = l.recipient_id
        AND g.revoked_at IS NULL
        AND app_internal.m08_reveal_policy(g.space_id) = 'Allowed'))), '[]'::JSONB),
        'capsules', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'id', c.id, 'title', c.title, 'content', c.content, 'unlock_at', c.unlock_at,
        'items', COALESCE((SELECT jsonb_agg(CASE i->>'kind'
        WHEN 'text' THEN jsonb_build_object('kind', 'text', 'text', i->>'text')
        WHEN 'link' THEN jsonb_build_object('kind', 'link', 'link_url', i->>'link_url')
        ELSE jsonb_build_object('kind', i->>'kind') END ORDER BY (i->>'position')::INT)
        FROM jsonb_array_elements(s.snapshot->'items') i
        WHERE i->>'kind' IN ('text', 'link') OR (i->>'kind' IN ('photo', 'video')
        AND
        app_internal.m08_open_asset(p_session, c.id, (i->>'position')::INT) IS NOT NULL)), '[]'::JSONB)
    ) ORDER BY c.unlock_at, c.id)
        FROM app_internal.available_time_capsules(p_session, NULL) d
        JOIN special_moments.time_capsules c ON c.id = d.id
        LEFT JOIN special_moments.time_capsule_snapshots s ON s.capsule_id = c.id
        WHERE d.opened AND (p_scope = 'shared' OR c.owner_id = actor)), '[]'::JSONB)
    );
END
$$;

CREATE FUNCTION app_internal.m08_list_backups(p_session TEXT)
RETURNS TABLE(id UUID, scope TEXT, created_at TIMESTAMP WITH TIME ZONE)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT b.id, b.scope, b.created_at FROM special_moments.backup_snapshots b
    WHERE b.account_id = app_internal.session_actor(p_session)
    ORDER BY b.created_at DESC, b.id DESC
$$;

CREATE FUNCTION app_internal.m08_list_exports(p_session TEXT)
RETURNS TABLE(id UUID, scope TEXT, created_at TIMESTAMP WITH TIME ZONE)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT e.job_id, e.scope, e.created_at FROM special_moments.export_requests e
    WHERE e.account_id = app_internal.session_actor(p_session)
    ORDER BY e.created_at DESC, e.job_id DESC
$$;

CREATE FUNCTION app_internal.m08_list_trash(p_session TEXT)
RETURNS TABLE(
    id UUID,
    source_type TEXT,
    source_id UUID,
    title_key TEXT,
    trashed_at TIMESTAMP WITH TIME ZONE,
    expires_at TIMESTAMP WITH TIME ZONE
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT t.id, t.source_type, t.source_id, t.title_key, t.trashed_at, t.expires_at
    FROM account_platform.trashed_items t
    WHERE t.owner_id = app_internal.session_actor(p_session) AND t.source_module = 'M08'
        AND t.state = 'trashed' AND t.expires_at > clock_timestamp()
    ORDER BY t.trashed_at DESC, t.id DESC
$$;

CREATE FUNCTION app_internal.m08_purge_trash(p_session TEXT, p_command UUID, p_trash UUID)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    t account_platform.trashed_items%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_trash IS NULL THEN
        RAISE EXCEPTION 'invalid purge' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_trash)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'trash.item.purge'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'trash command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO t FROM account_platform.trashed_items WHERE id = p_trash
        AND owner_id = actor AND source_module = 'M08'
        AND state = 'trashed' AND expires_at <= clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'trash item unavailable' USING ERRCODE = '23505';
    END IF;
    UPDATE account_platform.trashed_items SET state = 'purged' WHERE id = p_trash;
    UPDATE account_platform.resources SET deleted_at = COALESCE(deleted_at, clock_timestamp())
        WHERE id = t.source_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'trash.item.purge', fingerprint, p_trash);
    PERFORM app_internal.m08_audit(actor, p_command, 'trash.item.purge', t.source_id);
    RETURN p_trash;
END
$$;

CREATE FUNCTION app_internal.m08_read_export(p_session TEXT, p_job UUID)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    job special_moments.export_requests%ROWTYPE;
    authorized JSONB;
    document JSONB;
BEGIN
    SELECT e.* INTO job FROM special_moments.export_requests e
    JOIN account_platform.export_jobs j ON j.id = e.job_id AND j.account_id = e.account_id
        AND j.status = 'completed' AND j.scope = e.scope
    WHERE e.job_id = p_job AND e.account_id = app_internal.session_actor(p_session);
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    authorized := app_internal.m08_export_view(p_session, job.scope);
    IF authorized IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT jsonb_object_agg(kind, COALESCE((
        SELECT jsonb_agg(item ORDER BY pos) FROM jsonb_array_elements(authorized->kind)
        WITH ORDINALITY AS ROWS(item, pos) WHERE (job.payload->kind) ? (item->>'id')
    ), '[]'::JSONB)) INTO document FROM jsonb_object_keys(authorized) kind;
    IF app_internal.m08_export_index(document) IS DISTINCT FROM job.payload THEN
        RETURN NULL;
    END IF;
    RETURN document || jsonb_build_object('schema', 'm08.export.v2', 'scope', job.scope,
        'exported_at', job.created_at,
        'excluded', jsonb_build_array('sealed_or_unopened_capsules', 'secret_surprises',
        'partner_private_data', 'media_files'));
END
$$;

CREATE FUNCTION app_internal.m08_request_deletion(
    h TEXT,
    cmd UUID,
    media UUID,
    confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    ticket UUID;
BEGIN
    IF actor IS NULL OR cmd IS NULL OR confirmed IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || cmd::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(media)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'deletion.request'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF media IS NOT NULL AND NOT EXISTS (
        SELECT FROM account_platform.resources WHERE id = media AND module = 'M02'
        AND kind = 'media' AND owner_id = actor
    ) THEN
        RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('m08.deletion:' || actor::TEXT, 0));
    SELECT id INTO ticket FROM special_moments.deletion_requests
    WHERE requester_id = actor AND media_id IS NOT DISTINCT FROM media
        AND state NOT IN ('rejected', 'completed', 'failed') FOR UPDATE;
    IF NOT FOUND THEN
        INSERT INTO special_moments.deletion_requests(requester_id, media_id)
        VALUES (actor, media) RETURNING id INTO ticket;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M08', 'deletion.request', fingerprint, ticket);
    PERFORM app_internal.m08_audit(actor, cmd, 'deletion.request', ticket);
    RETURN ticket;
END
$$;

CREATE FUNCTION app_internal.m08_restore_backup(
    p_session TEXT,
    p_command UUID,
    p_snapshot UUID
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    snap special_moments.backup_snapshots%ROWTYPE;
    mi record;
    restored_count INTEGER := 0;
    restored_moments INTEGER := 0;
    restored_collections INTEGER := 0;
    restored_milestones INTEGER := 0;
    unavailable INTEGER := 0;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_snapshot IS NULL THEN
        RAISE EXCEPTION 'invalid restore' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_snapshot)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'backup.restore'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'restore command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN jsonb_build_object('snapshot_id', p_snapshot, 'already_applied', TRUE);
    END IF;
    SELECT * INTO snap FROM special_moments.backup_snapshots b
    WHERE b.id = p_snapshot AND b.account_id = actor FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'backup not found' USING ERRCODE = '42501';
    END IF;
    -- v1 saved every object regardless of scope. Shared membership at the
    -- time of a v1 backup cannot safely be inferred from current grants.
    IF (snap.payload->>'schema' = 'm08.backup.v1' AND snap.scope = 'shared')
        OR COALESCE(snap.payload->>'schema', '') NOT IN ('m08.backup.v1', 'm08.backup.v2') THEN
        RAISE EXCEPTION 'unavailable scope' USING ERRCODE = '23505';
    END IF;
    FOR mi IN
    SELECT t.id, t.source_type, t.state, t.expires_at,
        snap.payload->'items'->(t.source_id::TEXT) AS entry, t.source_id
    FROM account_platform.trashed_items t
    JOIN account_platform.resources res ON res.id = t.source_id AND res.owner_id = actor
        AND res.deleted_at IS NOT NULL AND res.module = 'M08' AND res.kind = t.source_type
    WHERE t.source_module = 'M08' AND t.owner_id = actor AND t.state IN ('trashed', 'purged')
        AND t.trashed_at >= snap.created_at
        AND (CASE WHEN snap.payload->>'schema' = 'm08.backup.v2'
        THEN snap.payload->'items'->(t.source_id::TEXT)->>'kind' = t.source_type
        ELSE EXISTS (
        SELECT FROM jsonb_array_elements(CASE t.source_type
        WHEN 'moment' THEN snap.payload->'moments'
        WHEN 'collection' THEN snap.payload->'collections'
        WHEN 'milestone' THEN snap.payload->'milestones'
        ELSE '[]'::JSONB END) obj WHERE (obj->>'id')::UUID = t.source_id
    ) END)
    ORDER BY t.id FOR UPDATE OF t
    LOOP
        IF mi.state = 'purged' OR mi.expires_at <= clock_timestamp()
            OR (mi.source_type = 'time_capsule' AND NOT EXISTS (
            SELECT FROM special_moments.time_capsules c
            LEFT JOIN special_moments.time_capsule_snapshots s ON s.capsule_id = c.id
            WHERE c.id = mi.source_id AND c.owner_id = actor AND c.revoked_at IS NULL
            AND ((c.state IN ('draft', 'ready') AND NOT (mi.entry ? 'sha256'))
            OR (c.state = 'sealed' AND c.cancelled_at IS NOT NULL
            AND s.sha256 = mi.entry->>'sha256'
            AND s.original_unlock_at = (mi.entry->>'original_unlock_at')::TIMESTAMPTZ
            AND s.sealed_version = (mi.entry->>'sealed_version')::BIGINT))
        )) THEN
            unavailable := unavailable+1;
            CONTINUE;
        END IF;
        restored_count := restored_count+1;
        PERFORM app_internal.m08_restore_trash(p_session, gen_random_uuid(), mi.id);
        restored_moments := restored_moments+(mi.source_type = 'moment')::INT;
        restored_collections := restored_collections+(mi.source_type = 'collection')::INT;
        restored_milestones := restored_milestones+(mi.source_type = 'milestone')::INT;
    END LOOP;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'backup.restore', fingerprint, p_snapshot);
    PERFORM app_internal.m08_audit(actor, p_command, 'backup.restore', p_snapshot);
    RETURN jsonb_build_object('snapshot_id', p_snapshot, 'already_applied', FALSE,
        'total', restored_count, 'unavailable', unavailable,
        'moments', restored_moments, 'collections', restored_collections, 'milestones',
        restored_milestones);
END
$$;

CREATE FUNCTION app_internal.m08_restore_trash(p_session TEXT, p_command UUID, p_trash UUID)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    t account_platform.trashed_items%ROWTYPE;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_trash IS NULL THEN
        RAISE EXCEPTION 'invalid restore' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_trash)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'trash.item.restore'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'trash command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO t FROM account_platform.trashed_items WHERE id = p_trash
        AND owner_id = actor AND source_module = 'M08'
        AND state = 'trashed' AND expires_at > clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'trash item unavailable' USING ERRCODE = '23505';
    END IF;
    UPDATE account_platform.trashed_items SET state = 'restored' WHERE id = p_trash;
    -- The transition trigger restores the resource for both M08 and M10.
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'trash.item.restore', fingerprint, p_trash);
    PERFORM app_internal.m08_audit(actor, p_command, 'trash.item.restore', t.source_id);
    RETURN p_trash;
END
$$;

CREATE FUNCTION app_internal.m08_trash_resource(
    p_session TEXT,
    p_command UUID,
    p_resource UUID
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    res account_platform.resources%ROWTYPE;
    title_value TEXT;
    trash_id UUID;
    letter_state TEXT;
    capsule_state TEXT;
BEGIN
    actor := app_internal.session_actor(p_session);
    IF actor IS NULL OR p_command IS NULL OR p_resource IS NULL THEN
        RAISE EXCEPTION 'invalid trash command' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_resource)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M08' OR prior.action <> 'trash.item.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'trash command conflict' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    SELECT * INTO res FROM account_platform.resources WHERE id = p_resource
        AND module = 'M08'
        AND owner_id = actor AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'trash denied' USING ERRCODE = '42501';
    END IF;
    IF res.kind = 'letter' THEN
        SELECT state INTO letter_state FROM special_moments.love_letters
            WHERE id = p_resource FOR UPDATE;
        IF letter_state NOT IN ('draft', 'cancelled') THEN
            RAISE EXCEPTION 'delivered letter retained' USING ERRCODE = '23514';
        END IF;
        SELECT title INTO title_value FROM special_moments.love_letters
            WHERE id = p_resource;
    ELSIF res.kind = 'time_capsule' THEN
        SELECT state, title INTO capsule_state, title_value FROM special_moments.time_capsules
        WHERE id = p_resource AND (state IN ('draft', 'ready') OR (state = 'sealed'
            AND cancelled_at IS NOT NULL))
        FOR UPDATE;
        IF NOT FOUND OR EXISTS (SELECT FROM special_moments.time_capsule_collaborators
            WHERE capsule_id = p_resource)
        THEN
            RAISE EXCEPTION 'shared or active capsule retained' USING ERRCODE = '23514';
        END IF;
    ELSIF res.kind = 'moment' THEN
        SELECT title INTO title_value FROM special_moments.moments
            WHERE id = p_resource;
    ELSIF res.kind = 'collection' THEN
        SELECT title INTO title_value FROM special_moments.collections
            WHERE id = p_resource;
    ELSIF res.kind = 'milestone' THEN
        SELECT title INTO title_value FROM special_moments.milestones
            WHERE id = p_resource;
    ELSIF res.kind = 'surprise' THEN
        SELECT title INTO title_value FROM special_moments.secret_surprises
            WHERE id = p_resource AND state = 'cancelled' FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'cancel first' USING ERRCODE = '23514';
        END IF;
    ELSE
        RAISE EXCEPTION 'trash kind unsupported' USING ERRCODE = '22023';
    END IF;
    IF title_value IS NULL OR length(btrim(title_value)) = 0 THEN
        title_value := 'M08';
    END IF;
    INSERT INTO account_platform.trashed_items(owner_id, space_id, source_module, source_type,
        source_id, title_key, expires_at)
    VALUES (actor, NULL, 'M08', res.kind, p_resource, LEFT(btrim(title_value), 200),
        clock_timestamp()+INTERVAL '720 hours') RETURNING id INTO trash_id;
    UPDATE account_platform.resources SET deleted_at = clock_timestamp(), version = version+1
        WHERE id = p_resource;
    UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
    WHERE resource_id = p_resource AND revoked_at IS NULL;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M08', 'trash.item.create', fingerprint, trash_id);
    PERFORM app_internal.m08_audit(actor, p_command, 'trash.item.create', p_resource);
    RETURN trash_id;
END
$$;
