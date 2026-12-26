-- M07 D14–17, D23–25 / P0-M07-06, P0-M07-08, P0-M07-09 / DEC-04.A3, GS-08, GS-09.
CREATE TABLE budget_savings.budgets (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 160),
  scope text NOT NULL CHECK (scope IN ('monthly','category','trip','custom')),
  currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  limit_amount numeric NOT NULL CHECK (limit_amount > 0),
  period_start date NOT NULL,
  period_end date NOT NULL,
  timezone text NOT NULL DEFAULT 'Asia/Ho_Chi_Minh' CHECK (length(btrim(timezone)) BETWEEN 1 AND 64),
  category_id uuid REFERENCES budget_savings.categories(id),
  trip_id uuid REFERENCES account_platform.resources(id),
  space_id uuid REFERENCES budget_savings.spaces(id),
  alert_thresholds integer[] NOT NULL DEFAULT ARRAY[80, 100],
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','closed','archived')),
  closed_snapshot jsonb,
  closed_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (period_end >= period_start),
  CHECK (cardinality(alert_thresholds)>0 AND 0 < ALL(alert_thresholds) AND 100 >= ALL(alert_thresholds))
);

CREATE TABLE budget_savings.recurring_rules (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 160),
  amount numeric NOT NULL CHECK (amount > 0),
  currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  category_id uuid REFERENCES budget_savings.categories(id),
  cadence text NOT NULL CHECK (cadence IN ('daily','weekly','monthly','yearly')),
  interval_count integer NOT NULL DEFAULT 1 CHECK (interval_count BETWEEN 1 AND 365),
  anchor_date date NOT NULL,
  day_of_month integer CHECK (day_of_month IS NULL OR day_of_month BETWEEN 1 AND 31),
  timezone text NOT NULL DEFAULT 'Asia/Ho_Chi_Minh' CHECK (length(btrim(timezone)) BETWEEN 1 AND 64),
  template jsonb NOT NULL,
  split_method text NOT NULL DEFAULT 'equal' CHECK (split_method IN ('equal','fixed','percentage','weighted')),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','paused','ended')),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE budget_savings.recurring_candidates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  rule_id uuid NOT NULL REFERENCES budget_savings.recurring_rules(id),
  period_key text NOT NULL,
  due_date date NOT NULL,
  amount numeric NOT NULL CHECK (amount > 0),
  currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','confirmed','skipped')),
  expense_id uuid REFERENCES budget_savings.expenses(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  template jsonb NOT NULL,
  UNIQUE (rule_id, period_key)
);

CREATE TABLE budget_savings.fx_snapshots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  base_currency text NOT NULL CHECK (base_currency ~ '^[A-Z]{3}$'),
  quote_currency text NOT NULL CHECK (quote_currency ~ '^[A-Z]{3}$'),
  rate numeric NOT NULL CHECK (rate > 0),
  effective_date date NOT NULL,
  source_label text NOT NULL CHECK (length(btrim(source_label)) BETWEEN 1 AND 120),
  method text NOT NULL DEFAULT 'manual' CHECK (length(btrim(method)) BETWEEN 1 AND 60),
  confirmed_by uuid NOT NULL REFERENCES account_platform.accounts(id),
  confirmed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (base_currency <> quote_currency)
);
CREATE INDEX fx_snapshots_pair_date ON budget_savings.fx_snapshots(base_currency, quote_currency, effective_date DESC);

DO $rls$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['budgets','recurring_rules','recurring_candidates','fx_snapshots'] LOOP
    EXECUTE format('ALTER TABLE budget_savings.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE budget_savings.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON budget_savings.%I FROM PUBLIC', t);
  END LOOP;
END $rls$;

INSERT INTO app_internal.resource_role_policies(module, kind, role)
VALUES ('M07','budget','viewer'),('M07','budget','editor'),('M07','recurring','viewer')
ON CONFLICT DO NOTHING;

-- Deduplicated confirmed net usage for one budget (GS-09, BR-M07-34, BR-M07-39).
CREATE FUNCTION budget_savings.budget_usage(h text, b budget_savings.budgets)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  scale integer := budget_savings.currency_scale(b.currency);
  actual_net numeric := 0;
  pending_total numeric := 0;
  matched_count integer := 0;
  pct numeric := 0;
  alert_state text := 'ok';
  th integer;
  matched_ids jsonb := '[]'::jsonb;
