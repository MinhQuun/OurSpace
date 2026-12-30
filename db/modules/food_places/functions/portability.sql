-- Food Places / Portability

CREATE FUNCTION food_places.change_portability(h TEXT, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    job UUID := gen_random_uuid();
    op TEXT := q->>'op';
    requested_scope TEXT := q->>'scope';
    section JSONB;
    outcome JSONB;
    source UUID := NULLIF(q->>'source', '')::UUID;
    purpose TEXT;
BEGIN
    IF actor IS NULL OR q->'confirmed' IS DISTINCT FROM 'true'::JSONB
        OR requested_scope NOT IN ('personal', 'shared') OR requested_scope IS NULL THEN
        RAISE EXCEPTION 'invalid section request' USING ERRCODE = '22023';
    END IF;
    IF op = 'portability.restore' THEN
        SELECT payload INTO section FROM food_places.portability_sections s
        WHERE s.job_id = source AND s.account_id = actor AND s.purpose = 'backup'
            AND s.scope = requested_scope;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'backup unavailable' USING ERRCODE = '42501';
        END IF;
        outcome := food_places.restore_section(h, section);
        INSERT INTO account_platform.restore_jobs(id, account_id, scope, source_job_id, status,
            result_ref, completed_at)
        VALUES (job, actor, requested_scope, source, 'completed', 'm03.food_places:' || job,
            clock_timestamp());
        purpose := 'restore';
        section := outcome;
    ELSIF op = 'portability.backup' THEN
        INSERT INTO account_platform.backup_jobs(id, account_id, scope, status, result_ref,
            completed_at)
        VALUES (job, actor, requested_scope, 'completed', 'm03.food_places:' || job, clock_timestamp
            ());
        purpose := 'backup';
        section := food_places.portable_section(h, requested_scope, FALSE);
    ELSIF op = 'portability.export' THEN
        INSERT INTO account_platform.export_jobs(id, account_id, scope, status, result_ref,
            completed_at)
        VALUES (job, actor, requested_scope, 'completed', 'm03.food_places:' || job, clock_timestamp
            ());
        purpose := 'export';
        section := food_places.portable_section(h, requested_scope, TRUE);
    ELSE
        RAISE EXCEPTION 'invalid section request' USING ERRCODE = '22023';
    END IF;
    INSERT INTO food_places.portability_sections(job_id, account_id, purpose, scope, payload)
    VALUES (job, actor, purpose, requested_scope, section);
    RETURN job;
END
$$;

CREATE FUNCTION food_places.export_row(h TEXT, t TEXT, row_data JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    field TEXT;
    result JSONB := row_data;
    ref UUID;
BEGIN
    FOREACH field IN ARRAY CASE t
    WHEN 'date_plans' THEN ARRAY['primary_place_id', 'collection_id']
    WHEN 'visits' THEN ARRAY['place_id', 'plan_id']
    WHEN 'place_preferences' THEN ARRAY['place_id']
    ELSE ARRAY[]::TEXT[] END LOOP
    ref := NULLIF(row_data->>field, '')::UUID;
    IF ref IS NOT NULL AND NOT app_internal.can_read_resource(h, ref) THEN
        result := jsonb_set(result, ARRAY[field], 'null'::JSONB);
    END IF;
END LOOP;
IF t = 'visit_items' AND row_data->>'dish_id' IS NOT NULL AND NOT EXISTS (
    SELECT FROM food_places.dishes d WHERE d.id = (row_data->>'dish_id')::UUID
    AND app_internal.can_read_resource(h, d.place_id)) THEN
    result := jsonb_set(result, '{dish_id}', 'null'::JSONB);
END IF;
RETURN result;
END
$$;

CREATE FUNCTION food_places.portability_jobs(h TEXT)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id', job_id, 'purpose', purpose, 'scope', scope,
        'created', created_at, 'outcome', CASE WHEN purpose = 'restore' THEN payload END)
        ORDER BY created_at DESC), '[]') FROM food_places.portability_sections
    WHERE account_id = app_internal.session_actor(h)
$$;

CREATE FUNCTION food_places.portable_section(h TEXT, scope TEXT, for_export BOOLEAN)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID := app_internal.session_actor(h);
    ids UUID[];
    t TEXT;
    predicate TEXT;
    ROWS JSONB;
    result JSONB := '{}';
    refs JSONB;
