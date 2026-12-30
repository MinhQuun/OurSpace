-- Bucket List / Commands

CREATE FUNCTION app_internal.write_bucket_list(h TEXT, cmd UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    prior app_internal.command_receipts%ROWTYPE;
    fingerprint TEXT := encode(sha256(convert_to(q::TEXT, 'UTF8')), 'hex');
    target UUID;
BEGIN
    IF COALESCE(q ->> 'op', '') <> 'export.create' THEN
        RETURN app_internal.write_bucket_list_0354(h, cmd, q);
    END IF;
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF cmd IS NULL OR q IS NULL OR octet_length(q::TEXT) > 65536 THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('bucket:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = h AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M06' OR prior.action <> 'export.create'
            OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        RETURN prior.result_ref;
    END IF;
    target := bucket_list.change_item(h, actor, q);
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M06', 'export.create', fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M06', 'export.create', target);
    RETURN target;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.write_bucket_list_0354(h TEXT, cmd UUID, q JSONB)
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
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF cmd IS NULL OR q IS NULL OR octet_length(q::TEXT) > 65536 THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('bucket:' || actor::TEXT || cmd::TEXT, 0));
    PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM account_platform.sessions WHERE token_hash = h AND account_id = actor
        AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = cmd;
    IF FOUND THEN
        IF prior.module <> 'M06' OR prior.request_hash <> fingerprint THEN
            RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
        END IF;
        IF NOT app_internal.can_read_resource(h, prior.result_ref)
            AND NOT EXISTS (
            SELECT FROM account_platform.resources WHERE id = prior.result_ref
            AND owner_id = actor AND module = 'M06'
        ) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN prior.result_ref;
    END IF;

    target := bucket_list.change_item(h, actor, q);
    IF NOT EXISTS (
        SELECT FROM account_platform.sessions WHERE account_id = actor
        AND token_hash = h
        AND expires_at > clock_timestamp() AND revoked_at IS NULL
    ) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;

    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (actor, cmd, 'M06', COALESCE(q->>'op', 'unknown'), fingerprint, target);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M06', COALESCE(q->>'op', 'unknown'), target);
    RETURN target;
EXCEPTION
    WHEN data_exception OR check_violation OR not_null_violation THEN
        RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
    END
$$;
