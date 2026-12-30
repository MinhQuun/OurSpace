-- Photobooks / Diary Writes

CREATE FUNCTION app_internal.apply_diary_trash_transition()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    revision BIGINT;
    cmd UUID := gen_random_uuid();
BEGIN
    IF OLD.source_module <> 'M01' OR OLD.source_type <> 'diary_entry'
        OR OLD.state = NEW.state
        OR (OLD.state = 'restored' AND NEW.state = 'purged') THEN
        RETURN NEW;
    END IF;
    IF OLD.state <> 'trashed' OR NEW.state NOT IN ('restored', 'purged') THEN
        RAISE EXCEPTION 'Invalid Diary trash transition' USING ERRCODE = '23505';
    END IF;
    SELECT e.version INTO revision FROM photobooks.diary_entries e
    JOIN account_platform.resources r ON r.id = e.id AND r.owner_id = e.owner_id
    WHERE e.id = OLD.source_id AND e.owner_id = OLD.owner_id AND e.status = 'trashed'
        AND e.trash_previous_status IS NOT NULL AND r.deleted_at IS NOT NULL
        AND r.module = 'M01' AND r.kind = 'diary_entry' FOR UPDATE OF r, e;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Diary source unavailable' USING ERRCODE = '23505';
    END IF;
    IF NEW.state = 'restored' THEN
        IF OLD.expires_at <= clock_timestamp() THEN
            RAISE EXCEPTION 'Restore expired' USING ERRCODE = '23505';
        END IF;
        UPDATE account_platform.resources SET deleted_at = NULL WHERE id = OLD.source_id;
        UPDATE photobooks.diary_entries SET status = trash_previous_status, trash_previous_status =
            NULL,
            published_at = CASE WHEN trash_previous_status = 'published' THEN archived_publication
            END,
            archived_publication = CASE WHEN trash_previous_status = 'archived' THEN
            archived_publication END,
            version = version+1, updated_at = clock_timestamp() WHERE id = OLD.source_id;
    ELSE
        IF OLD.expires_at > clock_timestamp() THEN
            RAISE EXCEPTION 'Diary still recoverable' USING ERRCODE = '23505';
        END IF;
        UPDATE media_library.media_usage_links SET revoked_at = clock_timestamp(), revoked_by = OLD.owner_id
        WHERE consumer_module = 'M01' AND consumer_resource_id = OLD.source_id
            AND usage_type = 'diary_entry' AND revoked_at IS NULL;
        DELETE FROM photobooks.diary_entries WHERE id = OLD.source_id;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (OLD.owner_id, cmd, 'M01', 'diary.trash.' || NEW.state,
        encode(sha256(convert_to(jsonb_build_array(OLD.id, NEW.state)::TEXT, 'UTF8')), 'hex'), OLD.source_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), OLD.owner_id, cmd, 'M01', 'diary.trash.' || NEW.state, OLD.source_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), OLD.owner_id, cmd, 'M01', OLD.source_id, revision+1, 'diary.trash.'
        || NEW.state);
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.attach_diary_media(
    p_session_hash TEXT,
    p_command UUID,
    p_entry_id UUID,
    p_expected_version BIGINT,
    p_media_id UUID,
    p_variant_id UUID
)
RETURNS TABLE(usage_id UUID, version BIGINT)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_entry photobooks.diary_entries%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    next_version BIGINT;
    linked_usage UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_entry_id IS NULL OR p_expected_version < 1
        OR p_media_id IS NULL THEN
        RAISE EXCEPTION 'invalid Diary media attach' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_entry_id, p_expected_version, p_media_id, p_variant_id
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'diary.media.attach'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'Diary media command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN QUERY SELECT prior.result_ref, p_expected_version+1;
        RETURN;
    END IF;
    SELECT e.* INTO current_entry FROM photobooks.diary_entries e JOIN account_platform.resources r
        ON r.id = e.id
    WHERE e.id = p_entry_id AND e.owner_id = actor AND r.owner_id = actor
        AND r.module = 'M01' AND r.kind = 'diary_entry' AND r.deleted_at IS NULL
    FOR UPDATE OF e, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Diary media consumer denied' USING ERRCODE = '42501';
    END IF;
    IF current_entry.version <> p_expected_version THEN
        RAISE EXCEPTION 'Diary version conflict' USING ERRCODE = '40001';
    END IF;
    IF current_entry.status IN ('archived', 'trashed') THEN
        RAISE EXCEPTION 'Diary entry is not editable' USING ERRCODE = '22023';
    END IF;
    SELECT app_internal.register_media_usage_link(
        p_session_hash, gen_random_uuid(), p_media_id, p_variant_id, 'M01', p_entry_id, p_entry_id,
        'diary_entry', TRUE
    ) INTO linked_usage;
    UPDATE photobooks.diary_entries SET updated_at = clock_timestamp(), version = photobooks.diary_entries.version
        +1
    WHERE id = p_entry_id RETURNING photobooks.diary_entries.version INTO next_version;
    UPDATE account_platform.resources SET version = account_platform.resources.version+1
        WHERE id = p_entry_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'diary.media.attach', fingerprint, linked_usage);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'diary.media.attach', p_entry_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_entry_id, next_version,
        'diary.media.attached');
    RETURN QUERY SELECT linked_usage, next_version;
