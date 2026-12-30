-- Food Places / Places

CREATE FUNCTION app_internal.apply_food_places_trash_transition()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    r account_platform.resources%ROWTYPE;
    command UUID := gen_random_uuid();
    rev BIGINT;
BEGIN
    IF OLD.state = NEW.state THEN
        RETURN NEW;
    END IF;
    SELECT * INTO r FROM account_platform.resources WHERE id = OLD.source_id
        AND module = 'M03'
        AND kind = OLD.source_type AND owner_id = OLD.owner_id AND deleted_at IS NOT NULL FOR UPDATE;
    IF NOT FOUND OR OLD.state <> 'trashed' THEN
        RAISE EXCEPTION 'place recovery unavailable' USING ERRCODE = '23505';
    END IF;
    IF NEW.state = 'restored' THEN
        IF OLD.expires_at <= clock_timestamp() THEN
            RAISE EXCEPTION 'restore expired' USING ERRCODE = '23505';
        END IF;
        UPDATE account_platform.resources SET deleted_at = NULL, version = version+1
        WHERE id = OLD.source_id RETURNING version INTO rev;
    ELSIF NEW.state = 'purged' THEN
        -- Keep an unsearchable identity tombstone for independent references.
        IF OLD.source_type = 'place' THEN
            UPDATE food_places.places SET name = 'Đã xóa', categories = ARRAY['other'], tags = '{}',
                details = '{}', is_archived = TRUE, updated_at = clock_timestamp()
                WHERE id = OLD.source_id;
            UPDATE food_places.visit_items SET dish_id = NULL WHERE dish_id IN
            (SELECT id FROM food_places.dishes WHERE place_id = OLD.source_id);
            DELETE FROM food_places.dish_preferences WHERE dish_id IN
            (SELECT id FROM food_places.dishes WHERE place_id = OLD.source_id);
            DELETE FROM food_places.dishes WHERE place_id = OLD.source_id;
            DELETE FROM food_places.place_covers WHERE place_id = OLD.source_id;
        ELSIF OLD.source_type = 'visit' THEN
            UPDATE food_places.visits SET notes = '', activity = '', visited_time = NULL, visited_on
                = DATE '1900-01-01',
                plan_id = NULL, updated_at = clock_timestamp()
            WHERE id = OLD.source_id;
            UPDATE food_places.visit_items SET label = 'Đã xóa', dish_id = NULL, quantity = NULL,
                observed_price = NULL, currency = NULL, archived = TRUE
                WHERE visit_id = OLD.source_id;
            DELETE FROM food_places.visit_participants WHERE visit_id = OLD.source_id;
            DELETE FROM food_places.diary_links WHERE visit_id = OLD.source_id;
        ELSIF OLD.source_type = 'collection' THEN
            UPDATE food_places.collections SET name = 'Đã xóa', description = '', is_archived = TRUE
                WHERE id = OLD.source_id;
            DELETE FROM food_places.collection_entries WHERE collection_id = OLD.source_id;
        END IF;
        UPDATE account_platform.trashed_items SET title_key = 'Đã xóa'
            WHERE id = OLD.id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = OLD.source_id
            RETURNING version INTO rev;
    ELSE
        RAISE EXCEPTION 'invalid trash transition' USING ERRCODE = '23505';
    END IF;
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash,
        result_ref)
    VALUES (OLD.owner_id, command, 'M03', 'trash.' || NEW.state,
        encode(sha256(convert_to(jsonb_build_array(OLD.id, NEW.state)::TEXT, 'UTF8')), 'hex'), OLD.source_id);
    INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action,
        resource_id)
    VALUES (gen_random_uuid(), OLD.owner_id, command, 'M03', 'trash.' || NEW.state, OLD.source_id);
    RETURN NEW;
END
$$;

