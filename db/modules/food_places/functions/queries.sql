-- Food Places / Queries

CREATE FUNCTION app_internal.read_food_places(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF q->>'view' = 'overview' THEN
        RETURN food_places.overview(h);
    END IF;
    IF q->>'view' = 'export' THEN
        RETURN food_places.read_export(h, (q->>'job')::UUID);
    END IF;
    IF q->>'view' = 'portability' THEN
        RETURN jsonb_build_object('jobs', food_places.portability_jobs(h));
    END IF;
    IF q->>'view' = 'trash_impact' THEN
        RETURN food_places.trash_impact(h, (q->>'target')::UUID, q->>'kind');
    END IF;
    IF q->>'view' IN ('trip_options', 'expenses', 'expense_options') THEN
        RETURN food_places.read_integrations(h, q);
    END IF;
    IF q->>'view' = 'references' THEN
        RETURN food_places.read_references(h, q);
    END IF;
    IF q->>'view' = 'discover' THEN
        RETURN food_places.discover(h, q);
    END IF;
    IF q->>'view' = 'menu' THEN
        RETURN food_places.read_menu(h, q);
    END IF;
    RETURN app_internal.read_food_places_reviews(h, q);
END
$$;

CREATE FUNCTION app_internal.read_food_places_base(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    actor UUID := app_internal.session_actor(h);
    page_size INT := 24;
    wanted UUID := (q->>'id')::UUID;
    result JSONB;
BEGIN
    IF actor IS NULL THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF q->>'view' = 'collections' THEN
        RETURN food_places.read_collections(h, q);
    END IF;
    IF q->>'view' = 'plans' THEN
        RETURN food_places.read_plans(h, q);
    END IF;
    IF q->>'view' = 'visits' THEN
        RETURN food_places.read_visits(h, q);
    END IF;
    IF wanted IS NOT NULL THEN
        SELECT food_places.place_card(h, p) INTO result FROM food_places.places p
        WHERE p.id = wanted AND app_internal.can_read_resource(h, p.id);
        IF result IS NULL THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        RETURN result;
    END IF;
    WITH visible AS MATERIALIZED (
        SELECT p.*, r.owner_id, r.created_at FROM food_places.places p
        JOIN account_platform.resources r ON r.id = p.id
        WHERE app_internal.can_read_resource(h, p.id)
    ), matches AS MATERIALIZED (
        SELECT v.id, row_number() OVER (ORDER BY
        CASE WHEN q->>'sort' = 'name' THEN lower(v.name) END,
        CASE WHEN q->>'sort' = 'created' THEN v.created_at END DESC,
        v.updated_at DESC, v.id) AS pos
        FROM visible v WHERE
        (NULLIF(q->>'list', '') IS NULL OR EXISTS (
        SELECT FROM food_places.collection_entries e
        WHERE e.place_id = v.id AND e.collection_id = (q->>'list')::UUID
        AND app_internal.can_read_resource(h, e.collection_id)))
        AND v.is_archived = COALESCE((q->>'archived')::BOOLEAN, FALSE)
        AND strpos(lower(concat_ws(' ', v.name, v.details->>'branch', v.details->>'brand',
        v.details->>'note', array_to_string(v.tags, ' '))), lower(COALESCE(q->>'text', ''))) > 0
        AND strpos(lower(concat_ws(' ', v.details->>'area', v.details->>'address')), lower(COALESCE(
        q->>'area', ''))) > 0
        AND (COALESCE(q->>'category', '') = '' OR q->>'category' = ANY(v.categories))
        AND (COALESCE(q->>'by', '') = '' OR (q->>'by' = 'me') = (actor = v.owner_id))
        AND (COALESCE(q->>'tag', '') = '' OR lower(q->>'tag') IN (SELECT lower(t)
        FROM unnest(v.tags) t))
        AND (COALESCE(q->>'price', '') = '' OR q->>'price' = v.details->>'price')
    ), page AS (SELECT * FROM matches ORDER BY pos LIMIT page_size OFFSET GREATEST(0, (q->>'offset')::INT))
    SELECT jsonb_build_object('count', (SELECT count(*) FROM matches), 'size', page_size,
        'places', COALESCE(jsonb_agg(food_places.place_card(h, p) ORDER BY page.pos), '[]'))
    INTO result FROM page JOIN food_places.places p USING(id);
    RETURN result;
EXCEPTION
    WHEN data_exception THEN
        RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
    END
$$;

CREATE FUNCTION app_internal.read_food_places_reviews(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF q->>'view' = 'reviews' THEN
        RETURN food_places.read_reviews(h, q);
    END IF;
    RETURN app_internal.read_food_places_base(h, q);
END
$$;