END;
$$;

CREATE FUNCTION app_internal.change_diary_access(
    p_session_hash TEXT,
    p_command UUID,
    p_entry UUID,
    p_expected BIGINT,
    p_action TEXT,
    p_space UUID,
    p_place TEXT,
    p_confirmed BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(p_session_hash);
    recipient UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    entry photobooks.diary_entries%ROWTYPE;
    expiry TIMESTAMPTZ;
    item UUID;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'Session denied' USING ERRCODE = '42501';
    END IF;
    IF p_entry IS NULL OR p_command IS NULL OR p_expected IS NULL OR p_expected < 1
        OR p_action IS NULL
        OR p_action NOT IN ('share', 'revoke', 'archive', 'unarchive', 'trash', 'restore', 'place')
        OR p_confirmed IS DISTINCT FROM TRUE OR ((p_action = 'share') <> (p_space IS NOT NULL))
        OR (p_place IS NOT NULL AND (p_action <> 'place' OR length(p_place) > 200)) THEN
        RAISE EXCEPTION 'Invalid Diary action' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_entry, p_expected, p_action, p_space,
        p_place)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'diary.entry.' || p_action
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'Diary action conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF p_action = 'share' THEN
        IF app_internal.lock_active_space_write(p_session_hash, p_space) IS DISTINCT
            FROM actor THEN
            RAISE EXCEPTION 'Partner denied' USING ERRCODE = '42501';
        END IF;
        SELECT m.account_id INTO recipient FROM account_platform.couple_memberships m
        JOIN account_platform.accounts a ON a.id = m.account_id AND a.state = 'active'
        WHERE m.space_id = p_space AND m.account_id <> actor FOR SHARE OF m, a;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Partner unavailable' USING ERRCODE = '42501';
        END IF;
    END IF;
    SELECT expires_at INTO expiry FROM account_platform.sessions WHERE token_hash = p_session_hash
        AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Session expired' USING ERRCODE = '42501';
    END IF;
    IF p_action = 'restore' THEN
        SELECT t.id INTO item FROM account_platform.trashed_items t
        WHERE t.owner_id = actor AND t.source_id = p_entry AND t.state = 'trashed'
            AND t.expires_at > clock_timestamp()
            AND t.source_module = 'M01' AND t.source_type = 'diary_entry' FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Diary restore denied' USING ERRCODE = '42501';
        END IF;
    END IF;
    SELECT e.* INTO entry FROM photobooks.diary_entries e
    JOIN account_platform.resources r ON r.id = e.id AND r.owner_id = e.owner_id
    WHERE e.id = p_entry AND e.owner_id = actor AND r.module = 'M01'
        AND r.kind = 'diary_entry'
        AND r.access_mode = 'standard' AND ((r.deleted_at IS NOT NULL) = (p_action = 'restore'))
        AND ((e.status = 'trashed') = (p_action = 'restore')) FOR UPDATE OF e, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Diary owner denied' USING ERRCODE = '42501';
    END IF;
    IF entry.version <> p_expected THEN
        RAISE EXCEPTION 'Diary changed' USING ERRCODE = '40001';
    END IF;
    IF (p_action IN ('archive', 'share') AND entry.status <> 'published')
        OR (p_action = 'unarchive' AND entry.status <> 'archived')
        OR (p_action = 'place' AND entry.status NOT IN ('draft', 'published')) THEN
        RAISE EXCEPTION 'Invalid Diary state' USING ERRCODE = '22023';
    END IF;
    IF p_action = 'restore' THEN
        PERFORM app_internal.restore_trashed_item(p_session_hash, gen_random_uuid(), item);
    ELSE
        IF p_action = 'share' THEN
            IF EXISTS (SELECT 1 FROM account_platform.resource_grants g
                WHERE g.resource_id = p_entry AND g.grantee_id = recipient
                AND g.space_id = p_space AND g.revoked_at IS NULL)
            THEN
                RAISE EXCEPTION 'Already shared' USING ERRCODE = '40001';
            END IF;
            INSERT INTO account_platform.resource_grants(id, resource_id, granted_by, grantee_id,
                space_id, role)
            VALUES (gen_random_uuid(), p_entry, actor, recipient, p_space, 'viewer');
        ELSIF p_action IN ('revoke', 'archive', 'trash') THEN
            UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
            WHERE resource_id = p_entry AND revoked_at IS NULL;
            IF NOT FOUND AND p_action = 'revoke' THEN
                RAISE EXCEPTION 'Grant changed' USING ERRCODE = '40001';
            END IF;
        END IF;
        IF p_action = 'trash' THEN
            INSERT INTO account_platform.trashed_items(owner_id, source_module, source_type,
                source_id, title_key)
            VALUES (actor, 'M01', 'diary_entry', p_entry, 'diary.entry');
        END IF;
        UPDATE account_platform.resources SET version = version+1,
            deleted_at = CASE WHEN p_action = 'trash' THEN clock_timestamp() END
            WHERE id = p_entry;
        UPDATE photobooks.diary_entries SET
        place_label = CASE WHEN p_action = 'place' THEN NULLIF(btrim(p_place), '')
            ELSE place_label END,
            status = CASE p_action WHEN 'archive' THEN 'archived' WHEN 'unarchive' THEN 'published'
        WHEN 'trash' THEN 'trashed' ELSE status END,
            trash_previous_status = CASE WHEN p_action = 'trash' THEN status END,
            archived_publication = CASE WHEN p_action IN ('archive', 'trash') THEN COALESCE(
            published_at, archived_publication)
        WHEN p_action = 'unarchive' THEN NULL ELSE archived_publication END,
            published_at = CASE WHEN p_action IN ('archive', 'trash') THEN NULL
            WHEN p_action = 'unarchive' THEN archived_publication ELSE published_at END,
            updated_at = clock_timestamp(), version = version+1 WHERE id = p_entry;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'diary.entry.' || p_action, fingerprint, p_entry);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'diary.entry.' || p_action, p_entry);
    IF p_action <> 'restore' THEN
        INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
            source_revision, event_type)
        VALUES (gen_random_uuid(), actor, p_command, 'M01', p_entry, p_expected+1, 'diary.entry.' ||
            p_action);
    END IF;
    IF expiry <= clock_timestamp() THEN
        RAISE EXCEPTION 'Session expired during write' USING ERRCODE = '42501';
    END IF;
    RETURN p_entry;