CREATE FUNCTION food_places.access_info(h TEXT, target UUID)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'id', r.id, 'version', r.version, 'created', r.created_at,
        'role', CASE WHEN r.owner_id = actor THEN 'owner'
        WHEN EXISTS (SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state = 'active'
        WHERE g.resource_id = r.id AND g.grantee_id = actor AND g.role = 'editor'
        AND g.revoked_at IS NULL) THEN 'editor' ELSE 'viewer' END,
        'frozen', EXISTS (SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
        AND s.state <> 'active'
        WHERE g.resource_id = r.id AND g.revoked_at IS NULL AND (r.owner_id = actor
        OR g.grantee_id = actor)),
        'grant', CASE WHEN r.owner_id = actor THEN (
        SELECT jsonb_build_object('id', g.id, 'role', g.role) FROM account_platform.resource_grants
        g
        WHERE g.resource_id = r.id AND g.revoked_at IS NULL ORDER BY g.granted_at DESC LIMIT 1) END,
        'partner', CASE WHEN r.owner_id = actor THEN (SELECT jsonb_build_object('name', COALESCE(
        recipient_name, 'Người đồng hành'), 'space', space_id, 'recipient', recipient_id)
        FROM app_internal.resource_sharing_options(h, r.id) LIMIT 1) END)
    FROM account_platform.resources r CROSS JOIN LATERAL
    (SELECT app_internal.session_actor(h) actor) a
    WHERE r.id = target AND r.module = 'M03' AND app_internal.can_read_resource(h, target)
$$;

CREATE FUNCTION food_places.change_place(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target UUID := (q->>'id')::UUID;
    op TEXT := q->>'op';
    rev BIGINT := COALESCE((q->>'version')::BIGINT, 0);
    opt record;
BEGIN
    IF op = 'place' THEN
        RETURN food_places.save_place(h, actor, q);
    END IF;
    IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
        RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    PERFORM food_places.require_access(h, target, 'place', CASE WHEN op = 'revoke' THEN 'revoke'
        ELSE 'owner' END, rev);
    CASE op
    WHEN 'archive', 'unarchive' THEN
    UPDATE food_places.places SET is_archived = (op = 'archive'), updated_at = clock_timestamp()
        WHERE id = target;
    UPDATE account_platform.resources SET version = version+1 WHERE id = target;
    WHEN 'grant' THEN
    SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target)
        WHERE role = q->>'role'
        AND space_id = (q->>'space')::UUID AND recipient_id = (q->>'recipient')::UUID;
    IF NOT FOUND THEN RAISE EXCEPTION 'sharing denied' USING ERRCODE = '42501';
    END IF;
    PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), target, opt.space_id, opt.recipient_id,
        opt.role, rev, TRUE);
    WHEN 'revoke' THEN
        PERFORM app_internal.revoke_resource_grant(h, gen_random_uuid(), target, (q->>'grant')::UUID,
            rev, TRUE);
    ELSE
        RAISE EXCEPTION 'unknown operation' USING ERRCODE = '22023';
    END CASE;
    RETURN target;
    END
$$;

CREATE FUNCTION food_places.coordinate_pair(raw TEXT)
RETURNS NUMERIC[]
LANGUAGE sql IMMUTABLE STRICT
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
    SELECT CASE WHEN raw ~ '^-?[0-9]+(\.[0-9]+)?,\s*-?[0-9]+(\.[0-9]+)?$'
    THEN string_to_array(raw, ',')::NUMERIC[] END
$_$;

