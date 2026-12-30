-- Food Places / Reviews

CREATE FUNCTION food_places.change_menu(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    op TEXT := q->>'op';
    target UUID := NULLIF(q->>'id', '')::UUID;
    place UUID := NULLIF(q->>'place', '')::UUID;
    visit UUID := NULLIF(q->>'visit', '')::UUID;
    dish UUID := NULLIF(q->>'dish', '')::UUID;
    rev BIGINT := COALESCE((q->>'version')::BIGINT, 0);
    price NUMERIC := NULLIF(q->>'price', '')::NUMERIC;
    curr TEXT := NULLIF(q->>'currency', '');
    qty NUMERIC := NULLIF(q->>'quantity', '')::NUMERIC;
    opt record;
    pref food_places.place_preferences%ROWTYPE;
BEGIN
    IF op IN ('preference', 'preference.grant', 'preference.revoke') THEN
        PERFORM food_places.require_access(h, place, 'place', 'read');
        PERFORM pg_advisory_xact_lock(hashtextextended('preference:' || place::TEXT || actor::TEXT,
            0));
        SELECT * INTO pref FROM food_places.place_preferences WHERE place_id = place
            AND account_id = actor FOR UPDATE;
        IF op = 'preference' THEN
            IF target IS NULL AND pref.id IS NULL THEN
                target := gen_random_uuid();
                INSERT INTO account_platform.resources(id, module, kind, owner_id)
                    VALUES (target, 'M03', 'place_preference', actor);
                INSERT INTO food_places.place_preferences(id, place_id, account_id, favorite,
                    revisit, note)
                VALUES (target, place, actor, COALESCE((q->>'favorite')::BOOLEAN, FALSE), (q->>
                    'revisit')::BOOLEAN, COALESCE(q->>'note', ''));
            ELSE
                IF target IS DISTINCT FROM pref.id THEN
                    RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
                END IF;
                PERFORM food_places.require_access(h, target, 'place_preference', 'owner', rev);
                UPDATE food_places.place_preferences SET favorite = COALESCE((q->>'favorite')::BOOLEAN,
                    FALSE),
                    revisit = (q->>'revisit')::BOOLEAN, note = COALESCE(q->>'note', '')
                    WHERE id = target;
                UPDATE account_platform.resources SET version = version+1
                    WHERE id = target;
            END IF;
        ELSE
            IF target IS DISTINCT FROM pref.id OR q->'confirmed' IS DISTINCT
                FROM 'true'::JSONB THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            PERFORM food_places.require_access(h, target, 'place_preference',
                CASE WHEN op = 'preference.grant' THEN 'owner' ELSE 'revoke' END, rev);
            IF op = 'preference.grant' THEN
                SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target)
                WHERE role = 'viewer' AND space_id = (q->>'space')::UUID
                    AND recipient_id = (q->>'recipient')::UUID;
                IF NOT FOUND THEN
                    RAISE EXCEPTION 'sharing denied' USING ERRCODE = '42501';
                END IF;
                PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), target, opt.space_id,
                    opt.recipient_id, 'viewer', rev, TRUE);
            ELSE
                PERFORM app_internal.revoke_resource_grant(h, gen_random_uuid(), target, (q->>
                    'grant')::UUID, rev, TRUE);
            END IF;
        END IF;
        RETURN target;
    END IF;
    IF op IN ('dish', 'dish.archive', 'dish.preference') THEN
        PERFORM food_places.require_access(h, place, 'place', CASE
            WHEN op = 'dish.preference' THEN 'read' ELSE 'edit' END);
        IF op = 'dish.preference' THEN
            IF NOT EXISTS (SELECT FROM food_places.dishes WHERE id = dish
                AND place_id = place AND NOT archived) THEN
                RAISE EXCEPTION 'dish unavailable' USING ERRCODE = '42501';
            END IF;
            INSERT INTO food_places.dish_preferences(dish_id, account_id, want_to_try, favorite)
            VALUES (dish, actor, COALESCE((q->>'want')::BOOLEAN, FALSE), COALESCE((q->>'favorite')::BOOLEAN,
                FALSE))
            ON CONFLICT(dish_id, account_id) DO UPDATE SET want_to_try = excluded.want_to_try,
                favorite = excluded.favorite;
            RETURN dish;
        END IF;
        IF op = 'dish.archive' THEN
            IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
                RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
            END IF;
            UPDATE food_places.dishes SET archived = TRUE, version = version+1
                WHERE id = target AND place_id = place AND version = rev;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
            END IF;
            RETURN target;
        END IF;
        IF target IS NULL THEN
            INSERT INTO food_places.dishes(place_id, name, kind, notes, reference_price, currency)
            VALUES (place, btrim(q->>'name'), q->>'kind', COALESCE(q->>'notes', ''), price, curr)
                RETURNING id INTO target;
        ELSE
            UPDATE food_places.dishes SET name = btrim(q->>'name'), kind = q->>'kind', notes =
                COALESCE(q->>'notes', ''),
                reference_price = price, currency = curr, version = version+1
            WHERE id = target AND place_id = place AND version = rev
                AND NOT archived;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
            END IF;
        END IF;
        RETURN target;
    END IF;
    IF op IN ('item', 'item.remove', 'item.review') THEN
        PERFORM food_places.require_access(h, visit, 'visit', CASE
            WHEN op = 'item.review' THEN 'read' ELSE 'edit' END);
        IF dish IS NOT NULL AND NOT EXISTS (SELECT FROM food_places.dishes d
            JOIN food_places.visits v
            ON v.place_id = d.place_id WHERE d.id = dish AND v.id = visit
            AND NOT d.archived) THEN
            RAISE EXCEPTION 'dish unavailable' USING ERRCODE = '42501';
        END IF;
        IF op = 'item.review' THEN
            IF NOT EXISTS (SELECT FROM food_places.visit_items i JOIN food_places.visit_participants
                p ON p.visit_id = i.visit_id
                WHERE i.id = target AND i.visit_id = visit AND NOT i.archived
                AND p.account_id = actor AND p.state = 'confirmed') THEN
                RAISE EXCEPTION 'item unavailable' USING ERRCODE = '42501';
            END IF;
            IF q->>'rating' IS NOT NULL AND ((q->>'rating')::NUMERIC NOT BETWEEN 1
                AND 5 OR mod((q->>'rating')::NUMERIC*2, 1) <> 0) THEN
                RAISE EXCEPTION 'invalid rating' USING ERRCODE = '22023';
            END IF;
            INSERT INTO food_places.dish_reviews(item_id, reviewer_id, rating, notes)
            VALUES (target, actor, (q->>'rating')::NUMERIC, COALESCE(q->>'notes', ''))
            ON CONFLICT(item_id, reviewer_id) DO UPDATE SET rating = excluded.rating, notes =
                excluded.notes;
            RETURN target;
        END IF;
        IF op = 'item.remove' THEN
            UPDATE food_places.visit_items SET archived = TRUE, version = version+1
                WHERE id = target AND visit_id = visit AND version = rev;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
            END IF;
            RETURN target;
        END IF;
        IF target IS NULL THEN
            INSERT INTO food_places.visit_items(visit_id, dish_id, label, quantity, observed_price,
                currency)
            VALUES (visit, dish, btrim(q->>'label'), qty, price, curr)
                RETURNING id INTO target;
        ELSE
            UPDATE food_places.visit_items SET label = btrim(q->>'label'), quantity = qty,
                observed_price = price,
                currency = curr, version = version+1 WHERE id = target
                AND visit_id = visit AND version = rev AND NOT archived;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
            END IF;
        END IF;
        RETURN target;
    END IF;
    RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