END;
$$;

CREATE FUNCTION app_internal.create_diary_entry(
    p_session_hash TEXT,
    p_command UUID,
    p_event_date DATE,
    p_title TEXT,
    p_body TEXT
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    entry_id UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_event_date IS NULL
        OR (p_title IS NOT NULL AND length(p_title) > 300) OR p_body IS NULL
        OR length(p_body) > 20000 THEN
        RAISE EXCEPTION 'invalid diary entry' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_event_date, p_title, p_body)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'diary.entry.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'diary entry command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    entry_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (entry_id, 'M01', 'diary_entry', actor, 'standard');
    INSERT INTO photobooks.diary_entries(id, owner_id, event_date, title, body)
    VALUES (entry_id, actor, p_event_date, NULLIF(btrim(p_title), ''), p_body);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'diary.entry.create', fingerprint, entry_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'diary.entry.create', entry_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', entry_id, 1, 'diary.entry.created');
    RETURN entry_id;
END;
$$;

CREATE FUNCTION app_internal.create_diary_entry_with_metadata(
    p_session_hash TEXT,
    p_command UUID,
    p_event_date DATE,
    p_title TEXT,
    p_body TEXT,
    p_mood TEXT,
    p_tags TEXT[]
)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    entry_id UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    normalized_tags TEXT[];
    normalized_mood TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_event_date IS NULL
        OR (p_title IS NOT NULL AND length(p_title) > 300)
        OR p_body IS NULL OR length(p_body) > 20000
        OR (p_mood IS NOT NULL AND length(btrim(p_mood)) > 200)
        OR p_tags IS NULL OR cardinality(p_tags) > 30
        OR EXISTS (
        SELECT 1 FROM unnest(p_tags) AS item(tag)
        WHERE tag IS NULL OR btrim(tag) = '' OR length(btrim(tag)) > 100
    )
        OR (SELECT count(DISTINCT lower(btrim(tag))) FROM unnest(p_tags) AS item(tag))
    <> cardinality(p_tags) THEN
        RAISE EXCEPTION 'invalid Diary authoring fields' USING ERRCODE = '22023';
    END IF;
    normalized_mood := NULLIF(btrim(p_mood), '');
    SELECT COALESCE(array_agg(btrim(tag) ORDER BY ordinality), '{}'::TEXT[])
    INTO normalized_tags FROM unnest(p_tags) WITH ORDINALITY AS item(tag, ordinality);
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_event_date, NULLIF(btrim(p_title), ''), p_body, normalized_mood, normalized_tags
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'diary.entry.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'Diary entry command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN prior.result_ref;
    END IF;
    entry_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (entry_id, 'M01', 'diary_entry', actor, 'standard');
    INSERT INTO photobooks.diary_entries(id, owner_id, event_date, title, body, mood, tags)
    VALUES (entry_id, actor, p_event_date, NULLIF(btrim(p_title), ''), p_body,
        normalized_mood, normalized_tags);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'diary.entry.create', fingerprint, entry_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'diary.entry.create', entry_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', entry_id, 1, 'diary.entry.created');
    RETURN entry_id;