BEGIN
    IF actor IS NULL OR scope NOT IN ('personal', 'shared', 'full_system') THEN
        RAISE EXCEPTION 'invalid section' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(array_agg(r.id), '{}'::UUID[]) INTO ids FROM account_platform.resources r
    WHERE r.module = 'M03' AND (
        (scope IN ('personal', 'full_system') AND r.owner_id = actor
        AND
        (r.deleted_at IS NULL OR EXISTS (SELECT FROM account_platform.trashed_items i
        WHERE i.source_id = r.id AND i.source_module = 'M03' AND i.state = 'trashed'
        AND i.expires_at > now())))
        OR (scope IN ('shared', 'full_system') AND r.deleted_at IS NULL
        AND app_internal.can_read_resource(h, r.id)
        AND EXISTS (SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = r.id AND g.revoked_at IS NULL AND (r.owner_id = actor
        OR g.grantee_id = actor)))
    );
    -- Child resources must also be visible through their parent.
    SELECT COALESCE(array_agg(x), '{}'::UUID[]) INTO ids FROM unnest(ids) x
        WHERE
    NOT EXISTS (SELECT FROM food_places.visit_reviews v WHERE v.id = x
        AND NOT(v.visit_id = ANY(ids))
        AND NOT app_internal.can_read_resource(h, v.visit_id))
        AND NOT EXISTS (SELECT FROM food_places.place_preferences p
        WHERE p.id = x AND NOT(p.place_id = ANY(ids))
        AND NOT app_internal.can_read_resource(h, p.place_id));
    SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id), '[]') INTO ROWS
    FROM account_platform.resources r WHERE r.id = ANY(ids);
    result := jsonb_build_object('schema_version', 1, 'section', 'm03.food_places', 'scope', scope,
        'resources', ROWS);
    SELECT COALESCE(jsonb_agg(to_jsonb(g) ORDER BY g.id), '[]') INTO ROWS
    FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id = g.space_id
    WHERE g.resource_id = ANY(ids) AND g.revoked_at IS NULL AND s.state = 'active'
        AND (g.grantee_id = actor OR g.granted_by = actor);
    result := result || jsonb_build_object('grants', ROWS);
    FOR t, predicate IN SELECT * FROM (VALUES
        ('places', 'x.id=ANY($1)'), ('collections', 'x.id=ANY($1)'),
        ('date_plans', 'x.id=ANY($1)'), ('visits', 'x.id=ANY($1)'),
        ('visit_reviews', 'x.id=ANY($1)'), ('place_preferences', 'x.id=ANY($1)'),
        ('date_plan_participants', 'x.plan_id=ANY($1)'), ('visit_participants', 'x.visit_id=ANY($1)'),
        ('collection_entries', 'x.collection_id=ANY($1) AND x.place_id=ANY($1)'),
        ('dishes', 'x.place_id=ANY($1)'),
        ('dish_preferences',
        'x.account_id=$2 AND EXISTS(SELECT FROM food_places.dishes d WHERE d.id=x.dish_id AND d.place_id=ANY($1))'),
        ('visit_items', 'x.visit_id=ANY($1)'),
        ('dish_reviews',
        'x.reviewer_id=$2 AND EXISTS(SELECT FROM food_places.visit_items i WHERE i.id=x.item_id AND i.visit_id=ANY($1))'),
        ('visit_review_revisions',
        'x.review_id=ANY($1) AND EXISTS(SELECT FROM account_platform.resources r WHERE r.id=x.review_id AND r.owner_id=$2)'),
        ('diary_links',
        'x.visit_id=ANY($1) AND (NOT $4 OR app_internal.can_read_resource($3,x.diary_id))'),
        ('place_covers',
        'x.place_id=ANY($1) AND EXISTS(SELECT FROM media_library.media_usage_links u WHERE u.id=x.usage_id AND u.revoked_at IS NULL AND (NOT $4 OR app_internal.can_read_resource($3,u.media_id)))')
    ) spec(name, condition) LOOP
        EXECUTE format(
            'SELECT coalesce(jsonb_agg(food_places.export_row($3,%L,to_jsonb(x))),''[]'')
      FROM food_places.%I x WHERE %s',
            t, t, predicate) INTO ROWS USING ids, actor, h, for_export;
        -- Backup retains unresolved internal references. Downloads redact them.
        IF NOT for_export THEN
            EXECUTE format(
                'SELECT coalesce(jsonb_agg(to_jsonb(x)),''[]'') FROM food_places.%I x WHERE %s', t,
                predicate)
            INTO ROWS USING ids, actor, h, for_export;
        END IF;
        result := result || jsonb_build_object(t, ROWS);
    END LOOP;
    SELECT jsonb_build_object(
        'media', COALESCE((SELECT jsonb_agg(jsonb_build_object('usage', u.id, 'target', u.consumer_resource_id,
        'media', u.media_id))
        FROM media_library.media_usage_links u WHERE u.consumer_module = 'M03'
        AND u.consumer_resource_id = ANY(ids)
        AND u.revoked_at IS NULL AND (NOT for_export OR app_internal.can_read_resource(h, u.media_id))),
        '[]'),
        'calendar', COALESCE((SELECT jsonb_agg(jsonb_build_object('link', l.id, 'source', l.source_resource_id,
        'event', l.event_id))
        FROM couple_calendar.event_source_links l WHERE l.source_resource_id = ANY(ids)
        AND l.state IN ('linked', 'pending_sync', 'conflict') AND (NOT for_export
        OR app_internal.can_read_resource(h, l.event_id))), '[]'),
        'trips', COALESCE((SELECT jsonb_agg(jsonb_build_object('stop', s.id, 'place', s.place_id,
        'trip', s.trip_id))
        FROM travel_planner.trip_stops s WHERE s.place_id = ANY(ids)
        AND (NOT for_export OR app_internal.can_read_resource(h, s.trip_id))), '[]'),
        'expenses', COALESCE((SELECT jsonb_agg(jsonb_build_object('source', s.source_id, 'expense',
        s.expense_id))
        FROM budget_savings.expense_sources s WHERE s.source_id = ANY(ids)
        AND (NOT for_export OR app_internal.can_read_resource(h, s.expense_id))), '[]')
    ) INTO refs;
    RETURN result || jsonb_build_object('references', refs);
END
$_$;

CREATE FUNCTION food_places.read_export(h TEXT, job UUID)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    scope TEXT;
BEGIN
    SELECT s.scope INTO scope FROM food_places.portability_sections s
    WHERE s.job_id = job AND s.account_id = app_internal.session_actor(h)
        AND s.purpose = 'export';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'export unavailable' USING ERRCODE = '42501';
    END IF;
    -- Re-evaluate current visibility at delivery.
    RETURN food_places.portable_section(h, scope, TRUE);
END
$$;
