-- Food Places / Commands

CREATE FUNCTION app_internal.write_food_places(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    job UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    missing_unlink BOOLEAN;
BEGIN
    missing_unlink := q->>'op' = 'media.unlink' AND (
        EXISTS (SELECT FROM food_places.missing_media_references m
        WHERE m.target_id = (q->>'target')::UUID
        AND m.usage_id = (q->>'usage')::UUID)
        OR EXISTS (SELECT FROM app_internal.command_receipts r WHERE r.actor_id = actor
        AND r.command_id = cmd
        AND r.action = 'media.missing.unlink'));
    IF COALESCE(q->>'op', '') NOT IN ('portability.backup', 'portability.restore',
        'portability.export')
        AND NOT COALESCE(missing_unlink, FALSE) THEN
        RETURN app_internal.write_food_places_trash(h, cmd, q);
    END IF;
    IF actor IS NULL OR cmd IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('places:' || actor::TEXT || cmd::TEXT, 0));
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M03' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF missing_unlink THEN
            PERFORM food_places.require_access(h, (q->>'target')::UUID, q->>'kind', 'edit');
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF missing_unlink THEN
        IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB OR q->>'kind' NOT IN ('place', 'visit')
            THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        PERFORM food_places.require_access(h, (q->>'target')::UUID, q->>'kind', 'edit');
        job := (q->>'usage')::UUID;
        DELETE FROM food_places.missing_media_references WHERE target_id = (q->>'target')::UUID
            AND usage_id = job;
    ELSE
        job := food_places.change_portability(h, q);
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M03', CASE WHEN missing_unlink THEN 'media.missing.unlink'
        ELSE q->>'op' END, fingerprint, job);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, CASE WHEN missing_unlink THEN 'M03'
        ELSE 'M10' END,
        CASE WHEN missing_unlink THEN 'media.missing.unlink' ELSE q->>'op' END, job);
    RETURN job;