END
$$;

CREATE FUNCTION app_internal.create_diary_photobook_snapshot(
    p_session_hash TEXT,
    p_command UUID,
    p_entry_id UUID,
    p_expected_entry_version BIGINT,
    p_book_id UUID,
    p_page_id UUID,
    p_expected_page_version BIGINT,
    p_media_usage_ids UUID[],
    p_confirm_shared_snapshot BOOLEAN
)
RETURNS TABLE(snapshot_id UUID, page_version BIGINT)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    source_entry photobooks.diary_entries%ROWTYPE;
    book photobooks.photobooks%ROWTYPE;
    page photobooks.pages%ROWTYPE;
    book_resource account_platform.resources%ROWTYPE;
    page_resource account_platform.resources%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    new_snapshot_id UUID;
    new_page_version BIGINT;
    book_revision BIGINT;
    audience_resource UUID;
    audience_is_shared BOOLEAN;
    selected_link record;
    selected_count INTEGER;
    next_elements JSONB;
    copied_text TEXT;
    text_element_id UUID;
    image_element_id UUID;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_entry_id IS NULL
        OR p_expected_entry_version IS NULL OR p_expected_entry_version < 1
        OR p_book_id IS NULL OR p_page_id IS NULL
        OR p_expected_page_version IS NULL OR p_expected_page_version < 1
        OR p_media_usage_ids IS NULL OR cardinality(p_media_usage_ids) > 30
        OR p_confirm_shared_snapshot IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'invalid Diary snapshot request' USING ERRCODE = '22023';
    END IF;
    IF cardinality(p_media_usage_ids) <> (SELECT count(DISTINCT media_id)
        FROM unnest(p_media_usage_ids) AS media(media_id)) THEN
        RAISE EXCEPTION 'duplicate Diary snapshot media' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_entry_id, p_expected_entry_version, p_book_id, p_page_id, p_expected_page_version,
        p_media_usage_ids, p_confirm_shared_snapshot
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'diary.snapshot.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'Diary snapshot command conflict' USING ERRCODE = '22023';
        END IF;
        SELECT p.version INTO new_page_version FROM photobooks.pages p
            WHERE p.id = p_page_id;
        RETURN QUERY SELECT prior.result_ref, COALESCE(new_page_version, p_expected_page_version+1);
        RETURN;
    END IF;

    SELECT e.* INTO source_entry
    FROM photobooks.diary_entries e JOIN account_platform.resources r ON r.id = e.id
    WHERE e.id = p_entry_id AND e.owner_id = actor AND r.owner_id = actor
        AND r.module = 'M01' AND r.kind = 'diary_entry' AND r.deleted_at IS NULL
        AND e.status NOT IN ('archived', 'trashed')
    FOR SHARE OF e, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Diary snapshot source denied' USING ERRCODE = '42501';
    END IF;
    IF source_entry.version <> p_expected_entry_version THEN
        RAISE EXCEPTION 'Diary snapshot source version conflict' USING ERRCODE = '40001';
    END IF;

    SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id = p_book_id AND r.module = 'M01' AND r.kind = 'photobook'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Photobook edit denied' USING ERRCODE = '42501';
    END IF;
    SELECT b.* INTO book FROM photobooks.photobooks b
    WHERE b.id = p_book_id AND b.status NOT IN ('archived', 'trashed') FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Photobook edit denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_book_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'Photobook edit denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id = p_page_id AND r.module = 'M01' AND r.kind = 'page'
        AND r.deleted_at IS NULL AND r.access_mode = 'standard'
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Photobook Page edit denied' USING ERRCODE = '42501';
    END IF;
    SELECT p.* INTO page FROM photobooks.pages p
    WHERE p.id = p_page_id AND p.book_id = p_book_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Photobook Page edit denied' USING ERRCODE = '42501';
    END IF;
    IF book_resource.owner_id <> actor AND page.access_mode = 'private'
        AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = p_page_id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) THEN
        RAISE EXCEPTION 'Photobook Page edit denied' USING ERRCODE = '42501';
    END IF;
    IF page.version <> p_expected_page_version THEN
        RAISE EXCEPTION 'Photobook Page version conflict' USING ERRCODE = '40001';
    END IF;

    audience_resource := CASE WHEN page.access_mode = 'private' THEN p_page_id
        ELSE p_book_id END;
    SELECT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id
        = g.space_id
        WHERE g.resource_id = audience_resource AND g.role IN ('viewer', 'commenter', 'editor')
        AND g.revoked_at IS NULL AND s.state = 'active'
    ) INTO audience_is_shared;
    IF audience_is_shared AND p_confirm_shared_snapshot IS DISTINCT
        FROM TRUE THEN
        RAISE EXCEPTION 'shared snapshot confirmation required' USING ERRCODE = '42501';
    END IF;

    IF cardinality(p_media_usage_ids) > 0 AND EXISTS (
        SELECT 1 FROM unnest(p_media_usage_ids) AS selected(id)
        WHERE NOT EXISTS (
        SELECT 1 FROM app_internal.read_diary_media_usage_links(p_session_hash, p_entry_id) u
        WHERE u.id = selected.id
    )
    ) THEN
        RAISE EXCEPTION 'Diary snapshot media unavailable' USING ERRCODE = '42501';
    END IF;

    -- Evaluate the actual Page audience rather than assuming that the actor's
    -- access to both objects implies access for the other Page readers.
    IF cardinality(p_media_usage_ids) > 0 AND EXISTS (
        SELECT 1
        FROM unnest(p_media_usage_ids) AS selected(id)
        JOIN app_internal.read_diary_media_usage_links(p_session_hash, p_entry_id) usage_link
        ON usage_link.id = selected.id
        JOIN account_platform.accounts reader ON reader.state = 'active'
        WHERE app_internal.photobook_actor_can_read_page(reader.id, p_book_id, p_page_id)
        AND NOT app_internal.media_actor_can_read(reader.id, usage_link.media_id)
    ) THEN
        RAISE EXCEPTION 'Diary snapshot media is not readable by every Page reader'
            USING ERRCODE = '42501';
    END IF;

    next_elements := COALESCE(page.content->'elements', '[]'::JSONB);
    IF jsonb_typeof(next_elements) <> 'array' THEN
        RAISE EXCEPTION 'invalid Photobook Page content' USING ERRCODE = '22023';
    END IF;
    copied_text := source_entry.event_date::TEXT || E'\n' || COALESCE(source_entry.title, '') ||
        E'\n\n' || source_entry.body;
    text_element_id := gen_random_uuid();
    next_elements := next_elements || jsonb_build_array(jsonb_build_object(
        'id', text_element_id, 'type', 'text', 'text', copied_text
    ));

    SELECT count(*) INTO selected_count FROM unnest(p_media_usage_ids);
    FOR selected_link IN
    SELECT u.id, u.media_id, u.variant_id
    FROM app_internal.read_diary_media_usage_links(p_session_hash, p_entry_id) u
    WHERE u.id = ANY(p_media_usage_ids)
    ORDER BY u.id
    LOOP
        image_element_id := gen_random_uuid();
        PERFORM app_internal.register_media_usage_link(
            p_session_hash, gen_random_uuid(), selected_link.media_id, selected_link.variant_id,
            'M01', p_page_id, image_element_id, 'photobook_page', TRUE
        );
        next_elements := next_elements || jsonb_build_array(jsonb_build_object(
            'id', image_element_id, 'type', 'image', 'mediaId', selected_link.media_id,
            'variantId', selected_link.variant_id
        ));
    END LOOP;
    IF selected_count <> cardinality(p_media_usage_ids) THEN
        RAISE EXCEPTION 'Diary snapshot media unavailable' USING ERRCODE = '42501';
    END IF;

    UPDATE photobooks.pages SET content = jsonb_set(page.content, '{elements}', next_elements, TRUE),
        updated_at = clock_timestamp(), version = version+1
    WHERE id = p_page_id RETURNING version INTO new_page_version;
    UPDATE photobooks.photobooks SET updated_at = clock_timestamp(), version = version+1,
        status = CASE WHEN published_publication_id IS NOT NULL THEN 'draft'
        ELSE status END
    WHERE id = p_book_id RETURNING version INTO book_revision;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_book_id;

    new_snapshot_id := gen_random_uuid();
    INSERT INTO photobooks.diary_snapshot_provenance(
        id, page_id, source_entry_id, source_title, source_event_date, source_version, snapshot_by
    ) VALUES (
        new_snapshot_id, p_page_id, p_entry_id, source_entry.title, source_entry.event_date,
        source_entry.version, actor
    );
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'diary.snapshot.create', fingerprint, new_snapshot_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'diary.snapshot.create', p_page_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_book_id, book_revision,
        'photobook.diary.snapshot.created');
    RETURN QUERY SELECT new_snapshot_id, new_page_version;
