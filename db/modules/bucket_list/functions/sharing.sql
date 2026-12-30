-- Bucket List / Sharing

CREATE FUNCTION bucket_list.change_members(h TEXT, target UUID, q JSONB)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    wish UUID;
    pos BIGINT;
    other_pos BIGINT;
    op TEXT := q->>'op';
BEGIN
    FOR wish IN SELECT DISTINCT value::UUID FROM jsonb_array_elements_text(q->'wishes')
        ORDER BY 1 LOOP
        PERFORM 1 FROM bucket_list.items i JOIN account_platform.resources r ON r.id = i.id
        WHERE i.id = wish AND r.kind = 'wish' AND r.module = 'M06'
            AND r.deleted_at IS NULL
            AND app_internal.can_read_resource(h, wish) FOR SHARE OF r;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF op = 'add' THEN
            INSERT INTO bucket_list.memberships(collection_id, wish_id, position)
            SELECT target, wish, COALESCE(max(position), 0)+1 FROM bucket_list.memberships
            WHERE collection_id = target ON CONFLICT(collection_id, wish_id) DO NOTHING;
        ELSIF op = 'remove' THEN
            DELETE FROM bucket_list.memberships WHERE collection_id = target
                AND wish_id = wish;
        ELSE
            SELECT position INTO pos FROM bucket_list.memberships
            WHERE collection_id = target AND wish_id = wish;
            SELECT position INTO other_pos FROM bucket_list.memberships
            WHERE collection_id = target AND wish_id = (q->>'swap')::UUID
                AND app_internal.can_read_resource(h, wish_id);
            IF pos IS NULL OR other_pos IS NULL THEN
                RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
            END IF;
            UPDATE bucket_list.memberships SET position = CASE position
                WHEN pos THEN other_pos ELSE pos END
            WHERE collection_id = target AND position IN (pos, other_pos);
        END IF;
    END LOOP;
    IF wish IS NULL THEN
        RAISE EXCEPTION 'invalid selection' USING ERRCODE = '22023';
    END IF;
END
$$;

CREATE FUNCTION bucket_list.contributor_grant(resource UUID, person UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT FROM account_platform.resource_grants rg
        JOIN account_platform.couple_spaces s ON s.id = rg.space_id
        AND s.state = 'active'
        JOIN bucket_list.contributor_scopes cs ON cs.grant_id = rg.id
        WHERE rg.resource_id = resource AND rg.grantee_id = person
        AND rg.revoked_at IS NULL AND rg.role = 'viewer')
$$;

CREATE FUNCTION bucket_list.hide_revoked_assignments()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    UPDATE account_platform.notifications SET hidden_at = clock_timestamp(), dedup_key = NULL
    WHERE source_module = 'M06' AND source_id = NEW.resource_id AND recipient_id = NEW.grantee_id
        AND dedup_key LIKE 'm06:assignment:%';
    RETURN NEW;
END
$$;

CREATE FUNCTION bucket_list.item_access_info(h TEXT, target UUID)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'id', r.id,
        'version', r.version,
        'ownerId', r.owner_id,
        'createdAt', r.created_at,
        'role', CASE
        WHEN r.owner_id = a.actor THEN 'owner'
        ELSE COALESCE((
        SELECT g.role FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = r.id AND g.grantee_id = a.actor AND g.revoked_at IS NULL
        ORDER BY g.granted_at DESC LIMIT 1
    ), 'viewer')
        END,
        'frozen', EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state <> 'active'
        WHERE g.resource_id = r.id AND g.revoked_at IS NULL
        AND (r.owner_id = a.actor OR g.grantee_id = a.actor)
    ),
        'grant', CASE WHEN r.owner_id = a.actor THEN (
        SELECT jsonb_build_object(
        'id', g.id,
        'role', g.role,
        'recipientId', g.grantee_id,
        'recipientName', COALESCE(p.display_name, 'Người đồng hành'),
        'spaceId', g.space_id
    )
        FROM account_platform.resource_grants g
        LEFT JOIN account_platform.profiles p ON p.user_id = g.grantee_id
        WHERE g.resource_id = r.id AND g.revoked_at IS NULL
        ORDER BY g.granted_at DESC LIMIT 1
    ) END,
        'partner', CASE WHEN r.owner_id = a.actor THEN (
        SELECT jsonb_build_object(
        'name', COALESCE(recipient_name, 'Người đồng hành'),
        'space', space_id,
        'recipient', recipient_id
    )
        FROM app_internal.resource_sharing_options(h, r.id)
        LIMIT 1
    ) END,
        'isShared', EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = r.id AND g.revoked_at IS NULL
    )
    )
    FROM account_platform.resources r
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(h) AS actor) a
    WHERE r.id = target AND r.module = 'M06'
        AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, target)
