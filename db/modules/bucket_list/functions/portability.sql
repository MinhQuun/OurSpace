-- Bucket List / Portability

CREATE FUNCTION app_internal.apply_bucket_trash_transition()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    command UUID := gen_random_uuid();
BEGIN
    IF OLD.state = NEW.state THEN
        RETURN NEW;
    END IF;
    PERFORM 1 FROM account_platform.resources
    WHERE id = OLD.source_id AND module = 'M06'
        AND owner_id = OLD.owner_id AND deleted_at IS NOT NULL
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'bucket recovery unavailable' USING ERRCODE = '23505';
    END IF;
    IF NEW.state = 'restored' THEN
        IF OLD.state <> 'trashed' OR OLD.expires_at <= clock_timestamp() THEN
            RAISE EXCEPTION 'restore expired' USING ERRCODE = '23505';
        END IF;
        -- Restore always comes back Private; previously revoked grants stay revoked.
        UPDATE account_platform.resources SET deleted_at = NULL, version = version + 1
        WHERE id = OLD.source_id AND module = 'M06' AND deleted_at IS NOT NULL;
        UPDATE bucket_list.items SET updated_at = clock_timestamp()
            WHERE id = OLD.source_id;
        INSERT INTO bucket_list.history(item_id, actor_id, action, details)
        VALUES (OLD.source_id, OLD.owner_id, 'restore',
            jsonb_build_object('note', 'Khôi phục riêng tư; kiểm tra các liên kết hiện có.'));
    ELSIF NEW.state = 'purged' THEN
        IF OLD.state <> 'trashed' OR
        GREATEST(OLD.expires_at, OLD.trashed_at + INTERVAL '720 hours') > clock_timestamp() THEN
            RAISE EXCEPTION 'invalid trash transition' USING ERRCODE = '23505';
        END IF;
        PERFORM bucket_list.purge_item(OLD.source_id, OLD.owner_id);
        DELETE FROM bucket_list.trash_contents WHERE item_id = OLD.id;
    ELSE
        RAISE EXCEPTION 'invalid trash transition' USING ERRCODE = '23505';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (OLD.owner_id, command, 'M06', 'trash.' || NEW.state,
        encode(sha256(convert_to(jsonb_build_array(OLD.id, NEW.state)::TEXT, 'UTF8')), 'hex'),
        OLD.source_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), OLD.owner_id, command, 'M06', 'trash.' || NEW.state, OLD.source_id);
    RETURN NEW;
END
$$;

CREATE FUNCTION bucket_list.export_direct(h TEXT, item_key UUID)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    rows_json JSONB;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF item_key IS NOT NULL THEN
        IF NOT app_internal.can_read_resource(h, item_key) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        rows_json := jsonb_build_array(
            bucket_list.sanitize_export_item(
            bucket_list.project_item(h, bucket_list.read_items(h, jsonb_build_object('id', item_key))
            -> 0)
        )
        );
    ELSE
        SELECT COALESCE(
            jsonb_agg(bucket_list.sanitize_export_item(bucket_list.project_item(h, entry))
            ORDER BY pos),
            '[]'::JSONB
        )
        INTO rows_json
        FROM jsonb_array_elements(bucket_list.read_items(h, '{}'::JSONB)) WITH ORDINALITY t(entry,
            pos)
        WHERE NOT (entry ? 'deleted');
    END IF;
    RETURN jsonb_build_object(
        'schema', 'ourspace.m06.v1',
        'scope', CASE WHEN item_key IS NOT NULL THEN 'item' ELSE 'all' END,
        'exportedAt', statement_timestamp(),
        'notice',
        'Chỉ gồm dữ liệu và tham chiếu bạn hiện có quyền xem. Không bao gồm tệp gốc M02 hoặc số liệu riêng M07.',
        'items', rows_json
    );
END
$$;

CREATE FUNCTION bucket_list.export_payload(h TEXT, job UUID)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    req bucket_list.export_requests%ROWTYPE;
    rows_json JSONB;