EXCEPTION
    WHEN data_exception OR not_null_violation OR check_violation THEN
        RAISE EXCEPTION 'invalid section request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_food_places_base(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    is_plan BOOLEAN := q->>'op' = 'plan' OR q->>'op' LIKE 'plan.%';
    is_visit BOOLEAN := q->>'op' = 'visit' OR q->>'op' LIKE 'visit.%';
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF cmd IS NULL OR q IS NULL OR octet_length(q::TEXT) > 32768 THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('places:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = h AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M03' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF q->>'op' = 'list.trash' OR q->>'op' = 'visit.delete' THEN
            PERFORM 1 FROM account_platform.resources WHERE id = prior.result_ref
                AND owner_id = actor
                AND module = 'M03'
                AND kind = CASE WHEN q->>'op' = 'visit.delete' THEN 'visit'
                ELSE 'collection' END
                AND deleted_at IS NOT NULL FOR UPDATE;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
        ELSIF q->>'op' = 'visit.respond' THEN
            PERFORM 1 FROM food_places.visit_participants vp
            JOIN account_platform.resources r ON r.id = vp.visit_id
            WHERE vp.visit_id = prior.result_ref AND vp.account_id = actor
                AND r.module = 'M03' AND r.kind = 'visit' AND r.deleted_at IS NULL
                AND app_internal.can_read_resource(h, prior.result_ref);
            IF NOT FOUND THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
        ELSIF q->>'op' LIKE 'list.%' THEN
            PERFORM food_places.require_access(h, prior.result_ref, 'collection',
                CASE WHEN q->>'op' IN ('list.add', 'list.remove', 'list.note', 'list.move',
                'list.edit')
                THEN 'edit' ELSE 'owner' END);
            IF EXISTS (SELECT FROM jsonb_array_elements_text(COALESCE(q->'places', '[]') ||
                jsonb_build_array(q->>'place', q->>'peer')) x
                WHERE x.value IS NOT NULL AND NOT app_internal.can_read_resource(h, x.value::UUID))
                THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
        ELSIF is_visit THEN
            PERFORM food_places.require_access(h, prior.result_ref, 'visit',
                CASE WHEN q->>'op' = 'visit.grant' THEN 'owner'
                WHEN q->>'op' = 'visit.revoke' THEN 'revoke' ELSE 'edit' END);
            IF q->>'op' = 'visit' AND NULLIF(q->>'place', '') IS NOT NULL
                AND NOT app_internal.can_read_resource(h, (q->>'place')::UUID) THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
        ELSIF is_plan THEN
            PERFORM food_places.require_access(h, prior.result_ref, 'date_plan',
                CASE WHEN q->>'op' = 'plan.grant' THEN 'owner'
                WHEN q->>'op' = 'plan.revoke' THEN 'revoke'
                WHEN q->>'op' IN ('plan.cancel', 'plan.complete', 'plan.postpone') THEN 'edit'
                ELSE 'edit' END);
            IF NULLIF(q->>'place', '') IS NOT NULL
                AND NOT app_internal.can_read_resource(h, (q->>'place')::UUID) THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
        ELSE
            PERFORM food_places.require_access(h, prior.result_ref, 'place',
                CASE WHEN q->>'op' = 'place' THEN 'edit' ELSE 'owner' END);
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF q->>'op' LIKE 'list.%' THEN
        target := food_places.change_collection(h, actor, q);
    ELSIF is_plan THEN
        target := food_places.change_plan(h, actor, cmd, q);
    ELSIF is_visit THEN
        target := food_places.change_visit(h, actor, cmd, q);
    ELSE
        target := food_places.change_place(h, actor, q);
    END IF;
    IF NOT EXISTS (SELECT FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = h
        AND expires_at > clock_timestamp() AND revoked_at IS NULL) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M03', q->>'op', fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M03', q->>'op', target);
    RETURN target;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_food_places_integrations(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    result UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
BEGIN
    IF COALESCE(q->>'op', '') NOT IN ('trip.add', 'expense.create', 'expense.link', 'expense.unlink')
        THEN
        RETURN app_internal.write_food_places_references(h, cmd, q);
    END IF;
    IF actor IS NULL OR cmd IS NULL OR q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
        RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    target := (q->>'target')::UUID;
    PERFORM food_places.require_access(h, target, CASE WHEN q->>'op' = 'trip.add' THEN 'place'
        ELSE 'visit' END,
        CASE WHEN q->>'op' = 'trip.add' THEN 'read' ELSE 'edit' END);
    PERFORM pg_advisory_xact_lock(hashtextextended('places:' || actor::TEXT || cmd::TEXT, 0));
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M03' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF q->>'op' = 'trip.add' AND NOT EXISTS (
            SELECT FROM account_platform.resources r WHERE r.id = (q->>'trip')::UUID
            AND r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
            AND
            (r.owner_id = actor OR EXISTS (SELECT FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            AND s.state = 'active'
            WHERE g.resource_id = r.id AND g.grantee_id = actor AND g.role = 'editor'
            AND g.revoked_at IS NULL))
        ) THEN
            RAISE EXCEPTION 'trip unavailable' USING ERRCODE = '42501';
        END IF;
        IF q->>'op' LIKE 'expense.%' AND NOT EXISTS (
            SELECT FROM account_platform.resources r WHERE r.id = prior.result_ref
            AND r.module = 'M07' AND r.kind = 'expense' AND r.owner_id = actor
            AND r.deleted_at IS NULL
        ) THEN
            RAISE EXCEPTION 'expense unavailable' USING ERRCODE = '42501';
        END IF;
        RETURN prior.result_ref;
    END IF;
    CASE q->>'op'
    WHEN 'trip.add' THEN result := travel_planner.add_place_stop(h, (q->>'trip')::UUID, target, q->>
        'notes');
    WHEN 'expense.create' THEN result := budget_savings.create_personal_visit_expense(h, target, q);
    WHEN 'expense.link' THEN result := budget_savings.link_visit_expense(h, target, (q->>'expense')::UUID);
    WHEN 'expense.unlink' THEN
    result := (q->>'expense')::UUID;
    IF NOT EXISTS (SELECT FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id =
        e.id
        WHERE e.id = result AND r.owner_id = actor AND r.deleted_at IS NULL) THEN
    RAISE EXCEPTION 'expense unavailable' USING ERRCODE = '42501';
    END IF;
    DELETE FROM budget_savings.expense_sources WHERE expense_id = result
        AND source_id = target AND source_kind = 'visit';
END CASE;
INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
    result_ref)
VALUES (actor, cmd, 'M03', q->>'op', fingerprint, result);
INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
VALUES (gen_random_uuid(), actor, cmd, 'M03', q->>'op', target);
INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
VALUES (gen_random_uuid(), actor, cmd, CASE WHEN q->>'op' = 'trip.add' THEN 'M04'
    ELSE 'M07' END,
    q->>'op', CASE WHEN q->>'op' = 'trip.add' THEN (q->>'trip')::UUID
    ELSE result END);
RETURN result;
EXCEPTION WHEN data_exception OR check_violation OR not_null_violation THEN
RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
END
$$;

