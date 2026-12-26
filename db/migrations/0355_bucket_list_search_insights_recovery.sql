-- M06 D20, D22, D24. ACL-first search, neutral insights, export jobs and
-- 30-day Trash/Restore/Purge integrated with account_platform.trashed_items.
-- No SECURITY DEFINER functions inside bucket_list; no cross-module cascade.

CREATE TABLE bucket_list.export_requests (
  job_id uuid PRIMARY KEY REFERENCES account_platform.export_jobs(id),
  item_id uuid REFERENCES bucket_list.items(id) ON DELETE CASCADE,
  scope text NOT NULL CHECK (scope IN ('all','personal','shared','item'))
);
CREATE INDEX export_requests_item ON bucket_list.export_requests(item_id);

CREATE TABLE bucket_list.trash_contents (
  item_id uuid PRIMARY KEY REFERENCES account_platform.trashed_items(id),
  visible_refs jsonb NOT NULL
);

DO $rls$ DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['export_requests','trash_contents'] LOOP
    EXECUTE format('ALTER TABLE bucket_list.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE bucket_list.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON bucket_list.%I FROM PUBLIC', t);
  END LOOP;
END $rls$;

CREATE FUNCTION bucket_list.visible_refs(h text, item_key uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT jsonb_build_object(
    'wishes', coalesce((
      SELECT jsonb_agg(gw.wish_id::text ORDER BY gw.wish_id)
      FROM bucket_list.goal_wishes gw
      WHERE gw.goal_id = item_key AND app_internal.can_read_resource(h, gw.wish_id)
    ), '[]'::jsonb),
    'linked', coalesce((
      SELECT jsonb_agg(gs.source_id::text ORDER BY gs.source_id)
      FROM bucket_list.goal_sources gs
      WHERE gs.goal_id = item_key AND app_internal.can_read_resource(h, gs.source_id)
    ), '[]'::jsonb),
    'pins', coalesce((
      SELECT jsonb_agg(p.source_id::text ORDER BY p.source_id)
      FROM bucket_list.pins p
      WHERE p.item_id = item_key AND p.source_id IS NOT NULL
        AND (bucket_list.board_pin(h, p) ->> 'source') IS NOT NULL
    ), '[]'::jsonb),
    'calendar', coalesce((
      SELECT jsonb_agg(c.event_id::text ORDER BY c.event_id)
      FROM bucket_list.calendar_links c
      WHERE c.goal_id = item_key AND app_internal.can_read_resource(h, c.event_id)
    ), '[]'::jsonb)
  )
$$;

CREATE FUNCTION bucket_list.has_missing_after_restore(h text, target uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  saved jsonb;
  current_refs jsonb;
  k text;
  ref text;
BEGIN
  IF actor IS NULL THEN RETURN false; END IF;
  SELECT tc.visible_refs INTO saved
  FROM account_platform.trashed_items ti
  JOIN bucket_list.trash_contents tc ON tc.item_id = ti.id
  WHERE ti.source_id = target AND ti.source_module = 'M06'
    AND ti.owner_id = actor AND ti.state = 'restored'
  ORDER BY ti.trashed_at DESC
  LIMIT 1;
  IF saved IS NULL THEN RETURN false; END IF;
  current_refs := bucket_list.visible_refs(h, target);
  FOREACH k IN ARRAY ARRAY['wishes','linked','pins','calendar'] LOOP
    FOR ref IN SELECT value FROM jsonb_array_elements_text(coalesce(saved -> k, '[]'::jsonb)) LOOP
      IF NOT (coalesce(current_refs -> k, '[]'::jsonb) ? ref) THEN
        RETURN true;
      END IF;
    END LOOP;
  END LOOP;
  RETURN false;
END $$;

CREATE FUNCTION bucket_list.item_is_shared(target uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT EXISTS (
    SELECT 1 FROM account_platform.resource_grants g
    JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state = 'active'
    WHERE g.resource_id = target AND g.revoked_at IS NULL
  )
$$;

CREATE FUNCTION bucket_list.has_linked_module(h text, item_key uuid, mod text)
RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT CASE mod
    WHEN 'M01' THEN EXISTS (
      SELECT 1 FROM bucket_list.pins p
      WHERE p.item_id = item_key AND p.kind IN ('diary','book')
        AND (bucket_list.board_pin(h, p) ->> 'source') IS NOT NULL
    )
    WHEN 'M02' THEN EXISTS (
      SELECT 1 FROM bucket_list.pins p
      WHERE p.item_id = item_key AND p.kind = 'media'
        AND (bucket_list.board_pin(h, p) ->> 'source') IS NOT NULL
    )
    WHEN 'M03' THEN EXISTS (
      SELECT 1 FROM bucket_list.pins p
      WHERE p.item_id = item_key AND p.kind IN ('place','visit')
        AND (bucket_list.board_pin(h, p) ->> 'source') IS NOT NULL
    ) OR EXISTS (
      SELECT 1 FROM bucket_list.goals g
      JOIN bucket_list.goal_sources gs ON gs.goal_id = g.id
      WHERE g.id = item_key AND g.method = 'linked' AND g.metric IN ('places','visits')
        AND app_internal.can_read_resource(h, gs.source_id)
    )
    WHEN 'M04' THEN EXISTS (
      SELECT 1 FROM bucket_list.pins p
      WHERE p.item_id = item_key AND p.kind = 'trip'
        AND (bucket_list.board_pin(h, p) ->> 'source') IS NOT NULL
    ) OR EXISTS (
      SELECT 1 FROM bucket_list.goals g
      JOIN bucket_list.goal_sources gs ON gs.goal_id = g.id
      WHERE g.id = item_key AND g.method = 'linked' AND g.metric = 'trip'
        AND app_internal.can_read_resource(h, gs.source_id)
    )
    WHEN 'M05' THEN EXISTS (
      SELECT 1 FROM bucket_list.calendar_links c
      WHERE c.goal_id = item_key AND app_internal.can_read_resource(h, c.event_id)
    )
    WHEN 'M08' THEN EXISTS (
      SELECT 1 FROM bucket_list.pins p
      WHERE p.item_id = item_key AND p.kind IN ('surprise','capsule')
        AND (bucket_list.board_pin(h, p) ->> 'source') IS NOT NULL
    )
    ELSE false
  END
$$;

CREATE FUNCTION bucket_list.trash_item(h text, actor uuid, target uuid, rev bigint)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  r account_platform.resources%ROWTYPE;
  item_title text;
  trash_id uuid;
  refs jsonb;
BEGIN
  r := bucket_list.require_item_access(h, target, 'owner', rev);
  SELECT title INTO item_title FROM bucket_list.items WHERE id = target;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  refs := bucket_list.visible_refs(h, target);
  DELETE FROM bucket_list.trash_contents WHERE item_id IN (
    SELECT id FROM account_platform.trashed_items
    WHERE source_id = target AND source_module = 'M06' AND state = 'restored'
  );
  INSERT INTO account_platform.trashed_items(owner_id, source_module, source_type, source_id, title_key)
    VALUES (actor, 'M06', r.kind, target, left(btrim(item_title), 200))
    RETURNING id INTO trash_id;
  INSERT INTO bucket_list.trash_contents(item_id, visible_refs) VALUES (trash_id, refs);
  UPDATE account_platform.resource_grants SET revoked_at = clock_timestamp()
    WHERE resource_id = target AND revoked_at IS NULL;
  UPDATE account_platform.resources SET deleted_at = clock_timestamp(), version = version + 1
    WHERE id = target;
  UPDATE bucket_list.items SET updated_at = clock_timestamp() WHERE id = target;
  INSERT INTO bucket_list.history(item_id, actor_id, action, details)
    VALUES (target, actor, 'trash', jsonb_build_object('trashId', trash_id));
  RETURN target;
END $$;

-- Purges only M06-owned rows. Never deletes linked M01/M02/M03/M04/M05/M08
-- resources or other Wishes/Goals. Tombstone in account_platform.resources stays.
CREATE FUNCTION bucket_list.purge_item(item_key uuid, actor uuid)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  UPDATE media_library.media_usage_links
    SET revoked_at = clock_timestamp(), revoked_by = actor
    WHERE consumer_module = 'M06' AND consumer_resource_id = item_key AND revoked_at IS NULL;
  DELETE FROM bucket_list.pins WHERE item_id = item_key;
  DELETE FROM bucket_list.achievements WHERE goal_id = item_key OR wish_id = item_key;
  DELETE FROM bucket_list.calendar_links WHERE goal_id = item_key;
  DELETE FROM bucket_list.goal_confirmations WHERE goal_id = item_key;
  DELETE FROM bucket_list.task_assignees
    WHERE task_id IN (SELECT id FROM bucket_list.tasks WHERE goal_id = item_key);
  DELETE FROM bucket_list.tasks WHERE goal_id = item_key;
  DELETE FROM bucket_list.milestones WHERE goal_id = item_key;
  DELETE FROM bucket_list.contributor_scopes
    WHERE grant_id IN (SELECT id FROM account_platform.resource_grants WHERE resource_id = item_key);
  DELETE FROM bucket_list.goal_sources WHERE goal_id = item_key;
  DELETE FROM bucket_list.goal_wishes WHERE goal_id = item_key OR wish_id = item_key;
  DELETE FROM bucket_list.goals WHERE id = item_key;
  DELETE FROM bucket_list.memberships WHERE collection_id = item_key OR wish_id = item_key;
  DELETE FROM bucket_list.history WHERE item_id = item_key;
  DELETE FROM bucket_list.export_requests WHERE item_id = item_key;
  DELETE FROM bucket_list.items WHERE id = item_key;
  UPDATE account_platform.trashed_items SET title_key = 'Đã xóa'
    WHERE source_id = item_key AND source_module = 'M06';
END $$;

CREATE FUNCTION app_internal.apply_bucket_trash_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  command uuid := gen_random_uuid();
BEGIN
  IF OLD.state = NEW.state THEN RETURN NEW; END IF;
  PERFORM 1 FROM account_platform.resources
    WHERE id = OLD.source_id AND module = 'M06'
      AND owner_id = OLD.owner_id AND deleted_at IS NOT NULL
    FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'bucket recovery unavailable' USING ERRCODE = '23505';
  END IF;
  IF NEW.state = 'restored' THEN
    IF OLD.state <> 'trashed' OR OLD.expires_at <= clock_timestamp() THEN
      RAISE EXCEPTION 'restore expired' USING ERRCODE = '23505';
    END IF;
    -- Restore always comes back Private; previously revoked grants stay revoked.
    UPDATE account_platform.resources SET deleted_at = NULL, version = version + 1
      WHERE id = OLD.source_id AND module = 'M06' AND deleted_at IS NOT NULL;
    UPDATE bucket_list.items SET updated_at = clock_timestamp() WHERE id = OLD.source_id;
    INSERT INTO bucket_list.history(item_id, actor_id, action, details)
      VALUES (OLD.source_id, OLD.owner_id, 'restore',
        jsonb_build_object('note', 'Khôi phục riêng tư; kiểm tra các liên kết hiện có.'));
  ELSIF NEW.state = 'purged' THEN
    IF OLD.state NOT IN ('trashed','restored') THEN
      RAISE EXCEPTION 'invalid trash transition' USING ERRCODE = '23505';
    END IF;
    PERFORM bucket_list.purge_item(OLD.source_id, OLD.owner_id);
    DELETE FROM bucket_list.trash_contents WHERE item_id = OLD.id;
  ELSE
    RAISE EXCEPTION 'invalid trash transition' USING ERRCODE = '23505';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES (OLD.owner_id, command, 'M06', 'trash.' || NEW.state,
      encode(sha256(convert_to(jsonb_build_array(OLD.id, NEW.state)::text, 'UTF8')), 'hex'),
      OLD.source_id);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), OLD.owner_id, command, 'M06', 'trash.' || NEW.state, OLD.source_id);
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION app_internal.apply_bucket_trash_transition() FROM PUBLIC;
DO $rev$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.apply_bucket_trash_transition() FROM ourspace_runtime;
  END IF;
END $rev$;

CREATE TRIGGER trashed_items_apply_bucket_transition
  AFTER UPDATE OF state ON account_platform.trashed_items
  FOR EACH ROW WHEN (OLD.source_module = 'M06')
  EXECUTE FUNCTION app_internal.apply_bucket_trash_transition();

CREATE FUNCTION bucket_list.item_matches_search(
  h text,
  actor uuid,
  i bucket_list.items,
  r account_platform.resources,
  q jsonb
)
RETURNS boolean LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  section_filter text := coalesce(nullif(q ->> 'section', ''), 'active');
  query_text text := lower(btrim(coalesce(q ->> 'query', '')));
  kind_filter text := nullif(q ->> 'kind', '');
  scope_filter text := nullif(q ->> 'scope', '');
  state_filter text := nullif(q ->> 'state', '');
  owner_filter text := nullif(q ->> 'owner', '');
  category_filter text := lower(btrim(coalesce(q ->> 'category', '')));
  year_filter integer := nullif(q ->> 'year', '')::integer;
  module_filter text := nullif(q ->> 'linkedModule', '');
  progress_filter text := nullif(q ->> 'progress', '');
  today_date date := coalesce(nullif(q ->> 'today', '')::date, current_date);
  g bucket_list.goals;
  has_goal boolean := false;
  shared boolean := false;
  haystack text;
  word text;
  chk jsonb;
  lnk jsonb;
  eligible integer;
  done_count integer;
  ready boolean;
BEGIN
  IF section_filter = 'trash' THEN
    IF r.deleted_at IS NULL OR r.owner_id <> actor THEN RETURN false; END IF;
  ELSIF section_filter = 'archive' THEN
    IF r.deleted_at IS NOT NULL OR NOT i.is_archived OR NOT app_internal.can_read_resource(h, i.id) THEN
      RETURN false;
    END IF;
  ELSE
    IF r.deleted_at IS NOT NULL OR i.is_archived OR NOT app_internal.can_read_resource(h, i.id) THEN
      RETURN false;
    END IF;
  END IF;

  IF kind_filter IS NOT NULL AND r.kind <> kind_filter THEN RETURN false; END IF;
  IF owner_filter = 'me' AND r.owner_id <> actor THEN RETURN false; END IF;
  IF owner_filter = 'other' AND r.owner_id = actor THEN RETURN false; END IF;
  IF r.deleted_at IS NULL THEN shared := bucket_list.item_is_shared(i.id); END IF;
  IF scope_filter = 'shared' AND NOT shared THEN RETURN false; END IF;
  IF scope_filter = 'private' AND shared THEN RETURN false; END IF;
  IF category_filter <> '' AND lower(btrim(i.category)) <> category_filter THEN RETURN false; END IF;

  IF r.kind = 'goal' THEN
    SELECT * INTO g FROM bucket_list.goals WHERE id = i.id;
    has_goal := FOUND;
  END IF;

  IF state_filter IS NOT NULL THEN
    IF state_filter = 'overdue' THEN
      IF NOT has_goal OR g.state <> 'active' OR g.deadline_date IS NULL OR g.deadline_date >= today_date THEN
        RETURN false;
      END IF;
    ELSIF coalesce(CASE WHEN has_goal THEN g.state ELSE i.status END, '') <> state_filter THEN
      RETURN false;
    END IF;
  END IF;

  IF year_filter IS NOT NULL THEN
    IF NOT (
      (has_goal AND g.deadline_date IS NOT NULL AND extract(year FROM g.deadline_date)::int = year_filter)
      OR (i.fulfilled_date IS NOT NULL AND extract(year FROM i.fulfilled_date)::int = year_filter)
      OR EXISTS (
        SELECT 1 FROM bucket_list.achievements a
        WHERE (a.goal_id = i.id OR a.wish_id = i.id)
          AND extract(year FROM a.achieved_on)::int = year_filter
      )
      OR (
        (NOT has_goal OR g.deadline_date IS NULL)
        AND i.fulfilled_date IS NULL
        AND extract(year FROM i.updated_at)::int = year_filter
      )
    ) THEN
      RETURN false;
    END IF;
  END IF;

  IF module_filter IS NOT NULL THEN
    IF r.deleted_at IS NOT NULL OR NOT bucket_list.has_linked_module(h, i.id, module_filter) THEN
      RETURN false;
    END IF;
  END IF;

  IF progress_filter IS NOT NULL THEN
    IF NOT has_goal THEN RETURN false; END IF;
    IF progress_filter = 'completed' THEN
      IF g.state <> 'completed' THEN RETURN false; END IF;
    ELSIF progress_filter = 'ready' THEN
      IF g.state <> 'active' OR NOT bucket_list.goal_ready(h, g) THEN RETURN false; END IF;
    ELSIF progress_filter = 'not_started' THEN
      IF g.state = 'completed' THEN RETURN false; END IF;
      IF g.method = 'numeric' THEN
        IF g.current_value IS NOT NULL AND g.current_value > 0 THEN RETURN false; END IF;
      ELSIF g.method = 'checklist' THEN
        chk := bucket_list.goal_checklist(g);
        done_count := coalesce((chk ->> 'done')::int, 0);
        IF done_count > 0 THEN RETURN false; END IF;
      ELSIF g.method = 'outcome' THEN
        IF g.outcome_met THEN RETURN false; END IF;
      ELSIF g.method = 'linked' THEN
        lnk := bucket_list.linked_progress(h, g);
        IF lnk IS NULL OR (lnk ? 'unavailable') OR coalesce((lnk ->> 'value')::numeric, 0) > 0 THEN
          RETURN false;
        END IF;
      END IF;
    ELSIF progress_filter = 'in_progress' THEN
      IF g.state = 'completed' THEN RETURN false; END IF;
      ready := bucket_list.goal_ready(h, g);
      IF ready THEN RETURN false; END IF;
      IF g.method = 'numeric' THEN
        IF g.current_value IS NULL OR g.current_value <= 0 THEN RETURN false; END IF;
      ELSIF g.method = 'checklist' THEN
        chk := bucket_list.goal_checklist(g);
        eligible := coalesce((chk ->> 'eligible')::int, 0);
        done_count := coalesce((chk ->> 'done')::int, 0);
        IF eligible = 0 OR done_count <= 0 THEN RETURN false; END IF;
      ELSIF g.method = 'outcome' THEN
        IF g.outcome_met THEN RETURN false; END IF;
        IF NOT EXISTS (
          SELECT 1 FROM bucket_list.tasks t WHERE t.goal_id = g.id AND t.status IN ('in_progress','done')
        ) THEN RETURN false; END IF;
      ELSIF g.method = 'linked' THEN
        lnk := bucket_list.linked_progress(h, g);
        IF lnk IS NULL OR (lnk ? 'unavailable') OR coalesce((lnk ->> 'value')::numeric, 0) <= 0 THEN
          RETURN false;
        END IF;
      END IF;
    END IF;
  END IF;

  IF query_text <> '' THEN
    haystack := lower(concat_ws(
      ' ',
      i.title,
      i.description,
      i.category,
      array_to_string(i.tags, ' '),
      i.priority,
      i.timeframe,
      (SELECT string_agg(m.title || ' ' || m.criteria, ' ') FROM bucket_list.milestones m WHERE m.goal_id = i.id),
      (SELECT string_agg(t.title || ' ' || t.description || ' ' || t.notes, ' ') FROM bucket_list.tasks t WHERE t.goal_id = i.id),
      (SELECT string_agg(a.title || ' ' || a.note, ' ') FROM bucket_list.achievements a WHERE a.goal_id = i.id OR a.wish_id = i.id)
    ));
    FOR word IN SELECT part FROM regexp_split_to_table(query_text, '\s+') part WHERE part <> '' LOOP
      IF strpos(haystack, word) = 0 THEN RETURN false; END IF;
    END LOOP;
  END IF;
  RETURN true;
END $$;

CREATE FUNCTION bucket_list.search_items(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  section_filter text := coalesce(nullif(q ->> 'section', ''), 'active');
  sort_mode text := coalesce(nullif(q ->> 'sort', ''), 'updated');
  lim integer := least(100, greatest(1, coalesce(nullif(q ->> 'limit', '')::int, 24)));
  off integer := greatest(0, coalesce(nullif(q ->> 'offset', '')::int, 0));
  visible_categories jsonb;
  total_count integer;
  rows_json jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  SELECT coalesce(jsonb_agg(cat ORDER BY lower(cat)), '[]'::jsonb) INTO visible_categories
  FROM (
    SELECT DISTINCT btrim(i.category) AS cat
    FROM bucket_list.items i
    JOIN account_platform.resources r ON r.id = i.id
    WHERE r.module = 'M06' AND btrim(i.category) <> ''
      AND ((section_filter = 'trash' AND r.deleted_at IS NOT NULL AND r.owner_id = actor)
        OR (section_filter = 'archive' AND r.deleted_at IS NULL AND i.is_archived AND app_internal.can_read_resource(h, i.id))
        OR (section_filter = 'active' AND r.deleted_at IS NULL AND NOT i.is_archived AND app_internal.can_read_resource(h, i.id)))
  ) cats;

  WITH matched AS MATERIALIZED (
    SELECT i.id, i.title, i.updated_at, g.deadline_date
    FROM bucket_list.items i
    JOIN account_platform.resources r ON r.id = i.id
    LEFT JOIN bucket_list.goals g ON g.id = i.id
    WHERE r.module = 'M06'
      AND bucket_list.item_matches_search(h, actor, i, r, q)
  ), ordered AS (
    SELECT id, row_number() OVER (
      ORDER BY
        CASE WHEN sort_mode = 'title' THEN lower(title) END ASC,
        CASE WHEN sort_mode = 'deadline' THEN deadline_date END ASC NULLS LAST,
        updated_at DESC,
        id
    ) AS pos
    FROM matched
  ), paged AS (
    SELECT id, pos FROM ordered ORDER BY pos LIMIT lim OFFSET off
  )
  SELECT
    (SELECT count(*)::int FROM matched),
    coalesce((
      SELECT jsonb_agg(bucket_list.project_item(h, entry) ORDER BY p.pos)
      FROM paged p
      CROSS JOIN LATERAL (
        SELECT bucket_list.read_items(h, jsonb_build_object('id', p.id)) -> 0 AS entry
      ) row_data
    ), '[]'::jsonb)
  INTO total_count, rows_json;

  RETURN jsonb_build_object(
    'count', total_count,
    'limit', lim,
    'offset', off,
    'categories', visible_categories,
    'items', rows_json
  );
EXCEPTION WHEN data_exception THEN
  RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
END $$;

CREATE FUNCTION bucket_list.insights(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  scope_filter text := coalesce(nullif(q ->> 'scope', ''), 'all');
  category_filter text := lower(btrim(coalesce(q ->> 'category', '')));
  year_filter integer := nullif(q ->> 'year', '')::integer;
  today_date date := coalesce(nullif(q ->> 'today', '')::date, current_date);
  result jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  WITH base AS MATERIALIZED (
    SELECT i.*, r.kind, r.owner_id, bucket_list.item_is_shared(i.id) AS is_shared
    FROM bucket_list.items i
    JOIN account_platform.resources r ON r.id = i.id
    WHERE r.module = 'M06' AND r.deleted_at IS NULL
      AND app_internal.can_read_resource(h, i.id)
      AND (scope_filter = 'all'
        OR (scope_filter = 'shared' AND bucket_list.item_is_shared(i.id))
        OR (scope_filter = 'personal' AND NOT bucket_list.item_is_shared(i.id)))
      AND (category_filter = '' OR lower(btrim(i.category)) = category_filter)
  ), scoped_active AS MATERIALIZED (
    SELECT b.* FROM base b
    LEFT JOIN bucket_list.goals g ON g.id = b.id
    WHERE NOT b.is_archived AND (
      year_filter IS NULL
      OR (g.id IS NOT NULL AND g.deadline_date IS NOT NULL AND extract(year FROM g.deadline_date)::int = year_filter)
      OR (b.fulfilled_date IS NOT NULL AND extract(year FROM b.fulfilled_date)::int = year_filter)
      OR EXISTS (
        SELECT 1 FROM bucket_list.achievements a
        WHERE (a.goal_id = b.id OR a.wish_id = b.id)
          AND extract(year FROM a.achieved_on)::int = year_filter
      )
      OR (
        (g.id IS NULL OR g.deadline_date IS NULL)
        AND b.fulfilled_date IS NULL
        AND extract(year FROM b.updated_at)::int = year_filter
      )
    )
  ), active_goals AS MATERIALIZED (
    SELECT g.* FROM scoped_active s JOIN bucket_list.goals g ON g.id = s.id
  )
  SELECT jsonb_build_object(
    'scope', scope_filter,
    'wishesTotal', (SELECT count(*)::int FROM scoped_active WHERE kind = 'wish'),
    'wishesFulfilled', (SELECT count(*)::int FROM scoped_active WHERE kind = 'wish' AND status = 'fulfilled'),
    'goalsDraft', (SELECT count(*)::int FROM active_goals WHERE state = 'draft'),
    'goalsActive', (SELECT count(*)::int FROM active_goals WHERE state = 'active'),
    'goalsPaused', (SELECT count(*)::int FROM active_goals WHERE state = 'paused'),
    'goalsCompleted', (SELECT count(*)::int FROM active_goals WHERE state = 'completed'),
    'goalsCancelled', (SELECT count(*)::int FROM active_goals WHERE state = 'cancelled'),
    'goalsOverdue', (
      SELECT count(*)::int FROM active_goals
      WHERE state = 'active' AND deadline_date IS NOT NULL AND deadline_date < today_date
    ),
    'milestonesUpcoming', (
      SELECT count(*)::int FROM bucket_list.milestones m
      JOIN active_goals g ON g.id = m.goal_id
      WHERE g.state = 'active' AND m.status NOT IN ('completed','skipped','cancelled')
        AND m.due_date IS NOT NULL AND m.due_date >= today_date
    ),
    'achievementsTotal', (
      SELECT count(*)::int FROM bucket_list.achievements a
      WHERE (year_filter IS NULL OR extract(year FROM a.achieved_on)::int = year_filter)
        AND (
          EXISTS (SELECT 1 FROM base b WHERE b.id = a.goal_id)
          OR EXISTS (SELECT 1 FROM base b WHERE b.id = a.wish_id)
        )
    ),
    'archivedTotal', (SELECT count(*)::int FROM base WHERE is_archived),
    'missingMetricGoals', (
      SELECT count(*)::int FROM active_goals g
      WHERE g.state = 'active' AND (
        (g.method = 'numeric' AND g.current_value IS NULL)
        OR (g.method = 'checklist' AND coalesce((bucket_list.goal_checklist(g) ->> 'eligible')::int, 0) = 0)
        OR (g.method = 'linked' AND coalesce((bucket_list.linked_progress(h, g) ? 'unavailable'), true))
      )
    ),
    'categories', coalesce((
      SELECT jsonb_agg(jsonb_build_object('name', name, 'count', cnt) ORDER BY cnt DESC, lower(name))
      FROM (
        SELECT btrim(category) AS name, count(*)::int AS cnt
        FROM scoped_active WHERE btrim(category) <> ''
        GROUP BY btrim(category)
      ) c
    ), '[]'::jsonb)
  ) INTO result;
  RETURN result;
EXCEPTION WHEN data_exception THEN
  RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
END $$;

CREATE FUNCTION bucket_list.sanitize_export_item(entry jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT (entry - 'partner' - 'grant' - 'ownerId' - 'actorId' - 'history')
    || CASE WHEN entry ? 'pins' THEN jsonb_build_object('pins', coalesce((
      SELECT jsonb_agg(p || CASE WHEN p ? 'source' THEN jsonb_build_object('referenceOnly', true) ELSE '{}'::jsonb END ORDER BY pos)
      FROM jsonb_array_elements(entry -> 'pins') WITH ORDINALITY x(p, pos)
    ), '[]'::jsonb)) ELSE '{}'::jsonb END
    || CASE WHEN (entry -> 'goal' -> 'linked') IS NOT NULL AND jsonb_typeof(entry -> 'goal' -> 'linked') = 'object'
      THEN jsonb_set(
        jsonb_build_object('goal', entry -> 'goal'),
        '{goal,linked,referenceOnly}', 'true'::jsonb
      ) ELSE '{}'::jsonb END
    || CASE WHEN entry ? 'calendar' THEN jsonb_build_object('calendar', coalesce((
      SELECT jsonb_object_agg(k, v || jsonb_build_object('referenceOnly', true))
      FROM jsonb_each(entry -> 'calendar') e(k, v)
    ), '{}'::jsonb)) ELSE '{}'::jsonb END
$$;

CREATE FUNCTION bucket_list.export_payload(h text, job uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  req bucket_list.export_requests%ROWTYPE;
  rows_json jsonb;
BEGIN
  IF actor IS NULL OR job IS NULL THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  SELECT x.* INTO req
  FROM bucket_list.export_requests x
  JOIN account_platform.export_jobs j ON j.id = x.job_id
  WHERE x.job_id = job AND j.account_id = actor AND j.status = 'completed';
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF req.scope = 'item' THEN
    IF req.item_id IS NULL OR NOT app_internal.can_read_resource(h, req.item_id) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    rows_json := jsonb_build_array(
      bucket_list.sanitize_export_item(
        bucket_list.project_item(h, bucket_list.read_items(h, jsonb_build_object('id', req.item_id)) -> 0)
      )
    );
  ELSE
    SELECT coalesce(jsonb_agg(bucket_list.sanitize_export_item(bucket_list.project_item(h, entry)) ORDER BY pos), '[]'::jsonb)
    INTO rows_json
    FROM jsonb_array_elements(bucket_list.read_items(h, '{}'::jsonb)) WITH ORDINALITY t(entry, pos)
    WHERE NOT (entry ? 'deleted')
      AND (req.scope = 'all'
        OR (req.scope = 'shared' AND coalesce((entry ->> 'isShared')::boolean, false))
        OR (req.scope = 'personal' AND NOT coalesce((entry ->> 'isShared')::boolean, false)));
  END IF;
  RETURN jsonb_build_object(
    'schema', 'ourspace.m06.v1',
    'scope', req.scope,
    'exportedAt', statement_timestamp(),
    'notice', 'Chỉ gồm dữ liệu và tham chiếu bạn hiện có quyền xem. Không bao gồm tệp gốc M02 hoặc số liệu riêng M07.',
    'items', rows_json
  );
END $$;

CREATE FUNCTION bucket_list.list_export_jobs(h text)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', j.id,
    'scope', x.scope,
    'itemId', x.item_id,
    'createdAt', j.created_at
  ) ORDER BY j.created_at DESC), '[]'::jsonb)
  FROM (
    SELECT j.id, j.created_at
    FROM account_platform.export_jobs j
    JOIN bucket_list.export_requests x ON x.job_id = j.id
    WHERE j.account_id = app_internal.session_actor(h) AND j.status = 'completed'
    ORDER BY j.created_at DESC
    LIMIT 20
  ) j
  JOIN bucket_list.export_requests x ON x.job_id = j.id
$$;

ALTER FUNCTION bucket_list.change_item(text, uuid, jsonb) RENAME TO change_without_recovery;
CREATE FUNCTION bucket_list.change_item(h text, actor uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  op text := q ->> 'op';
  target uuid := (q ->> 'id')::uuid;
  rev bigint := (q ->> 'version')::bigint;
  requested_scope text;
  job_id uuid;
  trash_id uuid;
BEGIN
  IF op = 'trash' THEN
    RETURN bucket_list.trash_item(h, actor, target, rev);
  ELSIF op = 'restore' THEN
    SELECT ti.id INTO trash_id
    FROM account_platform.trashed_items ti
    JOIN account_platform.resources r ON r.id = ti.source_id
    WHERE ti.source_id = target AND ti.source_module = 'M06'
      AND ti.owner_id = actor AND ti.state = 'trashed'
      AND r.deleted_at IS NOT NULL AND r.version = rev
    ORDER BY ti.trashed_at DESC
    LIMIT 1;
    IF trash_id IS NULL THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    UPDATE account_platform.trashed_items SET state = 'restored' WHERE id = trash_id;
    RETURN target;
  ELSIF op = 'purge' THEN
    IF q -> 'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    SELECT ti.id INTO trash_id
    FROM account_platform.trashed_items ti
    JOIN account_platform.resources r ON r.id = ti.source_id
    WHERE ti.source_id = target AND ti.source_module = 'M06'
      AND ti.owner_id = actor AND ti.state = 'trashed'
      AND r.deleted_at IS NOT NULL AND r.version = rev
    ORDER BY ti.trashed_at DESC
    LIMIT 1;
    IF trash_id IS NULL THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    UPDATE account_platform.trashed_items SET state = 'purged' WHERE id = trash_id;
    RETURN target;
  ELSIF op = 'export.create' THEN
    IF q -> 'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
    END IF;
    requested_scope := coalesce(nullif(q ->> 'scope', ''), 'all');
    IF requested_scope NOT IN ('all','personal','shared','item') THEN
      RAISE EXCEPTION 'invalid scope' USING ERRCODE = '22023';
    END IF;
    IF requested_scope = 'item' THEN
      IF target IS NULL OR NOT app_internal.can_read_resource(h, target) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
      END IF;
    ELSE
      target := NULL;
    END IF;
    job_id := gen_random_uuid();
    INSERT INTO account_platform.export_jobs(id, account_id, scope, status, result_ref, completed_at)
      VALUES (
        job_id,
        actor,
        CASE WHEN requested_scope = 'shared' OR (target IS NOT NULL AND bucket_list.item_is_shared(target))
          THEN 'shared' ELSE 'personal' END,
        'completed',
        'm06.bucket_list:' || job_id,
        clock_timestamp()
      );
    INSERT INTO bucket_list.export_requests(job_id, item_id, scope)
      VALUES (job_id, target, requested_scope);
    RETURN job_id;
  END IF;
  RETURN bucket_list.change_without_recovery(h, actor, q);
END $$;

ALTER FUNCTION bucket_list.project_item(text, jsonb) RENAME TO project_without_recovery;
CREATE FUNCTION bucket_list.project_item(h text, entry jsonb)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT bucket_list.project_without_recovery(h, entry) || CASE
    WHEN entry ? 'deleted' THEN jsonb_build_object(
      'trashId', (
        SELECT ti.id FROM account_platform.trashed_items ti
        WHERE ti.source_id = (entry ->> 'id')::uuid AND ti.source_module = 'M06'
          AND ti.owner_id = app_internal.session_actor(h) AND ti.state = 'trashed'
        ORDER BY ti.trashed_at DESC LIMIT 1
      )
    )
    WHEN entry ->> 'role' = 'owner' THEN jsonb_build_object(
      'missingAfterRestore', bucket_list.has_missing_after_restore(h, (entry ->> 'id')::uuid)
    )
    ELSE '{}'::jsonb
  END
$$;

CREATE OR REPLACE FUNCTION app_internal.read_bucket_list(h text, q jsonb)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT CASE
    WHEN q ->> 'view' = 'search' THEN bucket_list.search_items(h, q)
    WHEN q ->> 'view' = 'insights' THEN bucket_list.insights(h, q)
    WHEN q ->> 'view' = 'export_read' THEN bucket_list.export_payload(h, (q ->> 'job')::uuid)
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

ALTER FUNCTION app_internal.write_bucket_list(text, uuid, jsonb) RENAME TO write_bucket_list_0354;
CREATE FUNCTION app_internal.write_bucket_list(h text, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text := encode(sha256(convert_to(q::text, 'UTF8')), 'hex');
  target uuid;
BEGIN
  IF coalesce(q ->> 'op', '') <> 'export.create' THEN
    RETURN app_internal.write_bucket_list_0354(h, cmd, q);
  END IF;
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF cmd IS NULL OR q IS NULL OR octet_length(q::text) > 65536 THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('bucket:' || actor::text || cmd::text, 0));
  PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  PERFORM 1 FROM account_platform.sessions WHERE token_hash = h AND account_id = actor
    AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = cmd;
  IF FOUND THEN
    IF prior.module <> 'M06' OR prior.action <> 'export.create' OR prior.request_hash <> fingerprint THEN
      RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  target := bucket_list.change_item(h, actor, q);
  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES (actor, cmd, 'M06', 'export.create', fingerprint, target);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M06', 'export.create', target);
  RETURN target;
EXCEPTION
  WHEN data_exception OR check_violation OR not_null_violation THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA bucket_list FROM PUBLIC;
REVOKE ALL ON FUNCTION
  app_internal.write_bucket_list_0354(text, uuid, jsonb),
  app_internal.write_bucket_list(text, uuid, jsonb),
  app_internal.read_bucket_list(text, jsonb)
FROM PUBLIC;

DO $runtime$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.write_bucket_list_0354(text, uuid, jsonb) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION
      app_internal.read_bucket_list(text, jsonb),
      app_internal.write_bucket_list(text, uuid, jsonb)
    TO ourspace_runtime;
  END IF;
END $runtime$;
