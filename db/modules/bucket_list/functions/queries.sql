-- Bucket List / Queries

CREATE FUNCTION app_internal.read_bucket_list(h TEXT, q JSONB)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE
    WHEN q ->> 'view' = 'search' THEN bucket_list.search_items(h, q)
    WHEN q ->> 'view' = 'insights' THEN bucket_list.insights(h, q)
    WHEN q ->> 'view' = 'export_read' THEN bucket_list.export_payload(h, (q ->> 'job')::UUID)
    WHEN q ->> 'view' = 'export_direct' THEN bucket_list.export_direct(h, (q ->> 'id')::UUID)
    WHEN q ->> 'view' = 'export_jobs' THEN bucket_list.list_export_jobs(h)
    WHEN q ->> 'view' = 'boardSources' THEN bucket_list.board_options(h, q ->> 'kind')
    WHEN q ->> 'view' = 'boardMedia' THEN COALESCE((
        SELECT to_jsonb(p.source_id) FROM bucket_list.pins p
        WHERE p.id = (q ->> 'pin')::UUID AND p.item_id = (q ->> 'id')::UUID
        AND p.kind = 'media'
        AND (bucket_list.board_pin(h, p) ->> 'source')::UUID = p.source_id), 'null'::JSONB)
    WHEN q ->> 'view' = 'sources' THEN (
        SELECT COALESCE(jsonb_agg(jsonb_build_object('id', id, 'name', title)
        ORDER BY title, id), '[]')
        FROM (
        SELECT p.id, p.name AS title FROM food_places.places p
        WHERE q ->> 'kind' = 'place' AND app_internal.can_read_resource(h, p.id)
        UNION ALL
        SELECT t.id, t.title FROM travel_planner.trips t
        WHERE q ->> 'kind' = 'trip' AND app_internal.can_read_resource(h, t.id)
    ) visible
    )
    ELSE (
        SELECT COALESCE(jsonb_agg(bucket_list.project_item(h, entry)
        ORDER BY n), '[]')
        FROM jsonb_array_elements(bucket_list.read_items(h, COALESCE(q, '{}'))) WITH ORDINALITY t(
        entry, n)
    )
    END
$$;