END
$$;

CREATE FUNCTION food_places.change_review(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    target UUID := NULLIF(q->>'id', '')::UUID;
    visit UUID := (q->>'visit')::UUID;
    op TEXT := q->>'op';
    rev BIGINT := COALESCE((q->>'version')::BIGINT, 0);
    rating NUMERIC;
    aspects_input JSONB := COALESCE(q->'aspects', '{}');
    item record;
    opt record;
    previous food_places.visit_reviews%ROWTYPE;
    k TEXT;
BEGIN
    IF visit IS NULL OR NOT EXISTS (SELECT FROM food_places.visits
        WHERE id = visit)
        OR NOT app_internal.can_read_resource(h, visit) THEN
        RAISE EXCEPTION 'visit unavailable' USING ERRCODE = '42501';
    END IF;
    IF op IN ('review.grant', 'review.revoke') THEN
        IF q->'confirmed' IS DISTINCT FROM 'true'::JSONB THEN
            RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
        END IF;
        PERFORM food_places.require_access(h, target, 'visit_review',
            CASE WHEN op = 'review.grant' THEN 'owner' ELSE 'revoke' END, rev);
        IF NOT EXISTS (SELECT FROM food_places.visit_reviews
            WHERE id = target AND visit_id = visit AND reviewer_id = actor) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF op = 'review.grant' THEN
            SELECT * INTO opt FROM app_internal.resource_sharing_options(h, target)
            WHERE role = 'viewer' AND space_id = (q->>'space')::UUID
                AND recipient_id = (q->>'recipient')::UUID;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'sharing denied' USING ERRCODE = '42501';
            END IF;
            PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), target,
                opt.space_id, opt.recipient_id, 'viewer', rev, TRUE);
        ELSE
            PERFORM app_internal.revoke_resource_grant(h, gen_random_uuid(), target,
                (q->>'grant')::UUID, rev, TRUE);
        END IF;
        RETURN target;
    END IF;
    IF op <> 'review' OR jsonb_typeof(q->'overall') IS DISTINCT FROM 'number'
        OR jsonb_typeof(aspects_input) IS DISTINCT FROM 'object'
        OR COALESCE(length(q->>'notes'), 0) > 4000
        OR (q ? 'wouldRevisit' AND q->'wouldRevisit' <> 'null'::JSONB
        AND jsonb_typeof(q->'wouldRevisit') <> 'boolean') THEN
        RAISE EXCEPTION 'invalid review' USING ERRCODE = '22023';
    END IF;
    rating := (q->>'overall')::NUMERIC;
    IF rating NOT BETWEEN 1 AND 5 OR mod(rating*2, 1) <> 0 THEN
        RAISE EXCEPTION 'invalid rating' USING ERRCODE = '22023';
    END IF;
    FOR item IN SELECT * FROM jsonb_each(aspects_input) LOOP
        k := item.key;
        IF k NOT IN ('food', 'service', 'atmosphere', 'value', 'experience')
            OR jsonb_typeof(item.value) <> 'number'
            OR (item.value::TEXT)::NUMERIC NOT BETWEEN 1 AND 5
            OR mod((item.value::TEXT)::NUMERIC*2, 1) <> 0 THEN
            RAISE EXCEPTION 'invalid aspect' USING ERRCODE = '22023';
        END IF;
    END LOOP;
    PERFORM pg_advisory_xact_lock(hashtextextended('review:' || visit::TEXT || actor::TEXT, 0));
    SELECT * INTO previous FROM food_places.visit_reviews
    WHERE visit_id = visit AND reviewer_id = actor FOR UPDATE;
    IF FOUND THEN
        IF target IS DISTINCT FROM previous.id THEN
            RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
        END IF;
        PERFORM food_places.require_access(h, target, 'visit_review', 'owner', rev);
        INSERT INTO food_places.visit_review_revisions(review_id, version, snapshot)
        VALUES (target, rev, to_jsonb(previous));
        UPDATE food_places.visit_reviews SET overall = rating, aspects = aspects_input,
            notes = COALESCE(q->>'notes', ''), would_revisit = (q->>'wouldRevisit')::BOOLEAN,
            updated_at = clock_timestamp() WHERE id = target;
        UPDATE account_platform.resources SET version = version+1 WHERE id = target;
    ELSE
        IF target IS NOT NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        target := gen_random_uuid();
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
        VALUES (target, 'M03', 'visit_review', actor);
        INSERT INTO food_places.visit_reviews(id, visit_id, reviewer_id, overall, aspects, notes,
            would_revisit)
        VALUES (target, visit, actor, rating, aspects_input, COALESCE(q->>'notes', ''), (q->>
            'wouldRevisit')::BOOLEAN);
    END IF;
    RETURN target;