CREATE FUNCTION food_places.discover(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    list_id UUID := NULLIF(q->>'list', '')::UUID;
    min_rating NUMERIC := NULLIF(q->>'rating', '')::NUMERIC;
    since_date DATE := NULLIF(q->>'since', '')::DATE;
    page_offset INT := GREATEST(0, COALESCE((q->>'offset')::INT, 0));
    result JSONB;
BEGIN
    IF actor IS NULL OR (list_id IS NOT NULL AND NOT app_internal.can_read_resource(h, list_id))
        THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF min_rating IS NOT NULL AND min_rating NOT BETWEEN 1 AND 5 THEN
        RAISE EXCEPTION 'invalid rating' USING ERRCODE = '22023';
    END IF;
    WITH visible_visits AS MATERIALIZED (
        SELECT v.id, v.place_id, v.visited_on FROM food_places.visits v
        WHERE app_internal.can_read_resource(h, v.id)
    ), visit_stats AS (
        SELECT place_id, count(*) AS total, max(visited_on) AS last_visit
        FROM visible_visits GROUP BY place_id
    ), ratings AS (
        SELECT v.place_id, avg(r.overall) AS average, count(*) AS samples
        FROM visible_visits v JOIN food_places.visit_reviews r ON r.visit_id = v.id
        WHERE app_internal.can_read_resource(h, r.id) GROUP BY v.place_id
    ), prefs AS (
        SELECT place_id, bool_or(favorite AND account_id = actor) AS mine_favorite,
        bool_or(revisit IS TRUE AND account_id = actor) AS mine_revisit,
        bool_or(favorite AND account_id <> actor) AS other_favorite
        FROM food_places.place_preferences WHERE app_internal.can_read_resource(h, id)
        GROUP BY place_id
    ), visible_lists AS (
        SELECT e.place_id, e.collection_id, c.is_wishlist
        FROM food_places.collection_entries e JOIN food_places.collections c ON c.id = e.collection_id
        WHERE NOT c.is_archived AND app_internal.can_read_resource(h, c.id)
    ), matched AS MATERIALIZED (
        SELECT p.*, r.owner_id, COALESCE(v.total, 0) AS visit_total, v.last_visit,
        COALESCE(f.mine_favorite, FALSE) AS favorite, COALESCE(f.mine_revisit, FALSE) AS revisit,
        COALESCE(f.other_favorite, FALSE) AS other_favorite, t.average, t.samples
        FROM food_places.places p JOIN account_platform.resources r ON r.id = p.id
        LEFT JOIN visit_stats v ON v.place_id = p.id LEFT JOIN prefs f ON f.place_id = p.id
        LEFT JOIN ratings t ON t.place_id = p.id
        WHERE NOT p.is_archived AND app_internal.can_read_resource(h, p.id)
        AND (COALESCE(q->>'text', '') = '' OR strpos(lower(concat_ws(' ', p.name, p.details->>'note',
        array_to_string(p.tags, ' '))), lower(q->>'text')) > 0)
        AND (COALESCE(q->>'category', '') = '' OR q->>'category' = ANY(p.categories))
        AND (COALESCE(q->>'area', '') = '' OR strpos(lower(concat_ws(' ', p.details->>'area',
        p.details->>'address')), lower(q->>'area')) > 0)
        AND NOT EXISTS (SELECT FROM regexp_split_to_table(COALESCE(q->>'tags', ''), ',') tag
        WHERE btrim(tag) <> '' AND lower(btrim(tag)) NOT IN (SELECT lower(t)
        FROM unnest(p.tags) t))
        AND (COALESCE(q->>'price', '') = '' OR p.details->>'price' = q->>'price')
        AND (COALESCE(q->>'by', '') = '' OR (q->>'by' = 'me') = (r.owner_id = actor))
        AND (list_id IS NULL OR EXISTS (SELECT FROM visible_lists l
        WHERE l.place_id = p.id AND l.collection_id = list_id))
        AND (COALESCE(q->>'pool', '') <> 'wishlist' OR EXISTS (SELECT
        FROM visible_lists l WHERE l.place_id = p.id AND l.is_wishlist))
        AND (COALESCE(q->>'favorite', '') = '' OR (q->>'favorite' = 'mine'
        AND COALESCE(f.mine_favorite, FALSE))
        OR (q->>'favorite' = 'both' AND COALESCE(f.mine_favorite, FALSE)
        AND COALESCE(f.other_favorite, FALSE)))
        AND (COALESCE(q->>'revisit', '') = '' OR COALESCE(f.mine_revisit, FALSE))
        AND (COALESCE(q->>'visited', '') = '' OR (q->>'visited' = 'yes') = (COALESCE(v.total, 0) > 0))
        AND (COALESCE(q->>'planned', '') = '' OR EXISTS (SELECT FROM food_places.date_plans dp
        WHERE dp.primary_place_id = p.id AND dp.status IN ('idea', 'scheduled', 'postponed')
        AND app_internal.can_read_resource(h, dp.id)))
        AND (min_rating IS NULL OR t.average >= min_rating)
        AND (since_date IS NULL OR v.last_visit >= since_date)
    ), page AS (
        SELECT * FROM matched ORDER BY lower(name), id LIMIT 24 OFFSET page_offset
    ), picked AS (
        SELECT * FROM matched ORDER BY md5(id::TEXT || COALESCE(q->>'seed', '')), id LIMIT 1
    ), visits_in_scope AS (
        SELECT v.* FROM visible_visits v JOIN matched m ON m.id = v.place_id
    ), spending AS (
        SELECT e.currency, sum(budget_savings.expense_net_amount(e.id)) AS amount
        FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id = e.id
        WHERE e.status = 'confirmed' AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,
        e.id)
        AND EXISTS (SELECT FROM budget_savings.expense_sources l
        JOIN visits_in_scope v ON v.id = l.source_id
        WHERE l.expense_id = e.id AND l.source_kind = 'visit')
        GROUP BY e.currency
    ), months AS (
        SELECT to_char(visited_on, 'YYYY-MM') AS month, count(*) AS total
        FROM visits_in_scope GROUP BY 1
    ), mix AS (
        SELECT categories[1] AS category, count(*) AS total FROM matched
        GROUP BY 1
    )
    SELECT jsonb_build_object(
        'count', (SELECT count(*) FROM matched), 'size', 24,
        'places', COALESCE((SELECT jsonb_agg(food_places.place_card(h, base)
        || jsonb_build_object('visits', p.visit_total, 'lastVisited', p.last_visit,
        'rating', p.average, 'ratingSamples', p.samples) ORDER BY lower(p.name), p.id)
        FROM page p JOIN food_places.places base ON base.id = p.id), '[]'),
        'picked', CASE WHEN q ? 'seed' THEN (SELECT food_places.place_card(h, base)
        FROM picked p JOIN food_places.places base ON base.id = p.id)
        ELSE NULL END,
        'insights', jsonb_build_object(
        'saved', (SELECT count(*) FROM matched),
        'distinctVisited', (SELECT count(*) FROM matched WHERE visit_total > 0),
        'totalVisits', (SELECT count(*) FROM visits_in_scope),
        'revisited', (SELECT count(*) FROM matched WHERE visit_total >= 2),
        'favorites', (SELECT count(*) FROM matched WHERE favorite),
        'wishlistEntries', (SELECT count(*) FROM visible_lists l JOIN matched m ON m.id = l.place_id
        WHERE l.is_wishlist),
        'spending', COALESCE((SELECT jsonb_agg(jsonb_build_object('currency', currency, 'amount',
        amount::TEXT)
        ORDER BY currency) FROM spending), '[]'),
        'months', COALESCE((SELECT jsonb_agg(to_jsonb(m) ORDER BY month)
        FROM months m), '[]'),
        'categoryMix', COALESCE((SELECT jsonb_agg(to_jsonb(m) ORDER BY category)
        FROM mix m), '[]'),
        'mostVisited', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', id, 'name', name,
        'visits', visit_total)
        ORDER BY visit_total DESC, name, id) FROM (SELECT * FROM matched
        WHERE visit_total > 0
        ORDER BY visit_total DESC, name, id LIMIT 10) top_places), '[]')
    )
    ) INTO result;
    RETURN result;