CREATE FUNCTION app_internal.write_food_places_menu(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
BEGIN
    IF COALESCE(q->>'op', '') NOT IN ('preference', 'preference.grant', 'preference.revoke',
        'dish', 'dish.archive', 'dish.preference', 'item', 'item.remove', 'item.review') THEN
        RETURN app_internal.write_food_places_reviews(h, cmd, q);
    END IF;
    IF actor IS NULL OR cmd IS NULL OR octet_length(q::TEXT) > 32768 THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('places:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = h AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M03' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF q->>'op' LIKE 'item%' THEN
            PERFORM food_places.require_access(h, (q->>'visit')::UUID, 'visit', 'read');
        ELSE
            PERFORM food_places.require_access(h, (q->>'place')::UUID, 'place', 'read');
        END IF;
        RETURN prior.result_ref;
    END IF;
    target := food_places.change_menu(h, actor, q);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M03', q->>'op', fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M03', q->>'op', target);
    RETURN target;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_food_places_references(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
BEGIN
    IF COALESCE(q->>'op', '') NOT IN ('media.attach', 'media.unlink', 'media.cover', 'diary.create',
        'diary.link', 'diary.unlink') THEN
        RETURN app_internal.write_food_places_menu(h, cmd, q);
    END IF;
    IF actor IS NULL OR cmd IS NULL OR octet_length(q::TEXT) > 32768 THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('places:' || actor::TEXT || cmd::TEXT, 0));
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M03' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        PERFORM food_places.require_access(h, (q->>'target')::UUID, q->>'kind', 'edit');
        RETURN prior.result_ref;
    END IF;
    target := food_places.change_references(h, actor, cmd, q);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M03', q->>'op', fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M03', q->>'op', (q->>'target')::UUID);
    RETURN target;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_food_places_reviews(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    target UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
BEGIN
    IF COALESCE(q->>'op', '') NOT IN ('review', 'review.grant', 'review.revoke') THEN
        RETURN app_internal.write_food_places_base(h, cmd, q);
    END IF;
    IF actor IS NULL OR cmd IS NULL OR octet_length(q::TEXT) > 32768 THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('places:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = h AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M03' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        PERFORM food_places.require_access(h, prior.result_ref, 'visit_review', 'owner');
        IF NOT app_internal.can_read_resource(h, (q->>'visit')::UUID) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN prior.result_ref;
    END IF;
    target := food_places.change_review(h, actor, q);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M03', q->>'op', fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M03', q->>'op', target);
    RETURN target;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_food_places_trash(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    op TEXT := q->>'op';
    target UUID := (q->>'id')::UUID;
    target_kind TEXT;
    item UUID;
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    title TEXT;
BEGIN
    IF COALESCE(op, '') NOT IN ('place.trash', 'visit.delete', 'list.trash', 'list.restore') THEN
        RETURN app_internal.write_food_places_integrations(h, cmd, q);
    END IF;
    target_kind := CASE op WHEN 'place.trash' THEN 'place' WHEN 'visit.delete' THEN 'visit'
        ELSE 'collection' END;
    IF actor IS NULL OR cmd IS NULL OR target IS NULL OR q->'confirmed' IS DISTINCT
        FROM 'true'::JSONB THEN
        RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('places:' || actor::TEXT || cmd::TEXT, 0));
    SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id = actor
        AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M03' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF NOT EXISTS (SELECT FROM account_platform.resources WHERE id = target
            AND owner_id = actor AND module = 'M03') THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN prior.result_ref;
    END IF;
    IF op = 'list.restore' THEN
        SELECT t.id INTO item FROM account_platform.trashed_items t
            JOIN account_platform.resources r ON r.id = t.source_id
        WHERE t.source_id = target AND t.source_module = 'M03' AND t.source_type = target_kind
            AND t.owner_id = actor
            AND t.state = 'trashed' AND r.version = (q->>'version')::BIGINT FOR UPDATE OF t, r;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'restore unavailable' USING ERRCODE = '42501';
        END IF;
        UPDATE account_platform.trashed_items SET state = 'restored'
            WHERE id = item;
    ELSE
        PERFORM food_places.require_access(h, target, target_kind, 'owner', (q->>'version')::BIGINT);
        title := CASE target_kind WHEN 'place' THEN (SELECT name FROM food_places.places
            WHERE id = target)
        WHEN 'collection' THEN (SELECT name FROM food_places.collections
            WHERE id = target)
        ELSE (SELECT 'Lần ghé ' || visited_on::TEXT FROM food_places.visits
            WHERE id = target) END;
        INSERT INTO account_platform.trashed_items(owner_id, space_id, source_module, source_type,
            source_id, title_key)
        SELECT actor, (SELECT space_id FROM account_platform.resource_grants
            WHERE resource_id = target
            AND revoked_at IS NULL LIMIT 1), 'M03', target_kind, target, title
            RETURNING id INTO item;
        UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
        WHERE resource_id = target AND revoked_at IS NULL;
        UPDATE account_platform.resources SET deleted_at = clock_timestamp()
            WHERE id = target;
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M03', op, fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M03', op, target);
    RETURN target;
EXCEPTION
    WHEN data_exception OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;