END
$$;

CREATE FUNCTION food_places.read_menu(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    place UUID := (q->>'place')::UUID;
    visit UUID := (q->>'visit')::UUID;
    result JSONB;
BEGIN
    IF actor IS NULL OR place IS NULL OR NOT app_internal.can_read_resource(h, place)
        OR (visit IS NOT NULL AND NOT EXISTS (SELECT FROM food_places.visits v
        WHERE v.id = visit AND v.place_id = place AND app_internal.can_read_resource(h, v.id))) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    SELECT jsonb_build_object('dishes', COALESCE((
        SELECT jsonb_agg(to_jsonb(d) || jsonb_build_object('want', COALESCE(p.want_to_try, FALSE),
        'favorite', COALESCE(p.favorite, FALSE)) ORDER BY d.name, d.id)
        FROM food_places.dishes d LEFT JOIN food_places.dish_preferences p
        ON p.dish_id = d.id AND p.account_id = actor
        WHERE d.place_id = place AND NOT d.archived), '[]'),
        'items', COALESCE((SELECT jsonb_agg(to_jsonb(i) || jsonb_build_object('myReview',
        (SELECT to_jsonb(r) FROM food_places.dish_reviews r WHERE r.item_id = i.id
        AND r.reviewer_id = actor))
        ORDER BY i.id) FROM food_places.visit_items i WHERE i.visit_id = visit
        AND NOT i.archived), '[]'),
        'preferences', COALESCE((SELECT jsonb_agg(food_places.access_info(h, p.id) ||
        jsonb_build_object('favorite', p.favorite, 'revisit', p.revisit, 'note', p.note, 'mine', p.account_id
        = actor))
        FROM food_places.place_preferences p WHERE p.place_id = place
        AND app_internal.can_read_resource(h, p.id)), '[]')) INTO result;
    RETURN result;
END
$$;

CREATE FUNCTION food_places.read_reviews(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    visit UUID := (q->>'visit')::UUID;
    place UUID := (q->>'place')::UUID;
    result JSONB;
BEGIN
    IF actor IS NULL OR (visit IS NULL AND place IS NULL) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF (visit IS NOT NULL AND NOT app_internal.can_read_resource(h, visit))
        OR (place IS NOT NULL AND NOT app_internal.can_read_resource(h, place)) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    WITH visible AS (
        SELECT r.*, COALESCE(p.display_name, 'Người dùng') AS reviewer_name
        FROM food_places.visit_reviews r JOIN food_places.visits v ON v.id = r.visit_id
        LEFT JOIN account_platform.profiles p ON p.user_id = r.reviewer_id
        WHERE (visit IS NULL OR r.visit_id = visit) AND (place IS NULL
        OR v.place_id = place)
        AND app_internal.can_read_resource(h, v.id) AND app_internal.can_read_resource(h, r.id)
    )
    SELECT jsonb_build_object('count', count(*), 'visitCount', count(DISTINCT visit_id),
        'average', avg(overall), 'reviews', COALESCE(jsonb_agg(
        food_places.access_info(h, id) || jsonb_build_object('visit', visit_id,
        'reviewer', reviewer_id, 'reviewerName', reviewer_name, 'mine', reviewer_id = actor,
        'overall', overall, 'aspects', aspects, 'notes', notes, 'wouldRevisit', would_revisit,
        'updated', updated_at, 'history', CASE WHEN reviewer_id = actor THEN COALESCE((
        SELECT jsonb_agg(jsonb_build_object('version', rv.version, 'overall', rv.snapshot->'overall',
        'notes', rv.snapshot->>'notes', 'recorded', rv.recorded_at)
        ORDER BY rv.version DESC)
        FROM food_places.visit_review_revisions rv WHERE rv.review_id = visible.id), '[]')
        ELSE '[]'::JSONB END) ORDER BY updated_at DESC, id), '[]'))
    INTO result FROM visible;
    RETURN result;
END
$$;