BEGIN
  IF b.trip_id IS NOT NULL AND app_internal.can_read_resource(h,b.trip_id) IS NOT TRUE THEN
    RETURN NULL;
  END IF;
  WITH eligible AS (
    SELECT DISTINCT e.id, e.amount, e.status
    FROM budget_savings.expenses e
    JOIN account_platform.resources r ON r.id=e.id
    WHERE r.deleted_at IS NULL
      AND e.currency=b.currency
      AND e.spent_on BETWEEN b.period_start AND b.period_end
      AND e.status IN ('confirmed','pending')
      AND app_internal.can_read_resource(h, e.id)
      AND (b.space_id IS NULL OR e.space_id=b.space_id)
      AND (b.category_id IS NULL OR e.category_id=b.category_id)
      AND (b.trip_id IS NULL OR EXISTS (
        SELECT 1 FROM budget_savings.expense_sources es
        WHERE es.expense_id=e.id AND app_internal.can_read_resource(h,es.source_id) AND (
          es.source_id=b.trip_id
          OR EXISTS (SELECT 1 FROM travel_planner.activities a WHERE a.id=es.source_id AND a.trip_id=b.trip_id)
          OR EXISTS (SELECT 1 FROM travel_planner.bookings bk WHERE bk.id=es.source_id AND bk.trip_id=b.trip_id)
        )
      ))
  )
  SELECT
    coalesce(sum(CASE WHEN status='confirmed' THEN budget_savings.expense_net_amount(id) ELSE 0 END), 0),
    coalesce(sum(CASE WHEN status='pending' THEN amount ELSE 0 END), 0),
    count(*) FILTER (WHERE status='confirmed')::integer,
    coalesce(jsonb_agg(id ORDER BY id) FILTER (WHERE status='confirmed'), '[]'::jsonb)
  INTO actual_net, pending_total, matched_count, matched_ids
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
    'expenseIds', matched_ids,
    'periodStart', b.period_start, 'periodEnd', b.period_end, 'timezone', b.timezone,
    'categoryId', b.category_id, 'tripId', b.trip_id, 'spaceId', b.space_id,
    'status', b.status, 'closedSnapshot', CASE WHEN b.closed_snapshot IS NOT NULL
      AND EXISTS(SELECT FROM account_platform.resources WHERE id=b.id AND owner_id=app_internal.session_actor(h))
      AND NOT EXISTS (SELECT FROM jsonb_array_elements_text(b.closed_snapshot->'expenseIds') e
        WHERE app_internal.can_read_resource(h,e::uuid) IS NOT TRUE)
      THEN b.closed_snapshot END, 'closedAt', b.closed_at,
    'rolloverEnabled', false
  );
END $$;