$$;

CREATE FUNCTION bucket_list.item_is_shared(target UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = target AND g.revoked_at IS NULL
    )
$$;

CREATE FUNCTION bucket_list.require_item_access(
    h TEXT,
    target UUID,
    need TEXT,
    revision BIGINT DEFAULT NULL::BIGINT
)
RETURNS account_platform.resources
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    r account_platform.resources%ROWTYPE;
    actor UUID := app_internal.session_actor(h);
BEGIN
    IF actor IS NULL OR target IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = h AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO r FROM account_platform.resources
    WHERE id = target AND module = 'M06' AND deleted_at IS NULL
    FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(h, target) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    IF actor = r.owner_id AND need NOT IN ('read', 'revoke') THEN
        PERFORM 1 FROM account_platform.couple_spaces s
        JOIN account_platform.resource_grants g ON g.space_id = s.id
        WHERE g.resource_id = target AND g.revoked_at IS NULL FOR SHARE OF s, g;
        IF EXISTS (
            SELECT FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            WHERE g.resource_id = target AND g.revoked_at IS NULL AND s.state <> 'active'
        ) THEN
            RAISE EXCEPTION 'space frozen' USING ERRCODE = '42501';
        END IF;
    ELSIF actor <> r.owner_id THEN
        PERFORM 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
            AND s.state = 'active'
        WHERE g.resource_id = target AND g.grantee_id = actor AND g.revoked_at IS NULL
            AND (need = 'read' OR (need = 'edit' AND g.role = 'editor'))
        FOR SHARE OF s, g;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
    END IF;

    IF revision IS NOT NULL AND revision <> r.version THEN
        RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
    END IF;
    RETURN r;
END
$$;

CREATE FUNCTION bucket_list.sync_assignment_notices()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    task_key UUID := (NEW.details->>'taskId')::UUID;
BEGIN
    IF NEW.action <> 'task.create' THEN
        UPDATE account_platform.notifications n
        SET hidden_at = clock_timestamp(), dedup_key = NULL
        WHERE n.source_module = 'M06'
            AND n.source_id = NEW.item_id
            AND n.dedup_key LIKE 'm06:assignment:%'
            AND (
            NEW.action = 'trash'
            OR NOT EXISTS (
            SELECT 1
            FROM bucket_list.tasks t
            JOIN bucket_list.task_assignees a ON a.task_id = t.id
            WHERE t.goal_id = NEW.item_id
            AND a.account_id = n.recipient_id
            AND n.dedup_key = 'm06:assignment:' || t.id::TEXT
        )
        );
    END IF;
    IF NEW.action IN ('task.create', 'task.edit') THEN
        BEGIN
            INSERT INTO account_platform.notifications(
                recipient_id, notification_type, source_module, source_id,
                title_key, body_key, link_href, priority, dedup_key
            )
            SELECT
            a.account_id,
                'space',
                'M06',
                r.id,
                'Bạn được giao công việc',
                CASE WHEN q.is_quiet THEN 'quiet.recorded' END,
                '/bucket-list',
                CASE WHEN q.is_quiet THEN 'low' ELSE 'normal' END,
                'm06:assignment:' || a.task_id::TEXT
            FROM bucket_list.task_assignees a
            JOIN account_platform.resources r ON r.id = NEW.item_id
                AND r.module = 'M06' AND r.kind = 'goal'
            LEFT JOIN account_platform.notification_preferences pref ON pref.account_id = a.account_id
            CROSS JOIN LATERAL (SELECT app_internal.m09_is_quiet_hours(a.account_id, now()) AS
                is_quiet) q
            WHERE a.task_id = task_key
                AND a.account_id <> NEW.actor_id
                AND NOT COALESCE((NEW.details#>'{old,assignees}') ? a.account_id::TEXT, FALSE)
                AND bucket_list.goal_person_allowed(r.id, r.owner_id, a.account_id)
                AND app_internal.resource_actor_can_read(a.account_id, r.id)
                AND pref.enabled IS NOT FALSE
                AND pref.type_preferences->'space' IS DISTINCT FROM 'false'::JSONB
            ON CONFLICT (recipient_id, dedup_key) WHERE dedup_key IS NOT NULL DO NOTHING;
        EXCEPTION
            WHEN OTHERS THEN
                NULL;
            END;
        END IF;
        RETURN NEW;
    END
$$;