END;
$$;

CREATE FUNCTION app_internal.insert_confirmed_diary_snapshot(
    p_session_hash TEXT,
    p_command UUID,
    p_entry UUID,
    p_book UUID,
    p_page UUID,
    p_media UUID[],
    p_confirmation TEXT
)
RETURNS TABLE(snapshot_id UUID, page_id UUID, page_version BIGINT)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID := app_internal.session_actor(p_session_hash);
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    preview JSONB;
    target_page UUID := p_page;
    target_version BIGINT;
    result record;
BEGIN
    IF actor IS NULL OR p_command IS NULL OR p_confirmation IS NULL
        OR p_confirmation !~ '^[a-f0-9]{64}$'
        OR p_entry IS NULL OR p_book IS NULL OR p_media IS NULL THEN
        RAISE EXCEPTION 'invalid snapshot confirmation' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_entry, p_book, p_page, p_media, p_confirmation
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'diary.snapshot.confirm'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'snapshot command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN QUERY SELECT d.id, p.id, p.version FROM photobooks.diary_snapshot_provenance d
        JOIN photobooks.pages p ON p.id = d.page_id
        WHERE d.id = prior.result_ref AND d.snapshot_by = actor AND p.book_id = p_book
            AND app_internal.can_read_photobook_page(p_session_hash, p_book, p.id);
        IF NOT FOUND THEN
            RAISE EXCEPTION 'snapshot replay denied' USING ERRCODE = '42501';
        END IF;
        RETURN;
    END IF;

    -- Check access before locking the destination. Recompute after taking the
    -- same resource locks used by grant, revoke and Page privacy commands.
    PERFORM app_internal.preview_diary_snapshot(p_session_hash, p_entry, p_book, p_page, p_media);
    PERFORM FROM photobooks.diary_entries WHERE id = p_entry FOR SHARE;
    PERFORM FROM account_platform.resources WHERE id = p_book FOR UPDATE;
    PERFORM FROM photobooks.photobooks WHERE id = p_book FOR UPDATE;
    IF p_page IS NOT NULL THEN
        PERFORM FROM account_platform.resources WHERE id = p_page FOR UPDATE;
        PERFORM FROM photobooks.pages WHERE id = p_page FOR UPDATE;
    END IF;
    PERFORM FROM account_platform.resources r
    JOIN app_internal.read_diary_media_usage_links(p_session_hash, p_entry) u ON u.media_id = r.id
    WHERE u.id = ANY(p_media) ORDER BY r.id FOR SHARE OF r;
    preview := app_internal.preview_diary_snapshot(p_session_hash, p_entry, p_book, p_page, p_media);
    IF preview->>'confirmation' IS DISTINCT FROM p_confirmation THEN
        RAISE EXCEPTION 'snapshot confirmation stale' USING ERRCODE = '40001';
    END IF;
    IF target_page IS NULL THEN
        target_page := app_internal.create_photobook_page(
            p_session_hash, gen_random_uuid(), p_book, (preview->>'bookVersion')::BIGINT, NULL, NULL);
        SELECT version INTO target_version FROM photobooks.pages WHERE id = target_page;
    ELSE
        target_version := (preview->>'pageVersion')::BIGINT;
    END IF;
    SELECT * INTO STRICT result FROM app_internal.create_diary_photobook_snapshot(
        p_session_hash, gen_random_uuid(), p_entry, (preview->>'entryVersion')::BIGINT,
        p_book, target_page, target_version, p_media, TRUE);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'diary.snapshot.confirm', fingerprint, result.snapshot_id);
    RETURN QUERY SELECT result.snapshot_id, target_page, result.page_version;