-- Exact multi-currency summary: NEVER mixes currencies without explicit FX snapshot (GS-08, AC-M07-43, AC-M07-63).
CREATE FUNCTION budget_savings.multi_currency_summary(h text, p_target_currency text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  rec record;
  originals jsonb := '[]'::jsonb;
  missing jsonb := '[]'::jsonb;
  residues jsonb := '[]'::jsonb;
  conversions jsonb := '[]'::jsonb;
  converted numeric;
  converted_total numeric := 0;
  has_target boolean := nullif(p_target_currency,'') IS NOT NULL;
  fx_row budget_savings.fx_snapshots;
  scale integer;
  target_scale integer;
BEGIN
  IF has_target THEN
    target_scale := budget_savings.currency_scale(p_target_currency);
  END IF;
  FOR rec IN
    SELECT e.currency, sum(budget_savings.expense_net_amount(e.id)) AS total, count(*)::integer AS cnt
    FROM budget_savings.expenses e
    JOIN account_platform.resources r ON r.id=e.id
    WHERE r.deleted_at IS NULL AND e.status='confirmed' AND app_internal.can_read_resource(h, e.id)
    GROUP BY e.currency ORDER BY e.currency
  LOOP
    scale := budget_savings.currency_scale(rec.currency);
    originals := originals || jsonb_build_object(
      'currency', rec.currency,
      'total', round(rec.total, scale)::text,
      'expenseCount', rec.cnt
    );
    IF has_target THEN
      IF rec.currency = p_target_currency THEN
        converted_total := converted_total + rec.total;
      ELSE
        SELECT * INTO fx_row FROM budget_savings.fx_snapshots
          WHERE base_currency=rec.currency AND quote_currency=p_target_currency
            AND effective_date<=current_date AND owner_id=actor
          ORDER BY effective_date DESC, confirmed_at DESC LIMIT 1;
        IF NOT FOUND THEN
          missing := missing || to_jsonb(rec.currency);
        ELSE
          converted := rec.total * fx_row.rate;
          conversions := conversions || jsonb_build_object('currency',rec.currency,'snapshot',fx_row.id,
            'exact',trim_scale(converted)::text, 'rate',fx_row.rate::text, 'date',fx_row.effective_date);
          IF converted <> trunc(converted,target_scale) THEN
            -- OP-04: expose the exact result and block implicit rounding.
            residues := residues || jsonb_build_object('currency',rec.currency,
              'remainder',trim_scale(converted-trunc(converted,target_scale))::text);
          ELSE
            converted_total := converted_total + converted;
          END IF;
        END IF;
      END IF;
    END IF;
  END LOOP;
  RETURN jsonb_build_object(
    'originals', originals, 'conversions',conversions, 'residues',residues,
    'targetCurrency', nullif(p_target_currency,''),
    'convertedTotal', CASE WHEN has_target AND missing='[]'::jsonb AND residues='[]'::jsonb THEN round(converted_total, target_scale)::text END,
    'convertedPartialTotal', CASE WHEN has_target AND (missing<>'[]'::jsonb OR residues<>'[]'::jsonb) THEN round(converted_total, target_scale)::text END,
    'missingCurrencies', missing,
    'fxIncomplete', has_target AND (missing<>'[]'::jsonb OR residues<>'[]'::jsonb),
    'noCrossCurrencySum', NOT has_target
  );
END $$;

CREATE FUNCTION budget_savings.next_due_date(rule budget_savings.recurring_rules, p_period_date date)
RETURNS date LANGUAGE sql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT CASE
    WHEN rule.cadence = 'monthly' AND rule.day_of_month IS NOT NULL THEN
      make_date(
        extract(year FROM p_period_date)::integer,
        extract(month FROM p_period_date)::integer,
        least(
          rule.day_of_month,
          extract(day FROM (date_trunc('month', p_period_date) + interval '1 month - 1 day'))::integer
        )
      )
    WHEN rule.cadence = 'yearly' AND rule.day_of_month IS NOT NULL THEN
      make_date(
        extract(year FROM p_period_date)::integer,
        extract(month FROM rule.anchor_date)::integer,
        least(
          rule.day_of_month,
          extract(day FROM (date_trunc('month', make_date(extract(year FROM p_period_date)::integer, extract(month FROM rule.anchor_date)::integer, 1)) + interval '1 month - 1 day'))::integer
        )
      )
    ELSE p_period_date
  END
$$;

CREATE FUNCTION budget_savings.change_planning(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text := q->>'op';
  target_id uuid := (q->>'id')::uuid;
  b budget_savings.budgets;
  rr budget_savings.recurring_rules;
  cand budget_savings.recurring_candidates;
  r account_platform.resources;
  amt numeric;
  curr text;
  p_start date;
  p_end date;
  due date;
  p_key text;
  exp_id uuid;
  sp_id uuid;
  fx_id uuid;
  periods integer;
  thresholds integer[];
  zone text:=coalesce(nullif(q->>'timezone',''),'Asia/Ho_Chi_Minh');
  cat uuid:=nullif(q->>'categoryId','')::uuid;
  trip uuid:=nullif(q->>'tripId','')::uuid;
  space uuid:=nullif(q->>'spaceId','')::uuid;
  template_data jsonb;
BEGIN
  IF NOT EXISTS (SELECT FROM pg_timezone_names WHERE name=zone) THEN
    RAISE EXCEPTION 'invalid timezone' USING ERRCODE='22023';
  END IF;
  IF cat IS NOT NULL AND NOT EXISTS (SELECT FROM budget_savings.categories c
    WHERE c.id=cat AND NOT c.is_archived AND (c.is_builtin OR c.owner_id=actor)) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  IF trip IS NOT NULL AND NOT EXISTS(SELECT FROM travel_planner.trips t
    JOIN account_platform.resources tr ON tr.id=t.id AND tr.deleted_at IS NULL
    WHERE t.id=trip AND app_internal.can_read_resource(h,t.id)) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  IF space IS NOT NULL AND NOT EXISTS(SELECT FROM budget_savings.spaces sp
    JOIN account_platform.resources sr ON sr.id=sp.id WHERE sp.id=space AND sr.owner_id=actor
      AND sp.state='active' AND sr.deleted_at IS NULL) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  IF op IN ('budget.create','budget.edit') THEN
    SELECT array_agg(DISTINCT x::integer ORDER BY x::integer) INTO thresholds
      FROM jsonb_array_elements_text(coalesce(q->'alertThresholds','[80,100]')) x;
    IF thresholds IS NULL OR (q->>'scope'='category') IS DISTINCT FROM (cat IS NOT NULL)
       OR (q->>'scope'='trip') IS DISTINCT FROM (trip IS NOT NULL)
       OR (q->>'scope'='monthly' AND (extract(day FROM (q->>'periodStart')::date)<>1 OR
          (q->>'periodEnd')::date<>((q->>'periodStart')::date+interval '1 month - 1 day')::date)) THEN
      RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023';
    END IF;
  END IF;
  IF op IN ('budget.close','budget.archive','budget.edit','recurring.pause','recurring.resume','recurring.end','recurring.edit') THEN
    SELECT * INTO r FROM account_platform.resources WHERE id=target_id AND module='M07'
      AND kind=split_part(op,'.',1) AND owner_id=actor AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF r.version IS DISTINCT FROM (q->>'version')::bigint THEN RAISE EXCEPTION 'stale version' USING ERRCODE='40001'; END IF;
  END IF;
  IF op IN ('budget.create','budget.edit') THEN
    curr := q->>'currency';
    amt := budget_savings.amount(q->'limitAmount', curr);
    p_start := (q->>'periodStart')::date;
    p_end := (q->>'periodEnd')::date;
    IF amt <= 0 OR NOT isfinite(p_start) OR NOT isfinite(p_end) OR p_start IS NULL OR p_end IS NULL OR p_end < p_start THEN
      RAISE EXCEPTION 'invalid budget' USING ERRCODE='22023';
    END IF;
    IF op='budget.edit' THEN
      UPDATE budget_savings.budgets SET title=btrim(q->>'title'),scope=q->>'scope',currency=curr,
        limit_amount=amt,period_start=p_start,period_end=p_end,timezone=zone,category_id=cat,
        trip_id=trip,space_id=space,alert_thresholds=thresholds,updated_at=clock_timestamp()
        WHERE id=target_id AND status='active';
      IF NOT FOUND THEN RAISE EXCEPTION 'invalid budget state' USING ERRCODE='22023'; END IF;
      UPDATE account_platform.resources SET version=version+1 WHERE id=target_id;
      RETURN target_id;
    END IF;
    target_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id) VALUES (target_id, 'M07', 'budget', actor);
    INSERT INTO budget_savings.budgets(
      id, title, scope, currency, limit_amount, period_start, period_end, timezone,
      category_id, trip_id, space_id, alert_thresholds
    ) VALUES (
      target_id, btrim(q->>'title'), q->>'scope', curr, amt, p_start, p_end,
      coalesce(nullif(q->>'timezone',''),'Asia/Ho_Chi_Minh'),
      nullif(q->>'categoryId','')::uuid, nullif(q->>'tripId','')::uuid, nullif(q->>'spaceId','')::uuid,
      thresholds
    );
    RETURN target_id;
  ELSIF op = 'budget.close' THEN
    SELECT * INTO r FROM account_platform.resources WHERE id=target_id AND module='M07' AND kind='budget' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR r.owner_id <> actor THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    SELECT * INTO STRICT b FROM budget_savings.budgets WHERE id=target_id FOR UPDATE;
    IF b.status <> 'active' THEN RAISE EXCEPTION 'invalid budget state' USING ERRCODE='22023'; END IF;
    UPDATE budget_savings.budgets SET
      status='closed', closed_snapshot=budget_savings.budget_usage(h, b),
      closed_at=clock_timestamp(), updated_at=clock_timestamp()
      WHERE id=target_id;
    UPDATE account_platform.resources SET version=version+1 WHERE id=target_id;
    RETURN target_id;
  ELSIF op = 'budget.archive' THEN
    SELECT * INTO r FROM account_platform.resources WHERE id=target_id AND module='M07' AND kind='budget' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR r.owner_id <> actor THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    UPDATE budget_savings.budgets SET status='archived', updated_at=clock_timestamp() WHERE id=target_id;
    UPDATE account_platform.resources SET version=version+1 WHERE id=target_id;
    RETURN target_id;
  ELSIF op IN ('recurring.create','recurring.edit') THEN
    curr := q->>'currency';
    amt := budget_savings.amount(q->'amount', curr);
    IF amt <= 0 OR (q->>'anchorDate')::date IS NULL THEN
      RAISE EXCEPTION 'invalid recurring rule' USING ERRCODE='22023';
    END IF;
    template_data:=jsonb_build_object('title',btrim(q->>'title'),'categoryId',cat,
      'splitMethod',coalesce(q->>'splitMethod','equal'),
      'payments',coalesce(q->'payments',jsonb_build_array(jsonb_build_object('accountId',actor,'amount',q->>'amount'))),
      'participants',coalesce(q->'participants',jsonb_build_array(jsonb_build_object('accountId',actor))),
      'remainderAssignee',q->>'remainderAssignee');
    IF EXISTS(SELECT FROM jsonb_array_elements((template_data->'payments') || (template_data->'participants')) p
       WHERE (p->>'accountId')::uuid IS DISTINCT FROM actor AND NOT EXISTS(
         SELECT FROM account_platform.couple_memberships a
         JOIN account_platform.couple_memberships member ON a.space_id=member.space_id
         JOIN account_platform.couple_spaces cs ON cs.id=a.space_id AND cs.state='active'
         WHERE a.account_id=actor AND member.account_id=(p->>'accountId')::uuid)) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    IF NOT isfinite((q->>'anchorDate')::date) OR
       (SELECT sum(budget_savings.amount(p->'amount',curr)) FROM jsonb_array_elements(template_data->'payments') p) IS DISTINCT FROM amt THEN
      RAISE EXCEPTION 'invalid template' USING ERRCODE='22023';
    END IF;
    IF (budget_savings.compute_split(amt,curr,template_data->>'splitMethod',template_data->'participants',
      (template_data->>'remainderAssignee')::uuid)->>'needsRemainderChoice')::boolean THEN
      RAISE EXCEPTION 'invalid remainder' USING ERRCODE='22023';
    END IF;
    IF op='recurring.edit' THEN
      UPDATE budget_savings.recurring_rules SET title=template_data->>'title',amount=amt,currency=curr,
        template=template_data,category_id=cat,split_method=template_data->>'splitMethod',
        timezone=zone,interval_count=coalesce((q->>'intervalCount')::integer,interval_count),updated_at=clock_timestamp()
        WHERE id=target_id AND status<>'ended';
      IF NOT FOUND THEN RAISE EXCEPTION 'invalid state' USING ERRCODE='22023'; END IF;
      UPDATE account_platform.resources SET version=version+1 WHERE id=target_id;
      RETURN target_id;
    END IF;
    target_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id) VALUES (target_id, 'M07', 'recurring', actor);
    INSERT INTO budget_savings.recurring_rules(
      id, title, amount, currency, category_id, cadence, interval_count, anchor_date, day_of_month, timezone, split_method, template
    ) VALUES (
      target_id, btrim(q->>'title'), amt, curr, nullif(q->>'categoryId','')::uuid,
      q->>'cadence', coalesce((q->>'intervalCount')::integer, 1),
      (q->>'anchorDate')::date,
      coalesce(nullif(q->>'dayOfMonth','')::integer,extract(day FROM (q->>'anchorDate')::date)::integer),
      coalesce(nullif(q->>'timezone',''),'Asia/Ho_Chi_Minh'),
      coalesce(nullif(q->>'splitMethod',''),'equal'), template_data
    );
    RETURN target_id;
  ELSIF op IN ('recurring.pause','recurring.resume','recurring.end') THEN
    SELECT * INTO r FROM account_platform.resources WHERE id=target_id AND module='M07' AND kind='recurring' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR r.owner_id <> actor THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF NOT EXISTS(SELECT FROM budget_savings.recurring_rules WHERE id=target_id AND
      (status='active' AND op IN ('recurring.pause','recurring.end') OR status='paused' AND op IN ('recurring.resume','recurring.end'))) THEN
      RAISE EXCEPTION 'invalid recurring state' USING ERRCODE='22023';
    END IF;
    UPDATE budget_savings.recurring_rules SET
      status = CASE op WHEN 'recurring.pause' THEN 'paused' WHEN 'recurring.resume' THEN 'active' ELSE 'ended' END,
      updated_at = clock_timestamp()
      WHERE id=target_id AND status <> 'ended';
    IF NOT FOUND THEN RAISE EXCEPTION 'rule ended' USING ERRCODE='22023'; END IF;
    UPDATE account_platform.resources SET version=version+1 WHERE id=target_id;
    RETURN target_id;
  ELSIF op = 'recurring.generate' THEN
    SELECT * INTO r FROM account_platform.resources WHERE id=target_id AND module='M07' AND kind='recurring' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR r.owner_id <> actor THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    SELECT * INTO STRICT rr FROM budget_savings.recurring_rules WHERE id=target_id FOR UPDATE;
    IF rr.status <> 'active' THEN RAISE EXCEPTION 'rule not active' USING ERRCODE='22023'; END IF;
    p_start := coalesce((q->>'periodDate')::date,
      ((coalesce((q->>'asOf')::timestamptz,clock_timestamp())) AT TIME ZONE rr.timezone)::date);
    due := budget_savings.next_due_date(rr, p_start);
    periods:=CASE rr.cadence WHEN 'yearly' THEN extract(year FROM due)-extract(year FROM rr.anchor_date)
      WHEN 'monthly' THEN (extract(year FROM due)-extract(year FROM rr.anchor_date))*12
        +extract(month FROM due)-extract(month FROM rr.anchor_date)
      ELSE due-rr.anchor_date END;
    IF due<rr.anchor_date OR NOT isfinite(due) OR periods % (rr.interval_count * CASE WHEN rr.cadence='weekly' THEN 7 ELSE 1 END) <> 0 THEN
      RAISE EXCEPTION 'invalid occurrence' USING ERRCODE='22023';
    END IF;
    p_key := CASE rr.cadence
      WHEN 'monthly' THEN to_char(due, 'YYYY-MM')
      WHEN 'yearly' THEN to_char(due, 'YYYY')
      ELSE to_char(due, 'YYYY-MM-DD')
    END;
    INSERT INTO budget_savings.recurring_candidates(rule_id, period_key, due_date, amount, currency, status, template)
      VALUES (rr.id, p_key, due, rr.amount, rr.currency, 'pending', rr.template)
      ON CONFLICT (rule_id, period_key) DO NOTHING
      RETURNING id INTO target_id;
    IF target_id IS NULL THEN
      SELECT id INTO target_id FROM budget_savings.recurring_candidates WHERE rule_id=rr.id AND period_key=p_key;
    END IF;
    RETURN target_id;
  ELSIF op IN ('recurring.confirm','recurring.skip') THEN
    SELECT * INTO cand FROM budget_savings.recurring_candidates WHERE id=target_id AND status='pending' FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'candidate unavailable' USING ERRCODE='22023'; END IF;
    SELECT * INTO r FROM account_platform.resources WHERE id=cand.rule_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR r.owner_id<>actor THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF op='recurring.skip' THEN
      UPDATE budget_savings.recurring_candidates SET status='skipped' WHERE id=cand.id;
      RETURN cand.id;
    END IF;
    exp_id:=budget_savings.change_expense(h,actor,cmd,cand.template || jsonb_build_object(
      'op','expense.create','spentOn',cand.due_date,'currency',cand.currency,'amount',cand.amount::text,
      'notes','Từ lịch định kỳ '||cand.period_key));
    UPDATE budget_savings.recurring_candidates SET status='confirmed', expense_id=exp_id WHERE id=cand.id;
    RETURN exp_id;
  ELSIF op = 'fx.save' THEN
    IF (q->>'baseCurrency') IS NULL OR (q->>'quoteCurrency') IS NULL OR (q->>'baseCurrency') = (q->>'quoteCurrency') THEN
      RAISE EXCEPTION 'invalid currencies' USING ERRCODE='22023';
    END IF;
    IF jsonb_typeof(q->'rate') IS DISTINCT FROM 'string' OR (q->>'rate') !~ '^[0-9]+([.][0-9]+)?$' OR (q->>'rate')::numeric <= 0 THEN
      RAISE EXCEPTION 'invalid fx rate' USING ERRCODE='22023';
    END IF;
    fx_id := gen_random_uuid();
    INSERT INTO budget_savings.fx_snapshots(
      id, owner_id, base_currency, quote_currency, rate, effective_date, source_label, method, confirmed_by
    ) VALUES (
      fx_id, actor, q->>'baseCurrency', q->>'quoteCurrency', (q->>'rate')::numeric,
      coalesce((q->>'effectiveDate')::date, current_date),
      btrim(q->>'sourceLabel'), coalesce(nullif(btrim(coalesce(q->>'method','')),''),'manual'), actor
    );
    RETURN fx_id;
  ELSIF op = 'settlement.create_cross_currency' THEN
    IF NOT isfinite(coalesce(nullif(q->>'fxEffectiveDate','')::date,current_date)) OR q->>'receivedCurrency' IS NOT NULL AND q->>'receivedCurrency'=q->>'currency' OR
      EXISTS (SELECT FROM jsonb_each(q) kv WHERE kv.key IN ('fxRate','fxRemainder','fxFee')
        AND kv.value <> '""'::jsonb AND (jsonb_typeof(kv.value)<>'string' OR (kv.value #>> '{}') !~ '^[0-9]+([.][0-9]+)?$')) THEN
      RAISE EXCEPTION 'invalid conversion' USING ERRCODE='22023';
    END IF;
    SELECT cs.id INTO sp_id FROM account_platform.couple_memberships am
      JOIN account_platform.couple_spaces cs ON cs.id=am.space_id
      JOIN account_platform.couple_memberships pm ON pm.space_id=cs.id AND pm.account_id=(q->>'receiverId')::uuid
      WHERE am.account_id=actor ORDER BY (cs.state='active') DESC, cs.created_at DESC LIMIT 1;
    IF sp_id IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    PERFORM budget_savings.check_space_policy(sp_id, false);
    target_id := gen_random_uuid();
    INSERT INTO budget_savings.settlements(
      id, sender_id, receiver_id, amount, currency, settled_on, method, note, space_id, status,
      received_amount, received_currency, fx_rate, fx_fee, fx_remainder, fx_source, fx_effective_date
    ) VALUES (
      target_id, actor, (q->>'receiverId')::uuid,
      budget_savings.amount(q->'amount', q->>'currency'), q->>'currency',
      coalesce((q->>'settledOn')::date, current_date), 'cross_currency', coalesce(q->>'note',''), sp_id, 'pending',
      CASE WHEN q ? 'receivedAmount' AND q->>'receivedAmount' <> '' THEN budget_savings.amount(q->'receivedAmount', q->>'receivedCurrency') END,
      nullif(q->>'receivedCurrency',''),
      CASE WHEN q->'acceptFx'='true'::jsonb AND q ? 'fxRate' AND q->>'fxRate' <> '' THEN (q->>'fxRate')::numeric END,
      CASE WHEN q ? 'fxFee' AND q->>'fxFee' <> '' THEN budget_savings.amount(q->'fxFee',q->>'receivedCurrency') END,
      CASE WHEN q ? 'fxRemainder' AND q->>'fxRemainder' <> '' THEN (q->>'fxRemainder')::numeric END,
      nullif(btrim(coalesce(q->>'fxSource','')),''),
      nullif(q->>'fxEffectiveDate','')::date
    );
    RETURN target_id;
  END IF;
  RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
END $$;

ALTER FUNCTION app_internal.read_budget_savings(text, jsonb) RENAME TO read_budget_savings_0360;
CREATE FUNCTION app_internal.read_budget_savings(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  v text := q->>'view';
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF v='settlements' THEN
    RETURN coalesce((SELECT jsonb_agg(item || jsonb_build_object('fxSource',s.fx_source,
      'fxEffectiveDate',s.fx_effective_date) ORDER BY s.created_at DESC)
      FROM jsonb_array_elements(app_internal.read_budget_savings_0360(h,q)) item
      JOIN budget_savings.settlements s ON s.id=(item->>'id')::uuid),'[]');
  ELSIF v='workspace' THEN
    RETURN jsonb_build_object(
      'funds', app_internal.read_budget_savings(h,'{"view":"funds"}'),
      'spaces', app_internal.read_budget_savings(h,'{"view":"spaces"}'),
      'context', app_internal.read_budget_savings(h,'{"view":"context"}'),
      'categories', app_internal.read_budget_savings(h,'{"view":"categories"}'),
      'expenses', app_internal.read_budget_savings(h,'{"view":"expenses"}'),
      'balances', app_internal.read_budget_savings(h,'{"view":"balances"}'),
      'settlements', app_internal.read_budget_savings(h,'{"view":"settlements"}'),
      'refunds', app_internal.read_budget_savings(h,'{"view":"refunds"}'),
      'adjustments', app_internal.read_budget_savings(h,'{"view":"adjustments"}'),
      'budgets', app_internal.read_budget_savings(h,'{"view":"budgets"}'),
      'recurring', app_internal.read_budget_savings(h,'{"view":"recurring"}'),
      'fxSnapshots', app_internal.read_budget_savings(h,'{"view":"fx"}'),
      'trips', app_internal.read_budget_savings(h,'{"view":"planning_trips"}'),
      'multiSummary',budget_savings.multi_currency_summary(h,q->>'targetCurrency')
    );
  ELSIF v='planning_trips' THEN
    RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id',t.id,'title',t.title) ORDER BY t.title)
      FROM travel_planner.trips t JOIN account_platform.resources tr ON tr.id=t.id
      WHERE tr.deleted_at IS NULL AND app_internal.can_read_resource(h,t.id)), '[]');
  ELSIF v = 'budgets' THEN
    RETURN coalesce((
      SELECT jsonb_agg(budget_savings.budget_usage(h, b) ORDER BY b.period_start DESC, b.title)
      FROM budget_savings.budgets b JOIN account_platform.resources r ON r.id=b.id
      WHERE r.deleted_at IS NULL AND app_internal.can_read_resource(h, b.id)
        AND (b.trip_id IS NULL OR app_internal.can_read_resource(h,b.trip_id))
        AND (b.space_id IS NULL OR app_internal.can_read_resource(h,b.space_id))
        AND (b.category_id IS NULL OR EXISTS(SELECT FROM budget_savings.categories cat
          WHERE cat.id=b.category_id AND (cat.is_builtin OR cat.owner_id=actor)))
    ), '[]');
  ELSIF v = 'recurring' THEN
    RETURN coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', rr.id, 'version',r.version,'owner',r.owner_id=actor,'title', rr.title,
        'amount', round(rr.amount, budget_savings.currency_scale(rr.currency))::text,
        'currency', rr.currency, 'cadence', rr.cadence, 'intervalCount', rr.interval_count,
        'shared',jsonb_array_length(rr.template->'participants')>1, 'anchorDate', rr.anchor_date, 'dayOfMonth', rr.day_of_month, 'timezone', rr.timezone,
        'status', rr.status,
        'candidates', coalesce((
          SELECT jsonb_agg(jsonb_build_object(
            'id', c.id, 'periodKey', c.period_key, 'dueDate', c.due_date,
            'amount', round(c.amount, budget_savings.currency_scale(c.currency))::text,
            'currency', c.currency, 'status', c.status,
            'shared',jsonb_array_length(c.template->'participants')>1,
            'expenseStatus',(SELECT e.status FROM budget_savings.expenses e WHERE e.id=c.expense_id
               AND app_internal.can_read_resource(h,e.id)), 'expenseId', CASE WHEN app_internal.can_read_resource(h,c.expense_id) THEN c.expense_id END
          ) ORDER BY c.due_date DESC)
          FROM budget_savings.recurring_candidates c WHERE c.rule_id=rr.id
        ), '[]')
      ) ORDER BY rr.updated_at DESC)
      FROM budget_savings.recurring_rules rr JOIN account_platform.resources r ON r.id=rr.id
      WHERE r.deleted_at IS NULL AND app_internal.can_read_resource(h, rr.id)
    ), '[]');
  ELSIF v = 'fx' THEN
    RETURN coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', f.id, 'baseCurrency', f.base_currency, 'quoteCurrency', f.quote_currency,
        'rate', f.rate::text, 'effectiveDate', f.effective_date,
        'sourceLabel', f.source_label, 'method', f.method, 'confirmedAt', f.confirmed_at
      ) ORDER BY f.effective_date DESC, f.confirmed_at DESC)
      FROM budget_savings.fx_snapshots f
      WHERE f.owner_id=actor OR f.confirmed_by=actor
    ), '[]');
  ELSIF v = 'multi_currency_summary' THEN
    RETURN budget_savings.multi_currency_summary(h, q->>'targetCurrency');
  END IF;
  RETURN app_internal.read_budget_savings_0360(h, q);