EXCEPTION
    WHEN data_exception THEN
        RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION food_places.overview(h TEXT)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    viewer_zone TEXT;
    result JSONB;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    viewer_zone := app_internal.calendar_edit_recipient_timezone(actor);
    WITH upcoming AS (
        SELECT p, CASE WHEN e.is_all_day THEN e.start_date::TIMESTAMP AT TIME ZONE viewer_zone
        ELSE e.start_at END AS begins_at
        FROM food_places.date_plans p
        JOIN couple_calendar.event_source_links l ON l.source_resource_id = p.id
        AND l.purpose = 'calendar' AND l.scope = 'event' AND l.state IN ('linked', 'pending_sync',
        'conflict')
        JOIN couple_calendar.events e ON e.id = l.event_id
        WHERE p.status = 'scheduled' AND e.status IN ('tentative', 'confirmed')
        AND app_internal.can_read_resource(h, p.id) AND app_internal.can_read_resource(h, e.id)
        AND ((e.is_all_day AND e.start_date >= (now() AT TIME ZONE viewer_zone)::DATE)
        OR (NOT e.is_all_day AND e.start_at >= now()))
        ORDER BY begins_at, p.id LIMIT 5
    ), recent AS (
        SELECT v FROM food_places.visits v WHERE app_internal.can_read_resource(h, v.id)
        ORDER BY v.visited_on DESC, v.visited_time DESC NULLS LAST, v.id DESC LIMIT 5
    ), wishlist AS (
        SELECT DISTINCT ON (p.id) p.id, p.name, e.priority, e.added_at
        FROM food_places.collection_entries e JOIN food_places.collections c ON c.id = e.collection_id
        JOIN food_places.places p ON p.id = e.place_id
        WHERE c.is_wishlist AND NOT c.is_archived AND NOT p.is_archived
        AND app_internal.can_read_resource(h, c.id) AND app_internal.can_read_resource(h, p.id)
        ORDER BY p.id, e.priority DESC, e.added_at DESC
    ), shared AS (
        SELECT p.id, p.name FROM food_places.places p JOIN account_platform.resources r ON r.id = p.id
        WHERE NOT p.is_archived AND app_internal.can_read_resource(h, p.id)
        AND EXISTS (SELECT FROM account_platform.resource_grants g
        WHERE g.resource_id = p.id AND g.revoked_at IS NULL
        AND (r.owner_id = actor OR g.grantee_id = actor))
        ORDER BY lower(p.name), p.id LIMIT 5
    )
    SELECT jsonb_build_object(
        'upcoming', COALESCE((SELECT jsonb_agg(food_places.plan_card(h, u.p)
        ORDER BY u.begins_at, (u.p).id)
        FROM upcoming u), '[]'),
        'recent', COALESCE((SELECT jsonb_agg(food_places.visit_card(h, r.v)
        ORDER BY (r.v).visited_on DESC, (r.v).visited_time DESC NULLS LAST, (r.v).id DESC)
        FROM recent r), '[]'),
        'wishlist', COALESCE((SELECT jsonb_agg(to_jsonb(w) ORDER BY priority DESC, added_at DESC, id)
        FROM (SELECT * FROM wishlist ORDER BY priority DESC, added_at DESC, id LIMIT 5) w), '[]'),
        'shared', COALESCE((SELECT jsonb_agg(to_jsonb(s) ORDER BY lower(name), id)
        FROM shared s), '[]')
    ) INTO result;
    RETURN result;