END;
$_$;

CREATE FUNCTION app_internal.publish_diary_entry(
    p_session_hash TEXT,
    p_command UUID,
    p_entry_id UUID,
    p_expected_version BIGINT
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_entry photobooks.diary_entries%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    next_version BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_entry_id IS NULL OR p_expected_version < 1 THEN
        RAISE EXCEPTION 'invalid diary publish' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_entry_id, p_expected_version)::TEXT,
        'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'diary.entry.publish'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'diary publish command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN p_expected_version+1;
    END IF;
    SELECT e.* INTO current_entry FROM photobooks.diary_entries e JOIN account_platform.resources r
        ON r.id = e.id
    WHERE e.id = p_entry_id AND e.owner_id = actor AND r.owner_id = actor
        AND r.kind = 'diary_entry'
        AND r.deleted_at IS NULL FOR UPDATE OF e, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'diary entry denied' USING ERRCODE = '42501';
    END IF;
    IF current_entry.version <> p_expected_version THEN
        RAISE EXCEPTION 'diary version conflict' USING ERRCODE = '40001';
    END IF;
    IF length(btrim(current_entry.body)) = 0 AND NOT EXISTS (
        SELECT 1
        FROM app_internal.read_diary_media_usage_links(p_session_hash, p_entry_id)
    ) THEN
        RAISE EXCEPTION 'diary entry needs text or media before publish'
            USING ERRCODE = '22023';
    END IF;
    IF current_entry.status <> 'draft' THEN
        RAISE EXCEPTION 'diary entry is not a draft' USING ERRCODE = '22023';
    END IF;
    UPDATE photobooks.diary_entries SET status = 'published', published_at = clock_timestamp(),
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_entry_id
        RETURNING version INTO next_version;
    UPDATE account_platform.resources SET version = account_platform.resources.version+1
        WHERE id = p_entry_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'diary.entry.publish', fingerprint, p_entry_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'diary.entry.publish', p_entry_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_entry_id, next_version,
        'diary.entry.published');
    RETURN next_version;
