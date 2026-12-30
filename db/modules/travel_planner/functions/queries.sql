-- Travel Planner / Queries

CREATE FUNCTION app_internal.read_travel_planner(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF q->>'view' = 'library' THEN
        RETURN travel_planner.trip_library(h, q);
    END IF;
    IF q->>'view' = 'export_read' THEN
        RETURN travel_planner.export_trip(h, (q->>'job')::UUID);
    END IF;
    IF q->>'view' = 'detail' THEN
        RETURN app_internal.read_travel_planner_0346(h, q) || jsonb_build_object(
            'missingAfterRestore', EXISTS (
            SELECT FROM account_platform.trashed_items i JOIN travel_planner.trash_contents c ON c.item_id
            = i.id
            WHERE i.source_id = (q->>'id')::UUID AND i.owner_id = app_internal.session_actor(h)
            AND i.state = 'restored' AND NOT c.visible_refs <@ travel_planner.trip_refs(h, i.source_id)
        ));
    END IF;
    RETURN app_internal.read_travel_planner_0346(h, q);
END
$$;

CREATE FUNCTION app_internal.read_travel_planner_0341(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    RETURN travel_planner.read_trips(h, COALESCE(q, '{}'::JSONB));
END
$$;

CREATE FUNCTION app_internal.read_travel_planner_0342(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF q->>'view' = 'itinerary' THEN
        RETURN travel_planner.read_itinerary(h, NULLIF(q->>'id', '')::UUID);
    END IF;
    IF q->>'view' = 'place_options' THEN
        RETURN travel_planner.read_place_options(h, COALESCE(q, '{}'::JSONB));
    END IF;
    RETURN app_internal.read_travel_planner_0341(h, q);
END
$$;

CREATE FUNCTION app_internal.read_travel_planner_0343(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF q->>'view' = 'logistics' THEN
        RETURN travel_planner.read_services(h, (q->>'id')::UUID);
    END IF;
    RETURN app_internal.read_travel_planner_0342(h, q);
END
$$;

CREATE FUNCTION app_internal.read_travel_planner_0344(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF q->>'view' = 'preparation' THEN
        RETURN travel_planner.read_preparation(h, (q->>'id')::UUID);
    END IF;
    RETURN app_internal.read_travel_planner_0343(h, q);
END
$$;

CREATE FUNCTION app_internal.read_travel_planner_0345(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    data JSONB;
    trip UUID := (q->>'id')::UUID;
BEGIN
    IF q->>'view' = 'sourceOptions' THEN
        RETURN travel_planner.link_options(h, (q->>'id')::UUID);
    END IF;
    data := app_internal.read_travel_planner_0344(h, q);
    IF data ? 'history' THEN
        -- Event counts, private booking state and proposed dates are snapshots.
        -- Keep the change summary, never replay historical ACL decisions.
        RETURN data || jsonb_build_object('history', COALESCE((
            SELECT jsonb_agg(CASE WHEN x->>'action' = 'trip.reschedule'
            THEN x || jsonb_build_object('details', (x->'details')-'calendarLinksCount'-
            'confirmedBookings')
            ELSE x END ORDER BY pos) FROM jsonb_array_elements(data->'history') WITH ORDINALITY
            hitem(x, pos)
        ), '[]'));
    ELSIF q->>'view' = 'preparation' THEN
        RETURN data || jsonb_build_object('targets', COALESCE((
            SELECT jsonb_agg(CASE WHEN v.visit_id IS NULL THEN t
            ELSE t || jsonb_build_object('title', 'Lượt ghé · ' || v.visited_on::TEXT, 'visit', TRUE)
            END)
            FROM jsonb_array_elements(data->'targets') t
            LEFT JOIN (SELECT DISTINCT visit_id, visited_on FROM travel_planner.visible_visits(h,
            trip)) v ON v.visit_id = (t->>'id')::UUID
        ), '[]'));
    END IF;
    RETURN data;
END
$$;

CREATE FUNCTION app_internal.read_travel_planner_0346(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF q->>'view' = 'recap' THEN
        RETURN travel_planner.recap(h, (q->>'id')::UUID);
    END IF;
    RETURN app_internal.read_travel_planner_0345(h, q);
END
$$;