BEGIN
    IF actor IS NULL OR job IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT x.* INTO req
    FROM bucket_list.export_requests x
    JOIN account_platform.export_jobs j ON j.id = x.job_id
    WHERE x.job_id = job AND j.account_id = actor AND j.status = 'completed';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF req.scope = 'item' THEN
        IF req.item_id IS NULL OR NOT app_internal.can_read_resource(h, req.item_id) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        rows_json := jsonb_build_array(
            bucket_list.sanitize_export_item(
            bucket_list.project_item(h, bucket_list.read_items(h, jsonb_build_object('id', req.item_id))
            -> 0)
        )
        );
    ELSE
        SELECT COALESCE(jsonb_agg(bucket_list.sanitize_export_item(bucket_list.project_item(h, entry))
            ORDER BY pos), '[]'::JSONB)
        INTO rows_json
        FROM jsonb_array_elements(bucket_list.read_items(h, '{}'::JSONB)) WITH ORDINALITY t(entry,
            pos)
        WHERE NOT (entry ? 'deleted')
            AND (req.scope = 'all'
            OR (req.scope = 'shared' AND COALESCE((entry ->> 'isShared')::BOOLEAN, FALSE))
            OR (req.scope = 'personal' AND NOT COALESCE((entry ->> 'isShared')::BOOLEAN, FALSE)));
    END IF;
    RETURN jsonb_build_object(
        'schema', 'ourspace.m06.v1',
        'scope', req.scope,
        'exportedAt', statement_timestamp(),
        'notice',
        'Chỉ gồm dữ liệu và tham chiếu bạn hiện có quyền xem. Không bao gồm tệp gốc M02 hoặc số liệu riêng M07.',
        'items', rows_json
    );
END
$$;

CREATE FUNCTION bucket_list.has_missing_after_restore(h TEXT, target UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    saved JSONB;
    current_refs JSONB;
    k TEXT;
    ref TEXT;
BEGIN
    IF actor IS NULL THEN
        RETURN FALSE;
    END IF;
    SELECT tc.visible_refs INTO saved
    FROM account_platform.trashed_items ti
    JOIN bucket_list.trash_contents tc ON tc.item_id = ti.id
    WHERE ti.source_id = target AND ti.source_module = 'M06'
        AND ti.owner_id = actor AND ti.state = 'restored'
    ORDER BY ti.trashed_at DESC
    LIMIT 1;
    IF saved IS NULL THEN
        RETURN FALSE;
    END IF;
    current_refs := bucket_list.visible_refs(h, target);
    FOREACH k IN ARRAY ARRAY['wishes', 'linked', 'pins', 'calendar'] LOOP
        FOR ref IN SELECT value FROM jsonb_array_elements_text(COALESCE(saved -> k, '[]'::JSONB))
            LOOP
            IF NOT (COALESCE(current_refs -> k, '[]'::JSONB) ? ref) THEN
                RETURN TRUE;
            END IF;
        END LOOP;
    END LOOP;
    RETURN FALSE;
END
$$;

CREATE FUNCTION bucket_list.list_export_jobs(h TEXT)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', j.id,
        'scope', x.scope,
        'itemId', x.item_id,
        'createdAt', j.created_at
    ) ORDER BY j.created_at DESC), '[]'::JSONB)
    FROM (
        SELECT j.id, j.created_at
        FROM account_platform.export_jobs j
        JOIN bucket_list.export_requests x ON x.job_id = j.id
        WHERE j.account_id = app_internal.session_actor(h) AND j.status = 'completed'
        ORDER BY j.created_at DESC
        LIMIT 20
    ) j
    JOIN bucket_list.export_requests x ON x.job_id = j.id
$$;

CREATE FUNCTION bucket_list.purge_item(item_key UUID, actor UUID)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    UPDATE media_library.media_usage_links
    SET revoked_at = clock_timestamp(), revoked_by = actor
    WHERE consumer_module = 'M06' AND consumer_resource_id = item_key
        AND revoked_at IS NULL;
    DELETE FROM bucket_list.pins WHERE item_id = item_key;
    DELETE FROM bucket_list.achievements WHERE goal_id = item_key OR wish_id = item_key;
    DELETE FROM bucket_list.calendar_links WHERE goal_id = item_key;
    DELETE FROM bucket_list.goal_confirmations WHERE goal_id = item_key;
    DELETE FROM bucket_list.task_assignees
    WHERE task_id IN (SELECT id FROM bucket_list.tasks WHERE goal_id = item_key);
    DELETE FROM bucket_list.tasks WHERE goal_id = item_key;
    DELETE FROM bucket_list.milestones WHERE goal_id = item_key;
    DELETE FROM bucket_list.contributor_scopes
    WHERE grant_id IN (SELECT id FROM account_platform.resource_grants
        WHERE resource_id = item_key);
    DELETE FROM bucket_list.goal_sources WHERE goal_id = item_key;
    DELETE FROM bucket_list.goal_wishes WHERE goal_id = item_key OR wish_id = item_key;
    DELETE FROM bucket_list.goals WHERE id = item_key;
    DELETE FROM bucket_list.memberships WHERE collection_id = item_key
        OR wish_id = item_key;
    DELETE FROM bucket_list.history WHERE item_id = item_key;
    DELETE FROM bucket_list.export_requests WHERE item_id = item_key;
    DELETE FROM bucket_list.items WHERE id = item_key;
    UPDATE account_platform.trashed_items SET title_key = 'Đã xóa'
    WHERE source_id = item_key AND source_module = 'M06';