END;
$$;

CREATE FUNCTION app_internal.retain_diary_entry_version()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF NEW.version > OLD.version THEN
        INSERT INTO photobooks.diary_entry_history(entry_id, version, event_date, title, body, mood,
            tags, place_label, status, updated_at)
        VALUES (OLD.id, OLD.version, OLD.event_date, OLD.title, OLD.body, OLD.mood, OLD.tags, OLD.place_label,
            OLD.status, OLD.updated_at);
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION app_internal.unlink_diary_media(
    p_session_hash TEXT,
    p_command UUID,
    p_entry_id UUID,
    p_expected_version BIGINT,
    p_usage_id UUID
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_entry photobooks.diary_entries%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    next_version BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_entry_id IS NULL OR p_expected_version < 1
        OR p_usage_id IS NULL THEN
        RAISE EXCEPTION 'invalid Diary media unlink' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_entry_id, p_expected_version, p_usage_id
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'diary.media.unlink'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'Diary media command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN p_expected_version+1;
    END IF;
    SELECT e.* INTO current_entry FROM photobooks.diary_entries e JOIN account_platform.resources r
        ON r.id = e.id
    WHERE e.id = p_entry_id AND e.owner_id = actor AND r.owner_id = actor
        AND r.module = 'M01' AND r.kind = 'diary_entry' AND r.deleted_at IS NULL
    FOR UPDATE OF e, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Diary media consumer denied' USING ERRCODE = '42501';
    END IF;
    IF current_entry.version <> p_expected_version THEN
        RAISE EXCEPTION 'Diary version conflict' USING ERRCODE = '40001';
    END IF;
    IF current_entry.status IN ('archived', 'trashed') THEN
        RAISE EXCEPTION 'Diary entry is not editable' USING ERRCODE = '22023';
    END IF;
    IF current_entry.status = 'published' AND length(btrim(current_entry.body)) = 0
        AND NOT EXISTS (
        SELECT 1 FROM app_internal.read_diary_media_usage_links(p_session_hash, p_entry_id) u
        WHERE u.id <> p_usage_id
    ) THEN
        RAISE EXCEPTION 'published Diary entry needs text or media'
            USING ERRCODE = '22023';
    END IF;
    PERFORM app_internal.revoke_media_usage_link_by_consumer(
        p_session_hash, gen_random_uuid(), p_usage_id, 'M01', p_entry_id, p_entry_id, TRUE
    );
    UPDATE photobooks.diary_entries SET updated_at = clock_timestamp(), version = photobooks.diary_entries.version
        +1
    WHERE id = p_entry_id RETURNING photobooks.diary_entries.version INTO next_version;
    UPDATE account_platform.resources SET version = account_platform.resources.version+1
        WHERE id = p_entry_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'diary.media.unlink', fingerprint, p_usage_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'diary.media.unlink', p_entry_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_entry_id, next_version,
        'diary.media.unlinked');
    RETURN next_version;
END;
$$;

CREATE FUNCTION app_internal.update_diary_entry(
    p_session_hash TEXT,
    p_command UUID,
    p_entry_id UUID,
    p_expected_version BIGINT,
    p_event_date DATE,
    p_title TEXT,
    p_body TEXT
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_entry photobooks.diary_entries%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    next_version BIGINT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_entry_id IS NULL OR p_expected_version < 1
        OR p_event_date IS NULL OR (p_title IS NOT NULL AND length(p_title) > 300)
        OR p_body IS NULL OR length(p_body) > 20000 THEN
        RAISE EXCEPTION 'invalid diary entry update' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(p_entry_id, p_expected_version,
        p_event_date, p_title, p_body)::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'diary.entry.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'diary update command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN p_expected_version+1;
    END IF;
    SELECT e.* INTO current_entry FROM photobooks.diary_entries e JOIN account_platform.resources r
        ON r.id = e.id
    WHERE e.id = p_entry_id AND e.owner_id = actor AND r.owner_id = actor
        AND r.kind = 'diary_entry'
        AND r.deleted_at IS NULL FOR UPDATE OF e, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'diary entry denied' USING ERRCODE = '42501';
    END IF;
    IF current_entry.version <> p_expected_version THEN
        RAISE EXCEPTION 'diary version conflict' USING ERRCODE = '40001';
    END IF;
    IF current_entry.status IN ('archived', 'trashed') THEN
        RAISE EXCEPTION 'diary entry is not editable' USING ERRCODE = '22023';
    END IF;
    IF current_entry.status = 'published' AND length(btrim(p_body)) = 0 THEN
        RAISE EXCEPTION 'published diary entry needs text or media'
            USING ERRCODE = '22023';
    END IF;
    UPDATE photobooks.diary_entries SET event_date = p_event_date, title = NULLIF(btrim(p_title), ''),
        body = p_body,
        updated_at = clock_timestamp(), version = version+1 WHERE id = p_entry_id
        RETURNING version INTO next_version;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_entry_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'diary.entry.update', fingerprint, p_entry_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'diary.entry.update', p_entry_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_entry_id, next_version,
        'diary.entry.updated');
    RETURN next_version;