END
$$;

CREATE FUNCTION food_places.require_access(
    h TEXT,
    target UUID,
    expected_kind TEXT,
    need TEXT,
    revision BIGINT DEFAULT NULL::BIGINT
)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    r account_platform.resources%ROWTYPE;
    actor UUID := app_internal.session_actor(h);
BEGIN
    SELECT * INTO r FROM account_platform.resources WHERE id = target
        AND module = 'M03'
        AND kind = expected_kind AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(h, target) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF actor = r.owner_id AND need NOT IN ('read', 'revoke') THEN
        PERFORM 1 FROM account_platform.couple_spaces s
        JOIN account_platform.resource_grants g ON g.space_id = s.id
        WHERE g.resource_id = target AND g.revoked_at IS NULL FOR SHARE OF s, g;
        IF EXISTS (SELECT FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id = g.space_id
            WHERE g.resource_id = target AND g.revoked_at IS NULL AND s.state <> 'active') THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
    ELSIF actor <> r.owner_id THEN
        PERFORM 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id
            AND s.state = 'active'
        WHERE g.resource_id = target AND g.grantee_id = actor AND g.revoked_at IS NULL
            AND (need = 'read' OR (need = 'edit' AND g.role = 'editor')) FOR SHARE OF s, g;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
    END IF;
    IF revision IS NOT NULL AND revision <> r.version THEN
        RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
    END IF;
END
$$;