END $$;

-- The sender records actual paid in the debt currency. Only an explicitly agreed,
-- exact conversion into the receiver currency may settle the recorded principal.
CREATE FUNCTION budget_savings.check_fx_confirmation(h text, actor uuid, q jsonb)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  s budget_savings.settlements;
  outstanding numeric;
BEGIN
  SELECT * INTO s FROM budget_savings.settlements WHERE id=(q->>'id')::uuid
    AND receiver_id=actor AND method='cross_currency' FOR UPDATE;
  IF NOT FOUND THEN RETURN; END IF;
  PERFORM 1 FROM account_platform.couple_spaces WHERE id=s.space_id AND state='active' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF q->'acceptFx' IS DISTINCT FROM 'true'::jsonb OR s.fx_rate IS NULL OR
     s.received_currency IS NULL OR s.currency=s.received_currency OR s.received_amount IS NULL OR
     s.fx_fee IS NULL OR s.fx_remainder IS DISTINCT FROM 0 OR s.fx_source IS NULL OR s.fx_effective_date IS NULL OR
     s.amount*s.fx_rate IS DISTINCT FROM s.received_amount+s.fx_fee THEN
    RAISE EXCEPTION 'invalid or incomplete conversion' USING ERRCODE='22023';
  END IF;
  SELECT (entry->>'net')::numeric INTO outstanding
    FROM jsonb_array_elements(budget_savings.compute_balances(h)) entry
    WHERE entry->>'currency'=s.currency;
  IF outstanding IS NULL OR outstanding<s.amount THEN
    RAISE EXCEPTION 'invalid outstanding' USING ERRCODE='22023';
  END IF;