END;
$$;

CREATE FUNCTION app_internal.update_diary_entry_with_metadata(
    p_session_hash TEXT,
    p_command UUID,
    p_entry_id UUID,
    p_expected_version BIGINT,
    p_event_date DATE,
    p_title TEXT,
    p_body TEXT,
    p_mood TEXT,
    p_tags TEXT[]
)
RETURNS BIGINT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID;
    current_entry photobooks.diary_entries%ROWTYPE;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT;
    next_version BIGINT;
    normalized_tags TEXT[];
    normalized_mood TEXT;
BEGIN
    actor := app_internal.session_actor(p_session_hash);
    IF actor IS NULL OR p_command IS NULL OR p_entry_id IS NULL
        OR p_expected_version IS NULL OR p_expected_version < 1 OR p_event_date IS NULL
        OR (p_title IS NOT NULL AND length(p_title) > 300)
        OR p_body IS NULL OR length(p_body) > 20000
        OR (p_mood IS NOT NULL AND length(btrim(p_mood)) > 200)
        OR p_tags IS NULL OR cardinality(p_tags) > 30
        OR EXISTS (
        SELECT 1 FROM unnest(p_tags) AS item(tag)
        WHERE tag IS NULL OR btrim(tag) = '' OR length(btrim(tag)) > 100
    )
        OR (SELECT count(DISTINCT lower(btrim(tag))) FROM unnest(p_tags) AS item(tag))
    <> cardinality(p_tags) THEN
        RAISE EXCEPTION 'invalid Diary authoring fields' USING ERRCODE = '22023';
    END IF;
    normalized_mood := NULLIF(btrim(p_mood), '');
    SELECT COALESCE(array_agg(btrim(tag) ORDER BY ordinality), '{}'::TEXT[])
    INTO normalized_tags FROM unnest(p_tags) WITH ORDINALITY AS item(tag, ordinality);
    PERFORM pg_advisory_xact_lock(hashtextextended(actor::TEXT || ':' || p_command::TEXT, 0));
    fingerprint := encode(sha256(convert_to(jsonb_build_array(
        p_entry_id, p_expected_version, p_event_date, NULLIF(btrim(p_title), ''), p_body,
        normalized_mood, normalized_tags
    )::TEXT, 'UTF8')), 'hex');
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = p_command;
    IF FOUND THEN
        IF prior.module <> 'M01' OR prior.action <> 'diary.entry.update'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'Diary update command conflict' USING ERRCODE = '22023';
        END IF;
        RETURN p_expected_version+1;
    END IF;
    SELECT e.* INTO current_entry
    FROM photobooks.diary_entries e
    JOIN account_platform.resources r ON r.id = e.id
    WHERE e.id = p_entry_id AND e.owner_id = actor AND r.owner_id = actor
        AND r.module = 'M01' AND r.kind = 'diary_entry' AND r.deleted_at IS NULL
    FOR UPDATE OF e, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Diary entry denied' USING ERRCODE = '42501';
    END IF;
    IF current_entry.version IS DISTINCT FROM p_expected_version THEN
        RAISE EXCEPTION 'Diary version conflict' USING ERRCODE = '40001';
    END IF;
    IF current_entry.status IN ('archived', 'trashed') THEN
        RAISE EXCEPTION 'Diary entry is not editable' USING ERRCODE = '22023';
    END IF;
    UPDATE photobooks.diary_entries
    SET event_date = p_event_date, title = NULLIF(btrim(p_title), ''), body = p_body,
        mood = normalized_mood, tags = normalized_tags,
        updated_at = clock_timestamp(), version = version+1
    WHERE id = p_entry_id RETURNING version INTO next_version;
    UPDATE account_platform.resources SET version = version+1 WHERE id = p_entry_id;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, p_command, 'M01', 'diary.entry.update', fingerprint, p_entry_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'diary.entry.update', p_entry_id);
    INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id,
        source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', p_entry_id, next_version,
        'diary.entry.updated');
    RETURN next_version;
END
$$;