CREATE FUNCTION food_places.restore_section(h TEXT, payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    actor UUID := app_internal.session_actor(h);
    ids UUID[];
    t TEXT;
    condition TEXT;
    ROWS JSONB;
    skipped INTEGER := 0;
    missing INTEGER := 0;
    withheld INTEGER := 0;
BEGIN
    IF actor IS NULL OR payload->>'section' <> 'm03.food_places' OR payload->>'schema_version' <>
        '1' THEN
        RAISE EXCEPTION 'invalid section' USING ERRCODE = '22023';
    END IF;
    SELECT COALESCE(array_agg(s.id), '{}'::UUID[]) INTO ids
    FROM jsonb_populate_recordset(NULL::account_platform.resources, payload->'resources') s
    WHERE s.module = 'M03' AND s.owner_id = actor AND s.kind IN
    ('place', 'collection', 'date_plan', 'visit', 'visit_review', 'place_preference')
        AND (NOT EXISTS (SELECT FROM account_platform.resources live
        WHERE live.id = s.id)
        OR EXISTS (SELECT FROM account_platform.resources live WHERE live.id = s.id
        AND live.owner_id = actor AND live.module = 'M03'))
        AND CASE s.kind
    WHEN 'place' THEN NOT EXISTS (SELECT FROM food_places.places x
        WHERE x.id = s.id)
    WHEN 'collection' THEN NOT EXISTS (SELECT FROM food_places.collections x
        WHERE x.id = s.id)
    WHEN 'date_plan' THEN NOT EXISTS (SELECT FROM food_places.date_plans x
        WHERE x.id = s.id)
    WHEN 'visit' THEN NOT EXISTS (SELECT FROM food_places.visits x
        WHERE x.id = s.id)
    WHEN 'visit_review' THEN NOT EXISTS (SELECT FROM food_places.visit_reviews x
        WHERE x.id = s.id)
    WHEN 'place_preference' THEN NOT EXISTS (SELECT FROM food_places.place_preferences x
        WHERE x.id = s.id)
    ELSE FALSE END;
    INSERT INTO account_platform.resources
    SELECT s.* FROM jsonb_populate_recordset(NULL::account_platform.resources, payload->'resources')
        s
    WHERE s.id = ANY(ids) ON CONFLICT(id) DO NOTHING;
    FOR t, condition IN SELECT * FROM (VALUES
        ('places', 'x.id=ANY($1)'),
        ('collections', 'x.id=ANY($1)'),
        ('date_plans',
        'x.id=ANY($1) AND EXISTS(SELECT FROM food_places.places p WHERE p.id=x.primary_place_id)
      AND (x.collection_id IS NULL OR EXISTS(SELECT FROM food_places.collections c WHERE c.id=x.collection_id))'),
        ('visits',
        'x.id=ANY($1) AND EXISTS(SELECT FROM food_places.places p WHERE p.id=x.place_id)
      AND (x.plan_id IS NULL OR EXISTS(SELECT FROM food_places.date_plans p WHERE p.id=x.plan_id))'),
        ('visit_reviews',
        'x.id=ANY($1) AND EXISTS(SELECT FROM food_places.visits v WHERE v.id=x.visit_id)'),
        ('place_preferences',
        'x.id=ANY($1) AND EXISTS(SELECT FROM food_places.places p WHERE p.id=x.place_id)'),
        ('date_plan_participants',
        'x.plan_id=ANY($1) AND EXISTS(SELECT FROM food_places.date_plans p WHERE p.id=x.plan_id)'),
        ('visit_participants',
        'x.visit_id=ANY($1) AND EXISTS(SELECT FROM food_places.visits v WHERE v.id=x.visit_id)'),
        ('collection_entries',
        'x.collection_id=ANY($1) AND EXISTS(SELECT FROM food_places.collections c WHERE c.id=x.collection_id)
       AND EXISTS(SELECT FROM food_places.places p WHERE p.id=x.place_id AND app_internal.can_read_resource($2,p.id))'),
        ('dishes',
        'x.place_id=ANY($1) AND EXISTS(SELECT FROM food_places.places p WHERE p.id=x.place_id)'),
        ('dish_preferences',
        'x.account_id=app_internal.session_actor($2) AND EXISTS(
       SELECT FROM food_places.dishes d WHERE d.id=x.dish_id AND d.place_id=ANY($1))'),
        ('visit_items',
        'x.visit_id=ANY($1) AND EXISTS(SELECT FROM food_places.visits v WHERE v.id=x.visit_id)
       AND (x.dish_id IS NULL OR EXISTS(SELECT FROM food_places.dishes d WHERE d.id=x.dish_id))'),
        ('dish_reviews',
        'x.reviewer_id=app_internal.session_actor($2) AND EXISTS(
       SELECT FROM food_places.visit_items i WHERE i.id=x.item_id AND i.visit_id=ANY($1))'),
        ('visit_review_revisions',
        'x.review_id=ANY($1) AND EXISTS(SELECT FROM food_places.visit_reviews v WHERE v.id=x.review_id)'),
        ('diary_links',
        'x.visit_id=ANY($1) AND EXISTS(SELECT FROM food_places.visits v WHERE v.id=x.visit_id)
       AND app_internal.can_read_resource($2,x.diary_id)'),
        ('place_covers',
        'x.place_id=ANY($1) AND EXISTS(SELECT FROM food_places.places p WHERE p.id=x.place_id)
       AND EXISTS(SELECT FROM media_library.media_usage_links u WHERE u.id=x.usage_id AND u.revoked_at IS NULL
         AND app_internal.can_read_resource($2,u.media_id))')
    ) spec(name, filter) LOOP
        EXECUTE format(
            'INSERT INTO food_places.%I SELECT x.* FROM jsonb_populate_recordset(NULL::food_places.%I,$3) x
      WHERE %s %s',
            t, t, condition, CASE WHEN t = 'collection_entries'
            THEN 'ON CONFLICT(collection_id,place_id) DO NOTHING' ELSE 'ON CONFLICT DO NOTHING' END)
        USING ids, h, COALESCE(payload->t, '[]'::JSONB);
    END LOOP;
    INSERT INTO food_places.missing_media_references(target_id, usage_id)
    SELECT (m->>'target')::UUID, (m->>'usage')::UUID FROM jsonb_array_elements(payload->'references'
        ->'media') m
    WHERE (m->>'target')::UUID = ANY(ids) AND NOT EXISTS (
        SELECT FROM media_library.media_usage_links u WHERE u.id = (m->>'usage')::UUID
        AND u.consumer_resource_id = (m->>'target')::UUID AND u.revoked_at IS NULL
        AND app_internal.can_read_resource(h, u.media_id)) ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS missing = ROW_COUNT;
    SELECT count(*) INTO skipped FROM unnest(ids) id WHERE NOT EXISTS (
        SELECT FROM food_places.places p WHERE p.id = id UNION ALL SELECT
        FROM food_places.collections c WHERE c.id = id
        UNION ALL SELECT FROM food_places.date_plans p WHERE p.id = id UNION ALL SELECT
        FROM food_places.visits v WHERE v.id = id
        UNION ALL SELECT FROM food_places.visit_reviews v WHERE v.id = id UNION ALL SELECT
        FROM food_places.place_preferences p WHERE p.id = id);
    SELECT count(*) INTO withheld FROM jsonb_populate_recordset(NULL::account_platform.resource_grants,
        COALESCE(payload->'grants', '[]')) g WHERE g.resource_id = ANY(ids)
        AND NOT EXISTS (
        SELECT FROM account_platform.resource_grants live WHERE live.id = g.id
        AND live.revoked_at IS NULL);
    RETURN jsonb_build_object('restored', cardinality(ids)-skipped, 'unavailable', skipped,
        'missingMedia', missing, 'withheldGrants', withheld, 'permissions', 'current');
END
$_$;

CREATE FUNCTION food_places.save_place(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    target UUID := (q->>'id')::UUID;
    title TEXT := btrim(q->>'name');
    categories_input TEXT[];
    tags_input TEXT[];
    info JSONB := q->'details';
BEGIN
    IF COALESCE(title, '') = '' OR length(title) > 180 OR title !~ '[^[:space:]]'
        OR jsonb_typeof(q->'name') IS DISTINCT FROM 'string'
        OR jsonb_typeof(info) IS DISTINCT FROM 'object'
        OR jsonb_typeof(q->'categories') IS DISTINCT FROM 'array'
        OR jsonb_typeof(q->'tags') IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'invalid place' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT FROM jsonb_each(info) WHERE KEY NOT IN
        ('brand', 'branch', 'address', 'area', 'map', 'source', 'coordinates', 'note', 'price',
        'menu')
        OR jsonb_typeof(value) <> 'string'
        OR (KEY IN ('map', 'source') AND value#>>'{}' <> '' AND value#>>'{}' !~
        '^https://[a-zA-Z0-9.-]+[.][a-zA-Z]+([/?#]|$)'))
        OR EXISTS (SELECT FROM jsonb_array_elements((q->'tags') || (q->'categories'))
        WHERE jsonb_typeof(value) <> 'string') THEN
        RAISE EXCEPTION 'invalid details' USING ERRCODE = '22023';
    END IF;
    categories_input := ARRAY(SELECT DISTINCT jsonb_array_elements_text(q->'categories'));
    tags_input := ARRAY(SELECT DISTINCT btrim(t) FROM jsonb_array_elements_text(q->'tags') t
        WHERE btrim(t) <> '');
    IF target IS NULL THEN
        -- One writer per creator across all duplicate keys (including two
        -- different names at one address). Other accounts' private adds stay independent.
        PERFORM pg_advisory_xact_lock(hashtextextended('place.create:' || actor::TEXT, 0));
        IF (q->>'distinctBranch') IS DISTINCT FROM 'true' AND EXISTS (
            SELECT FROM food_places.places p WHERE app_internal.can_read_resource(h, p.id)
            AND (lower(p.name) = lower(title) OR (NULLIF(info->>'map', '') = p.details->>'map')
            OR food_places.coordinate_pair(info->>'coordinates') = food_places.coordinate_pair(p.details
            ->>'coordinates')
            OR lower(NULLIF(info->>'address', '')) = lower(p.details->>'address'))) THEN
            RAISE EXCEPTION 'possible duplicate' USING ERRCODE = '40001';
        END IF;
        target := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
            VALUES (target, 'M03', 'place', actor);
        INSERT INTO food_places.places(id, name, categories, tags, details)
        VALUES (target, title, categories_input, tags_input, info);
    ELSE
        PERFORM food_places.require_access(h, target, 'place', 'edit', COALESCE((q->>'version')::BIGINT,
            0));
        UPDATE food_places.places SET name = title, categories = categories_input, tags = tags_input,
            details = info, updated_at = clock_timestamp() WHERE id = target
            AND NOT is_archived;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'inactive' USING ERRCODE = '42501';
        END IF;
        UPDATE account_platform.resources SET version = version+1 WHERE id = target;
    END IF;
    RETURN target;
END
$_$;

CREATE FUNCTION food_places.trash_impact(h TEXT, target UUID, target_kind TEXT)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF target_kind NOT IN ('place', 'visit', 'collection') OR NOT EXISTS (
        SELECT FROM account_platform.resources r WHERE r.id = target
        AND r.module = 'M03'
        AND r.kind = target_kind AND r.owner_id = app_internal.session_actor(h)
        AND r.deleted_at IS NULL
    ) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    RETURN jsonb_build_object(
        'visits', (SELECT count(*) FROM food_places.visits v WHERE target_kind = 'place'
        AND v.place_id = target
        AND app_internal.can_read_resource(h, v.id)),
        'plans', (SELECT count(*) FROM food_places.date_plans p WHERE target_kind = 'place'
        AND p.primary_place_id = target
        AND app_internal.can_read_resource(h, p.id)),
        'collections', (SELECT count(*) FROM food_places.collection_entries e
        WHERE target_kind = 'place' AND e.place_id = target
        AND app_internal.can_read_resource(h, e.collection_id)),
        'media', (SELECT count(*) FROM media_library.media_usage_links u
        WHERE u.consumer_resource_id = target
        AND u.consumer_module = 'M03' AND u.revoked_at IS NULL AND app_internal.can_read_resource(h,
        u.media_id)),
        'diaries', (SELECT count(*) FROM food_places.diary_links l
        WHERE l.visit_id = target
        AND app_internal.can_read_resource(h, l.diary_id)),
        'trips', (SELECT count(DISTINCT s.trip_id) FROM travel_planner.trip_stops s
        WHERE target_kind = 'place'
        AND s.place_id = target AND app_internal.can_read_resource(h, s.trip_id)),
        'expenses', (SELECT count(*) FROM budget_savings.expense_sources e
        WHERE e.source_id = target
        AND app_internal.can_read_resource(h, e.expense_id)));
END
$$;

CREATE FUNCTION food_places.place_card(h TEXT, p food_places.places)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT food_places.access_info(h, p.id) || jsonb_build_object(
        'name', p.name, 'categories', p.categories, 'tags', p.tags, 'details', p.details,
        'archived', p.is_archived, 'updated', p.updated_at)
$$;