END $$;

ALTER FUNCTION app_internal.write_budget_savings(text, uuid, jsonb) RENAME TO write_budget_savings_0360;
CREATE FUNCTION app_internal.write_budget_savings(h text, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  target uuid;
  prior app_internal.command_receipts;
  fingerprint text := encode(sha256(convert_to(q::text,'UTF8')),'hex');
  op text := q->>'op';
BEGIN

  IF op IS NOT NULL AND op NOT LIKE 'budget.%' AND op NOT LIKE 'recurring.%' AND op <> 'fx.save' AND op NOT IN ('settlement.create_cross_currency','settlement.confirm') THEN
    RETURN app_internal.write_budget_savings_0360(h, cmd, q);
  END IF;
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF cmd IS NULL OR q IS NULL OR op IS NULL OR octet_length(q::text)>64000 THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('money:'||actor::text||cmd::text,0));
  PERFORM 1 FROM account_platform.accounts WHERE id=actor AND state='active' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM account_platform.sessions WHERE account_id=actor AND token_hash=h
    AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M07' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'different command' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF op='settlement.confirm' THEN
    PERFORM budget_savings.check_fx_confirmation(h,actor,q);
    RETURN app_internal.write_budget_savings_0360(h,cmd,q);
  END IF;
  target := budget_savings.change_planning(h, actor, cmd, q);
  IF app_internal.session_actor(h) IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES (actor, cmd, 'M07', op, fingerprint, target);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M07', op,
      coalesce(
        (SELECT r.id FROM account_platform.resources r WHERE r.id=target),
        (SELECT c.rule_id FROM budget_savings.recurring_candidates c WHERE c.id=target),
        (SELECT st.space_id FROM budget_savings.settlements st WHERE st.id=target),
        actor
      ));
  RETURN target;
EXCEPTION
  WHEN data_exception OR check_violation OR not_null_violation THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA budget_savings FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_budget_savings(text,jsonb),
  app_internal.write_budget_savings(text,uuid,jsonb),
  app_internal.read_budget_savings_0360(text,jsonb),
  app_internal.write_budget_savings_0360(text,uuid,jsonb) FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.read_budget_savings_0360(text,jsonb),
      app_internal.write_budget_savings_0360(text,uuid,jsonb) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.read_budget_savings(text,jsonb),
      app_internal.write_budget_savings(text,uuid,jsonb) TO ourspace_runtime;
  END IF;
END $$;