END
$$;

CREATE FUNCTION bucket_list.strip_export_accounts(
    payload JSONB,
    field_name TEXT DEFAULT ''::TEXT
)
RETURNS JSONB
LANGUAGE plpgsql IMMUTABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    CASE jsonb_typeof(payload)
    WHEN 'object' THEN
    RETURN (SELECT COALESCE(jsonb_object_agg(k, bucket_list.strip_export_accounts(v, k)), '{}')
        FROM jsonb_each(payload) e(k, v)
        WHERE k NOT IN ('actorId', 'ownerId', 'createdBy', 'completedBy', 'completion_actor',
        'recipientId')
        AND NOT (field_name = 'assignees' AND k = 'id'));
    WHEN 'array' THEN
    RETURN (SELECT COALESCE(jsonb_agg(bucket_list.strip_export_accounts(v, field_name)
        ORDER BY pos), '[]')
        FROM jsonb_array_elements(payload) WITH ORDINALITY e(v, pos));
    ELSE RETURN payload;
    END CASE;
    END
$$;

CREATE FUNCTION bucket_list.trash_item(h TEXT, actor UUID, target UUID, rev BIGINT)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    r account_platform.resources%ROWTYPE;
    item_key UUID := target;
    item_title TEXT;
    trash_id UUID;
    refs JSONB;
BEGIN
    r := bucket_list.require_item_access(h, item_key, 'owner', rev);
    SELECT title INTO item_title FROM bucket_list.items WHERE id = item_key;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF r.kind = 'goal' THEN
        -- Do not count signatures obtained before the Goal was trashed and grants revoked.
        UPDATE bucket_list.goals g SET definition = g.definition + 1
        WHERE g.id = item_key AND g.state <> 'completed'
            AND EXISTS (
            SELECT 1 FROM bucket_list.goal_confirmations c
            WHERE c.goal_id = g.id AND c.definition = g.definition
        );
    END IF;
    refs := bucket_list.visible_refs(h, item_key);
    DELETE FROM bucket_list.trash_contents WHERE item_id IN (
        SELECT id FROM account_platform.trashed_items
        WHERE source_id = item_key AND source_module = 'M06' AND state = 'restored'
    );
    INSERT INTO account_platform.trashed_items(owner_id, source_module, source_type, source_id,
        title_key)
    VALUES (actor, 'M06', r.kind, item_key, LEFT(btrim(item_title), 200))
    RETURNING id INTO trash_id;
    INSERT INTO bucket_list.trash_contents(item_id, visible_refs) VALUES (trash_id, refs);
    UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
    WHERE resource_id = item_key AND revoked_at IS NULL;
    UPDATE account_platform.resources SET deleted_at = clock_timestamp(), version = version + 1
    WHERE id = item_key;
    UPDATE bucket_list.items SET updated_at = clock_timestamp() WHERE id = item_key;
    INSERT INTO bucket_list.history(item_id, actor_id, action, details)
    VALUES (item_key, actor, 'trash', jsonb_build_object('trashId', trash_id));
    RETURN item_key;
END
$$;

CREATE FUNCTION bucket_list.sanitize_export_item(entry JSONB)
RETURNS JSONB
LANGUAGE sql IMMUTABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT bucket_list.strip_export_accounts((entry - 'partner' - 'grant' - 'ownerId' - 'actorId' -
        'history')
        || CASE WHEN entry ? 'pins' THEN jsonb_build_object('pins', COALESCE((
        SELECT jsonb_agg(p || CASE WHEN p ? 'source' THEN jsonb_build_object('referenceOnly', TRUE)
        ELSE '{}'::JSONB END ORDER BY pos)
        FROM jsonb_array_elements(entry -> 'pins') WITH ORDINALITY x(p, pos)
    ), '[]'::JSONB)) ELSE '{}'::JSONB END
        || CASE WHEN (entry -> 'goal' -> 'linked') IS NOT NULL AND jsonb_typeof(entry -> 'goal' ->
        'linked') = 'object'
        THEN jsonb_set(
        jsonb_build_object('goal', entry -> 'goal'),
        '{goal,linked,referenceOnly}', 'true'::JSONB
    ) ELSE '{}'::JSONB END
        || CASE WHEN entry ? 'calendar' THEN jsonb_build_object('calendar', COALESCE((
        SELECT jsonb_object_agg(k, v || jsonb_build_object('referenceOnly', TRUE))
        FROM jsonb_each(entry -> 'calendar') e(k, v)
    ), '{}'::JSONB)) ELSE '{}'::JSONB END)
$$;
