-- M07 BR-39. Protect shared totals and recheck pending expense ACL on closed periods.
CREATE OR REPLACE FUNCTION budget_savings.budget_usage(h text, b budget_savings.budgets)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  scale integer := budget_savings.currency_scale(b.currency);
  actual_net numeric := 0;
  pending_total numeric := 0;
  matched_count integer := 0;
  pct numeric := 0;
  alert_state text := 'ok';
  th integer;
  shared_space uuid;
  pending_ids jsonb;
  matched_ids jsonb := '[]'::jsonb;
BEGIN
  IF b.trip_id IS NOT NULL AND app_internal.can_read_resource(h,b.trip_id) IS NOT TRUE THEN
    RETURN NULL;
  END IF;
  -- An explicit budget grant narrows both views to expenses shared in this couple.
  SELECT g.space_id INTO shared_space FROM account_platform.resource_grants g
    JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
    WHERE g.resource_id=b.id AND g.revoked_at IS NULL;
  WITH eligible AS (
    SELECT DISTINCT e.id, e.amount, e.status
    FROM budget_savings.expenses e
    JOIN account_platform.resources r ON r.id=e.id
    WHERE r.deleted_at IS NULL
      AND e.currency=b.currency
      AND e.spent_on BETWEEN b.period_start AND b.period_end
      AND e.status IN ('confirmed','pending')
      AND app_internal.can_read_resource(h, e.id)
      AND (shared_space IS NULL OR EXISTS (
        SELECT FROM account_platform.resource_grants eg
        WHERE eg.resource_id=e.id AND eg.space_id=shared_space AND eg.revoked_at IS NULL
      ))
      AND (b.space_id IS NULL OR e.space_id=b.space_id)
      AND (b.category_id IS NULL OR e.category_id=b.category_id)
      AND (b.trip_id IS NULL OR EXISTS (
        SELECT 1 FROM budget_savings.expense_sources es
        WHERE es.expense_id=e.id
          AND es.source_id IN (SELECT travel_planner.expense_targets(h,b.trip_id))
      ))
  )
  SELECT
    coalesce(sum(CASE WHEN status='confirmed' THEN budget_savings.expense_net_amount(id) ELSE 0 END), 0),
    coalesce(sum(CASE WHEN status='pending' THEN amount ELSE 0 END), 0),
    count(*) FILTER (WHERE status='confirmed')::integer,
    coalesce(jsonb_agg(id ORDER BY id) FILTER (WHERE status='confirmed'), '[]'::jsonb),
    coalesce(jsonb_agg(id ORDER BY id) FILTER (WHERE status='pending'), '[]'::jsonb)
  INTO actual_net, pending_total, matched_count, matched_ids, pending_ids
  FROM eligible;

  IF b.limit_amount > 0 THEN
    pct := round((actual_net * 100) / b.limit_amount, 2);
  END IF;
  IF actual_net > b.limit_amount THEN
    alert_state := 'over_100';
  ELSIF actual_net = b.limit_amount THEN
    alert_state := 'at_100';
  ELSE
    FOREACH th IN ARRAY b.alert_thresholds LOOP
      IF actual_net * 100 >= th * b.limit_amount THEN alert_state := 'warning_' || th::text; END IF;
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'id', b.id, 'version', (SELECT version FROM account_platform.resources WHERE id=b.id),
    'owner',(SELECT owner_id=app_internal.session_actor(h) FROM account_platform.resources WHERE id=b.id),
    'title', b.title, 'scope', b.scope, 'currency', b.currency,
    'limitAmount', round(b.limit_amount, scale)::text,
    'actualNet', round(actual_net, scale)::text,
    'remaining', round(b.limit_amount - actual_net, scale)::text,
    'pendingAmount', round(pending_total, scale)::text,
    'usagePercent', pct::text,
    'alertState', alert_state,
    'alertThresholds', to_jsonb(b.alert_thresholds),
    'expenseCount', matched_count,
    'expenseIds', matched_ids, 'pendingIds', pending_ids, 'shared',shared_space IS NOT NULL,
    'periodStart', b.period_start, 'periodEnd', b.period_end, 'timezone', b.timezone,
    'categoryId', b.category_id, 'tripId', b.trip_id, 'spaceId', b.space_id,
    'status', b.status, 'closedSnapshot', CASE WHEN b.closed_snapshot IS NOT NULL
      AND EXISTS(SELECT FROM account_platform.resources WHERE id=b.id AND owner_id=app_internal.session_actor(h))
      AND (b.closed_snapshot ? 'pendingIds' OR (b.closed_snapshot->>'pendingAmount')::numeric=0)
      AND NOT EXISTS (SELECT FROM jsonb_array_elements_text(
        (b.closed_snapshot->'expenseIds') || coalesce(b.closed_snapshot->'pendingIds','[]'::jsonb)) e
        WHERE app_internal.can_read_resource(h,e::uuid) IS NOT TRUE)
      THEN b.closed_snapshot END, 'closedAt', b.closed_at,
    'rolloverEnabled', false
  );
END $$;
