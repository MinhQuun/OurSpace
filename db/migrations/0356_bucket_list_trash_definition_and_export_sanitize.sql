-- M06 09.07 review fixes (REV-0075 / H1 and REV-0076 / M1).
-- 1. Advance goals.definition on Trash when an unfinished Goal has active confirmations,
--    matching 0351 so pre-trash signatures cannot complete the Goal after Restore.
-- 2. Route direct JSON export through sanitize_export_item, exclude deleted items,
--    and mark cross-module links as referenceOnly with the standard notice.

CREATE OR REPLACE FUNCTION bucket_list.trash_item(h text, actor uuid, target uuid, rev bigint)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  r account_platform.resources%ROWTYPE;
  item_key uuid := target;
  item_title text;
  trash_id uuid;
  refs jsonb;
BEGIN
  r := bucket_list.require_item_access(h, item_key, 'owner', rev);
  SELECT title INTO item_title FROM bucket_list.items WHERE id = item_key;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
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
  INSERT INTO account_platform.trashed_items(owner_id, source_module, source_type, source_id, title_key)
    VALUES (actor, 'M06', r.kind, item_key, left(btrim(item_title), 200))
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
END $$;

CREATE FUNCTION bucket_list.export_direct(h text, item_key uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  rows_json jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF item_key IS NOT NULL THEN
    IF NOT app_internal.can_read_resource(h, item_key) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    rows_json := jsonb_build_array(
      bucket_list.sanitize_export_item(
        bucket_list.project_item(h, bucket_list.read_items(h, jsonb_build_object('id', item_key)) -> 0)
      )
    );
  ELSE
    SELECT coalesce(
      jsonb_agg(bucket_list.sanitize_export_item(bucket_list.project_item(h, entry)) ORDER BY pos),
      '[]'::jsonb
    )
    INTO rows_json
    FROM jsonb_array_elements(bucket_list.read_items(h, '{}'::jsonb)) WITH ORDINALITY t(entry, pos)
    WHERE NOT (entry ? 'deleted');
  END IF;
  RETURN jsonb_build_object(
    'schema', 'ourspace.m06.v1',
    'scope', CASE WHEN item_key IS NOT NULL THEN 'item' ELSE 'all' END,
    'exportedAt', statement_timestamp(),
    'notice', 'Chỉ gồm dữ liệu và tham chiếu bạn hiện có quyền xem. Không bao gồm tệp gốc M02 hoặc số liệu riêng M07.',
    'items', rows_json
  );
END $$;

CREATE OR REPLACE FUNCTION app_internal.read_bucket_list(h text, q jsonb)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT CASE
    WHEN q ->> 'view' = 'search' THEN bucket_list.search_items(h, q)
    WHEN q ->> 'view' = 'insights' THEN bucket_list.insights(h, q)
    WHEN q ->> 'view' = 'export_read' THEN bucket_list.export_payload(h, (q ->> 'job')::uuid)
    WHEN q ->> 'view' = 'export_direct' THEN bucket_list.export_direct(h, (q ->> 'id')::uuid)
    WHEN q ->> 'view' = 'export_jobs' THEN bucket_list.list_export_jobs(h)
    WHEN q ->> 'view' = 'boardSources' THEN bucket_list.board_options(h, q ->> 'kind')
    WHEN q ->> 'view' = 'boardMedia' THEN coalesce((
      SELECT to_jsonb(p.source_id) FROM bucket_list.pins p
        WHERE p.id = (q ->> 'pin')::uuid AND p.item_id = (q ->> 'id')::uuid AND p.kind = 'media'
          AND (bucket_list.board_pin(h, p) ->> 'source')::uuid = p.source_id), 'null'::jsonb)
    WHEN q ->> 'view' = 'sources' THEN (
      SELECT coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', title) ORDER BY title, id), '[]')
      FROM (
        SELECT p.id, p.name AS title FROM food_places.places p
          WHERE q ->> 'kind' = 'place' AND app_internal.can_read_resource(h, p.id)
        UNION ALL
        SELECT t.id, t.title FROM travel_planner.trips t
          WHERE q ->> 'kind' = 'trip' AND app_internal.can_read_resource(h, t.id)
      ) visible
    )
    ELSE (
      SELECT coalesce(jsonb_agg(bucket_list.project_item(h, entry) ORDER BY n), '[]')
      FROM jsonb_array_elements(bucket_list.read_items(h, coalesce(q, '{}'))) WITH ORDINALITY t(entry, n)
    )
  END
$$;

REVOKE ALL ON FUNCTION
  bucket_list.trash_item(text, uuid, uuid, bigint),
  bucket_list.export_direct(text, uuid),
  app_internal.read_bucket_list(text, jsonb)
FROM PUBLIC;

DO $runtime$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.read_bucket_list(text, jsonb) TO ourspace_runtime;
  END IF;
END $runtime$;
