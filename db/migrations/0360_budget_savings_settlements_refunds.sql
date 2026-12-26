-- M07 D10–13, D29 / P0-M07-04, P0-M07-05 / DEC-03.A1–A3, DEC-04.A1,A2,A4,A5 / OP-03 fail-closed.
CREATE TABLE budget_savings.settlements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  sender_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  receiver_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  amount numeric NOT NULL CHECK (amount > 0),
  currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  settled_on date NOT NULL,
  method text NOT NULL DEFAULT 'transfer' CHECK (length(btrim(method)) BETWEEN 1 AND 60),
  note text NOT NULL DEFAULT '' CHECK (length(note) <= 1000),
  expense_id uuid REFERENCES budget_savings.expenses(id),
  space_id uuid REFERENCES account_platform.couple_spaces(id),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','confirmed','rejected','disputed','cancelled','reversed')),
  reverses_settlement_id uuid REFERENCES budget_savings.settlements(id),
  correction_reason text NOT NULL DEFAULT '' CHECK (length(correction_reason) <= 500),
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  decided_at timestamptz,
  decided_by uuid REFERENCES account_platform.accounts(id),
  -- Cross-currency fields (used in 10.04, DEC-04.A3)
  received_amount numeric CHECK (received_amount IS NULL OR received_amount > 0),
  received_currency text CHECK (received_currency IS NULL OR received_currency ~ '^[A-Z]{3}$'),
  fx_rate numeric CHECK (fx_rate IS NULL OR fx_rate > 0),
  fx_fee numeric CHECK (fx_fee IS NULL OR fx_fee >= 0),
  fx_remainder numeric,
  fx_source text,
  fx_effective_date date,
  CHECK (sender_id <> receiver_id),
  CHECK ((status = 'pending') = (decided_at IS NULL))
);
CREATE INDEX settlements_by_parties ON budget_savings.settlements(sender_id, receiver_id, currency, status);
CREATE INDEX settlements_by_expense ON budget_savings.settlements(expense_id);

CREATE TABLE budget_savings.expense_refunds (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  expense_id uuid NOT NULL REFERENCES budget_savings.expenses(id),
  requested_by uuid NOT NULL REFERENCES account_platform.accounts(id),
  refunded_to uuid NOT NULL REFERENCES account_platform.accounts(id),
  amount numeric NOT NULL CHECK (amount > 0),
  currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  refunded_on date NOT NULL,
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 500),
  allocations jsonb NOT NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','confirmed','rejected','disputed')),
  expense_version bigint NOT NULL CHECK (expense_version > 0),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  decided_at timestamptz,
  CHECK ((status = 'pending') = (decided_at IS NULL))
);
CREATE INDEX expense_refunds_by_expense ON budget_savings.expense_refunds(expense_id, status);

CREATE TABLE budget_savings.expense_adjustments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  expense_id uuid NOT NULL REFERENCES budget_savings.expenses(id),
  requested_by uuid NOT NULL REFERENCES account_platform.accounts(id),
  delta_amount numeric NOT NULL CHECK (delta_amount <> 0),
  currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  adjusted_on date NOT NULL,
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 500),
  before_snapshot jsonb NOT NULL,
  after_snapshot jsonb NOT NULL,
  allocations_delta jsonb NOT NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','confirmed','rejected','disputed')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  decided_at timestamptz,
  CHECK ((status = 'pending') = (decided_at IS NULL))
);
CREATE INDEX expense_adjustments_by_expense ON budget_savings.expense_adjustments(expense_id, status);

CREATE TABLE budget_savings.obligation_approvals (
  kind text NOT NULL CHECK (kind IN ('refund','adjustment')),
  target_id uuid NOT NULL,
  account_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  decision text NOT NULL DEFAULT 'pending' CHECK (decision IN ('pending','approved','rejected','disputed')),
  reason text NOT NULL DEFAULT '' CHECK (length(reason) <= 500),
  decided_at timestamptz,
  PRIMARY KEY (kind, target_id, account_id)
);

DO $rls$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['settlements','expense_refunds','expense_adjustments','obligation_approvals'] LOOP
    EXECUTE format('ALTER TABLE budget_savings.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE budget_savings.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON budget_savings.%I FROM PUBLIC', t);
  END LOOP;
END $rls$;

-- DEC-03.A1..A3 & OP-03 fail-closed lifecycle gate.
CREATE FUNCTION budget_savings.check_space_policy(
  p_space_id uuid,
  p_allow_legacy boolean
)
RETURNS void LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  cs account_platform.couple_spaces;
  disc account_platform.space_disconnects;
BEGIN
  IF p_space_id IS NULL THEN RETURN; END IF;
  SELECT * INTO cs FROM account_platform.couple_spaces WHERE id=p_space_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF cs.state = 'active' THEN RETURN; END IF;
  IF cs.state = 'closed' THEN
    RAISE EXCEPTION 'policy_blocked: OP-03 closed space' USING ERRCODE='42501';
  END IF;
  -- disconnecting or frozen: DEC-03.A1 allows 30-day legacy reconciliation only.
  SELECT * INTO disc FROM account_platform.space_disconnects
    WHERE space_id=p_space_id ORDER BY initiated_at DESC LIMIT 1;
  IF disc.initiated_at IS NULL OR clock_timestamp() > disc.initiated_at + interval '30 days' THEN
    RAISE EXCEPTION 'policy_blocked: OP-03 grace window expired' USING ERRCODE='42501';
  END IF;
  IF NOT p_allow_legacy THEN
    RAISE EXCEPTION 'space frozen' USING ERRCODE='42501';
  END IF;
END $$;

-- Exact net expense = original + confirmed adjustments - confirmed refunds (BR-M07-32).
CREATE FUNCTION budget_savings.expense_net_amount(p_expense_id uuid)
RETURNS numeric LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT e.amount
    + coalesce((SELECT sum(a.delta_amount) FROM budget_savings.expense_adjustments a
                WHERE a.expense_id=e.id AND a.status='confirmed'), 0)
    - coalesce((SELECT sum(r.amount) FROM budget_savings.expense_refunds r
                WHERE r.expense_id=e.id AND r.status='confirmed'), 0)
  FROM budget_savings.expenses e WHERE e.id=p_expense_id
$$;

-- Refund status kept separate from expense status (D09).
CREATE FUNCTION budget_savings.expense_refund_status(p_expense_id uuid)
RETURNS text LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT CASE
    WHEN coalesce(ref.total, 0) = 0 THEN 'none'
    WHEN ref.total >= e.amount + coalesce(adj.total, 0) THEN 'full'
    ELSE 'partial'
  END
  FROM budget_savings.expenses e
  LEFT JOIN (
    SELECT expense_id, sum(amount) AS total FROM budget_savings.expense_refunds
    WHERE expense_id=p_expense_id AND status='confirmed' GROUP BY expense_id
  ) ref ON ref.expense_id=e.id
  LEFT JOIN (
    SELECT expense_id, sum(delta_amount) AS total FROM budget_savings.expense_adjustments
    WHERE expense_id=p_expense_id AND status='confirmed' GROUP BY expense_id
  ) adj ON adj.expense_id=e.id
  WHERE e.id=p_expense_id
$$;

-- Exact ACL-safe Shared Balances per currency (GS-03, GS-04, GS-05, GS-11).
-- Always keeps itemized obligation lines AND computes net per currency separately.
CREATE FUNCTION budget_savings.compute_balances(h text)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  partner uuid;
  curr text;
  currencies jsonb := '[]'::jsonb;
  lines jsonb;
  confirmed_in numeric;
  confirmed_out numeric;
  pending_in numeric;
  pending_out numeric;
  obligations_in numeric;
  obligations_out numeric;
  net_val numeric;
  scale integer;
  e_rec record;
  a_paid numeric;
  b_paid numeric;
  a_alloc numeric;
  b_alloc numeric;
  excess_a numeric;
BEGIN
  SELECT pm.account_id INTO partner
    FROM account_platform.couple_memberships am
    JOIN account_platform.couple_spaces cs ON cs.id=am.space_id
    JOIN account_platform.couple_memberships pm ON pm.space_id=cs.id AND pm.account_id<>actor
    WHERE am.account_id=actor
    ORDER BY (cs.state='active') DESC, cs.created_at DESC
    LIMIT 1;
  IF partner IS NULL THEN RETURN '[]'::jsonb; END IF;

  FOR curr IN
    SELECT DISTINCT c FROM (
      SELECT e.currency AS c FROM budget_savings.expenses e
        JOIN account_platform.resources r ON r.id=e.id
        WHERE r.deleted_at IS NULL AND e.status='confirmed' AND app_internal.can_read_resource(h, e.id)
          AND (EXISTS (SELECT 1 FROM budget_savings.expense_allocations al WHERE al.expense_id=e.id AND al.account_id=partner)
               OR EXISTS (SELECT 1 FROM budget_savings.expense_payments p WHERE p.expense_id=e.id AND p.payer_id=partner))
      UNION
      SELECT s.currency FROM budget_savings.settlements s
        WHERE (s.sender_id=actor AND s.receiver_id=partner) OR (s.sender_id=partner AND s.receiver_id=actor)
    ) q ORDER BY c
  LOOP
    scale := budget_savings.currency_scale(curr);
    lines := '[]'::jsonb;
    obligations_in := 0;
    obligations_out := 0;

    FOR e_rec IN
      SELECT e.id, e.title, e.spent_on, e.amount
      FROM budget_savings.expenses e
      JOIN account_platform.resources r ON r.id=e.id
      WHERE r.deleted_at IS NULL AND e.status='confirmed' AND e.currency=curr
        AND app_internal.can_read_resource(h, e.id)
        AND (EXISTS (SELECT 1 FROM budget_savings.expense_allocations al WHERE al.expense_id=e.id AND al.account_id=partner)
             OR EXISTS (SELECT 1 FROM budget_savings.expense_payments p WHERE p.expense_id=e.id AND p.payer_id=partner))
      ORDER BY e.spent_on, e.id
    LOOP
      SELECT coalesce(sum(p.amount), 0) INTO a_paid FROM budget_savings.expense_payments p
        WHERE p.expense_id=e_rec.id AND p.payer_id=actor;
      SELECT coalesce(sum(p.amount), 0) INTO b_paid FROM budget_savings.expense_payments p
        WHERE p.expense_id=e_rec.id AND p.payer_id=partner;
      SELECT coalesce(sum(al.amount), 0) INTO a_alloc FROM budget_savings.expense_allocations al
        WHERE al.expense_id=e_rec.id AND al.account_id=actor;
      SELECT coalesce(sum(al.amount), 0) INTO b_alloc FROM budget_savings.expense_allocations al
        WHERE al.expense_id=e_rec.id AND al.account_id=partner;

      -- Apply confirmed adjustments (DEC-04.A1).
      a_alloc := a_alloc + coalesce((
        SELECT sum((d->>'amount')::numeric)
        FROM budget_savings.expense_adjustments adj, jsonb_array_elements(adj.allocations_delta) d
        WHERE adj.expense_id=e_rec.id AND adj.status='confirmed' AND (d->>'accountId')::uuid=actor
      ), 0);
      b_alloc := b_alloc + coalesce((
        SELECT sum((d->>'amount')::numeric)
        FROM budget_savings.expense_adjustments adj, jsonb_array_elements(adj.allocations_delta) d
        WHERE adj.expense_id=e_rec.id AND adj.status='confirmed' AND (d->>'accountId')::uuid=partner
      ), 0);
      -- Apply confirmed refunds (GS-05, DEC-04.A2).
      a_paid := a_paid - coalesce((
        SELECT sum(rf.amount) FROM budget_savings.expense_refunds rf
        WHERE rf.expense_id=e_rec.id AND rf.status='confirmed' AND rf.refunded_to=actor
      ), 0);
      b_paid := b_paid - coalesce((
        SELECT sum(rf.amount) FROM budget_savings.expense_refunds rf
        WHERE rf.expense_id=e_rec.id AND rf.status='confirmed' AND rf.refunded_to=partner
      ), 0);
      a_alloc := a_alloc - coalesce((
        SELECT sum((d->>'amount')::numeric)
        FROM budget_savings.expense_refunds rf, jsonb_array_elements(rf.allocations) d
        WHERE rf.expense_id=e_rec.id AND rf.status='confirmed' AND (d->>'accountId')::uuid=actor
      ), 0);
      b_alloc := b_alloc - coalesce((
        SELECT sum((d->>'amount')::numeric)
        FROM budget_savings.expense_refunds rf, jsonb_array_elements(rf.allocations) d
        WHERE rf.expense_id=e_rec.id AND rf.status='confirmed' AND (d->>'accountId')::uuid=partner
      ), 0);

      excess_a := a_paid - a_alloc;
      IF excess_a > 0 THEN
        obligations_in := obligations_in + excess_a;
        lines := lines || jsonb_build_object(
          'expenseId', e_rec.id, 'title', e_rec.title, 'spentOn', e_rec.spent_on,
          'direction', 'partner_owes_me', 'amount', round(excess_a, scale)::text,
          'netExpense', round(budget_savings.expense_net_amount(e_rec.id), scale)::text
        );
      ELSIF excess_a < 0 THEN
        obligations_out := obligations_out + (-excess_a);
        lines := lines || jsonb_build_object(
          'expenseId', e_rec.id, 'title', e_rec.title, 'spentOn', e_rec.spent_on,
          'direction', 'i_owe_partner', 'amount', round(-excess_a, scale)::text,
          'netExpense', round(budget_savings.expense_net_amount(e_rec.id), scale)::text
        );
      END IF;
    END LOOP;

    SELECT coalesce(sum(s.amount), 0) INTO confirmed_in FROM budget_savings.settlements s
      WHERE s.currency=curr AND s.status='confirmed' AND s.sender_id=partner AND s.receiver_id=actor;
    SELECT coalesce(sum(s.amount), 0) INTO confirmed_out FROM budget_savings.settlements s
      WHERE s.currency=curr AND s.status='confirmed' AND s.sender_id=actor AND s.receiver_id=partner;
    SELECT coalesce(sum(s.amount), 0) INTO pending_in FROM budget_savings.settlements s
      WHERE s.currency=curr AND s.status='pending' AND s.sender_id=partner AND s.receiver_id=actor;
    SELECT coalesce(sum(s.amount), 0) INTO pending_out FROM budget_savings.settlements s
      WHERE s.currency=curr AND s.status='pending' AND s.sender_id=actor AND s.receiver_id=partner;

    -- Positive => partner owes actor; Negative => actor owes partner.
    net_val := (obligations_in - obligations_out) - (confirmed_in - confirmed_out);

    currencies := currencies || jsonb_build_object(
      'currency', curr,
      'obligationsIn', round(obligations_in, scale)::text,
      'obligationsOut', round(obligations_out, scale)::text,
      'settlementsConfirmedIn', round(confirmed_in, scale)::text,
      'settlementsConfirmedOut', round(confirmed_out, scale)::text,
      'settlementsPendingIn', round(pending_in, scale)::text,
      'settlementsPendingOut', round(pending_out, scale)::text,
      'net', round(net_val, scale)::text,
      'direction', CASE WHEN net_val > 0 THEN 'partner_owes_me' WHEN net_val < 0 THEN 'i_owe_partner' ELSE 'settled' END,
      'lines', lines
    );
  END LOOP;
  RETURN currencies;
END $$;

CREATE FUNCTION budget_savings.change_settlement(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text := q->>'op';
  st_id uuid := (q->>'id')::uuid;
  s budget_savings.settlements;
  orig budget_savings.settlements;
  receiver uuid;
  amt numeric;
  curr text;
  dt date;
  exp_ref uuid := nullif(q->>'expenseId','')::uuid;
  sp_id uuid;
  p_reason text := btrim(coalesce(q->>'reason',''));
  is_legacy boolean := false;
BEGIN
  IF op = 'settlement.create' THEN
    receiver := (q->>'receiverId')::uuid;
    curr := q->>'currency';
    amt := budget_savings.amount(q->'amount', curr);
    dt := coalesce((q->>'settledOn')::date, current_date);
    IF receiver IS NULL OR receiver = actor OR amt <= 0 THEN
      RAISE EXCEPTION 'invalid settlement' USING ERRCODE='22023';
    END IF;
    SELECT cs.id INTO sp_id FROM account_platform.couple_memberships am
      JOIN account_platform.couple_spaces cs ON cs.id=am.space_id
      JOIN account_platform.couple_memberships pm ON pm.space_id=cs.id AND pm.account_id=receiver
      WHERE am.account_id=actor
      ORDER BY (cs.state='active') DESC, cs.created_at DESC LIMIT 1;
    IF sp_id IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF exp_ref IS NOT NULL THEN
      SELECT (e.status='confirmed' AND e.confirmed_at IS NOT NULL) INTO is_legacy
        FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id=e.id
        WHERE e.id=exp_ref AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, exp_ref);
      IF NOT coalesce(is_legacy, false) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
      END IF;
    END IF;
    -- DEC-03.A1: During frozen/disconnecting (<=30d), allow ONLY legacy confirmed debt settlement.
    PERFORM budget_savings.check_space_policy(sp_id, is_legacy);
    st_id := gen_random_uuid();
    INSERT INTO budget_savings.settlements(
      id, sender_id, receiver_id, amount, currency, settled_on, method, note, expense_id, space_id, status
    ) VALUES (
      st_id, actor, receiver, amt, curr, dt,
      coalesce(nullif(btrim(coalesce(q->>'method','')),''),'transfer'),
      coalesce(q->>'note',''), exp_ref, sp_id, 'pending'
    );
    RETURN st_id;
  END IF;

  SELECT * INTO s FROM budget_savings.settlements WHERE id=st_id FOR UPDATE;
  IF NOT FOUND OR (s.sender_id<>actor AND s.receiver_id<>actor) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  IF s.version IS DISTINCT FROM (q->>'version')::bigint THEN
    RAISE EXCEPTION 'stale version' USING ERRCODE='40001';
  END IF;
  PERFORM budget_savings.check_space_policy(s.space_id, true);

  IF op = 'settlement.confirm' THEN
    -- D11 / AC-M07-25 / AC-M07-75: ONLY receiver may confirm received!
    IF actor <> s.receiver_id OR s.status <> 'pending' THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    -- Cross-currency settlement guard (DEC-04.A3, AC-M07-65).
    IF s.received_currency IS NOT NULL AND s.received_currency <> s.currency AND (s.fx_rate IS NULL OR s.received_amount IS NULL) THEN
      RAISE EXCEPTION 'fx rate required' USING ERRCODE='22023';
    END IF;
    UPDATE budget_savings.settlements SET status='confirmed', decided_at=clock_timestamp(), decided_by=actor, version=version+1
      WHERE id=st_id;
  ELSIF op IN ('settlement.reject','settlement.dispute') THEN
    IF actor <> s.receiver_id OR s.status NOT IN ('pending','disputed') THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    UPDATE budget_savings.settlements SET
      status = CASE WHEN op='settlement.reject' THEN 'rejected' ELSE 'disputed' END,
      correction_reason = p_reason, decided_at = clock_timestamp(), decided_by = actor, version = version + 1
      WHERE id=st_id;
  ELSIF op = 'settlement.cancel' THEN
    IF actor <> s.sender_id OR s.status <> 'pending' THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    UPDATE budget_savings.settlements SET status='cancelled', correction_reason=p_reason, decided_at=clock_timestamp(), decided_by=actor, version=version+1
      WHERE id=st_id;
  ELSIF op = 'settlement.reverse' THEN
    -- D12 / AC-M07-27: Reversal keeps confirmed row intact in history and marks reversed via audit reason.
    IF s.status <> 'confirmed' OR p_reason = '' THEN
      RAISE EXCEPTION 'invalid reversal' USING ERRCODE='22023';
    END IF;
    UPDATE budget_savings.settlements SET status='reversed', correction_reason=p_reason, version=version+1
      WHERE id=st_id;
    orig := s;
    INSERT INTO budget_savings.settlements(
      id, sender_id, receiver_id, amount, currency, settled_on, method, note, expense_id, space_id,
      status, reverses_settlement_id, correction_reason, decided_at, decided_by
    ) VALUES (
      gen_random_uuid(), orig.sender_id, orig.receiver_id, orig.amount, orig.currency, current_date,
      orig.method, 'Đảo giao dịch đối soát: ' || p_reason, orig.expense_id, orig.space_id,
      'cancelled', orig.id, p_reason, clock_timestamp(), actor
    );
  ELSE
    RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
  END IF;
  RETURN st_id;
END $$;

CREATE FUNCTION budget_savings.change_refund_or_adjust(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text := q->>'op';
  exp_id uuid := (q->>'expenseId')::uuid;
  p_target_id uuid := (q->>'id')::uuid;
  e budget_savings.expenses;
  r account_platform.resources;
  amt numeric;
  net_amt numeric;
  sum_alloc numeric := 0;
  item jsonb;
  allocs jsonb;
  refunded_to uuid;
  p_reason text := btrim(coalesce(q->>'reason',''));
  dt date := coalesce((q->>'date')::date, current_date);
  other_pending integer;
  rf budget_savings.expense_refunds;
  adj budget_savings.expense_adjustments;
  has_settled boolean;
  sp_id uuid;
BEGIN
  IF op = 'expense.void' THEN
    exp_id := (q->>'id')::uuid;
    SELECT * INTO r FROM account_platform.resources WHERE id=exp_id AND module='M07' AND kind='expense' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR r.owner_id <> actor THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF r.version IS DISTINCT FROM (q->>'version')::bigint THEN RAISE EXCEPTION 'stale version' USING ERRCODE='40001'; END IF;
    SELECT * INTO STRICT e FROM budget_savings.expenses WHERE id=exp_id FOR UPDATE;
    -- AC-M07-78: Cannot void/erase an expense with confirmed settlements!
    SELECT EXISTS (SELECT 1 FROM budget_savings.settlements WHERE expense_id=exp_id AND status='confirmed') INTO has_settled;
    IF has_settled THEN RAISE EXCEPTION 'settled debt cannot be voided' USING ERRCODE='40001'; END IF;
    UPDATE budget_savings.expenses SET status='void', updated_at=clock_timestamp() WHERE id=exp_id;
    UPDATE account_platform.resources SET version=version+1 WHERE id=exp_id;
    INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason, before_value, after_value)
      VALUES (cmd, exp_id, actor, op, coalesce(nullif(p_reason,''), op),
        jsonb_build_object('status', e.status, 'amount', e.amount::text),
        jsonb_build_object('status', 'void', 'version', r.version+1));
    RETURN exp_id;
  END IF;

  IF op = 'refund.create' THEN
    SELECT * INTO r FROM account_platform.resources WHERE id=exp_id AND module='M07' AND kind='expense' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR app_internal.can_read_resource(h, exp_id) IS NOT TRUE THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    SELECT * INTO STRICT e FROM budget_savings.expenses WHERE id=exp_id FOR UPDATE;
    IF e.status <> 'confirmed' THEN RAISE EXCEPTION 'expense not confirmed' USING ERRCODE='22023'; END IF;
    IF p_reason = '' THEN RAISE EXCEPTION 'reason required' USING ERRCODE='22023'; END IF;
    amt := budget_savings.amount(q->'amount', e.currency);
    net_amt := budget_savings.expense_net_amount(exp_id);
    IF amt <= 0 OR amt > net_amt THEN RAISE EXCEPTION 'refund exceeds refundable amount' USING ERRCODE='22023'; END IF;
    refunded_to := coalesce((q->>'refundedTo')::uuid, actor);
    allocs := q->'allocations';
    IF jsonb_typeof(allocs) IS DISTINCT FROM 'array' OR jsonb_array_length(allocs) = 0 THEN
      RAISE EXCEPTION 'refund allocations required' USING ERRCODE='22023';
    END IF;
    FOR item IN SELECT * FROM jsonb_array_elements(allocs) LOOP
      sum_alloc := sum_alloc + budget_savings.amount(item->'amount', e.currency);
    END LOOP;
    IF sum_alloc <> amt THEN RAISE EXCEPTION 'refund allocation mismatch' USING ERRCODE='22023'; END IF;

    p_target_id := gen_random_uuid();
    INSERT INTO budget_savings.expense_refunds(
      id, expense_id, requested_by, refunded_to, amount, currency, refunded_on, reason, allocations, status, expense_version
    ) VALUES (p_target_id, exp_id, actor, refunded_to, amt, e.currency, dt, p_reason, allocs, 'pending', r.version);
    INSERT INTO budget_savings.obligation_approvals(kind, target_id, account_id, decision, decided_at)
    SELECT 'refund', p_target_id, (d->>'accountId')::uuid,
      CASE WHEN (d->>'accountId')::uuid=actor THEN 'approved' ELSE 'pending' END,
      CASE WHEN (d->>'accountId')::uuid=actor THEN clock_timestamp() ELSE NULL END
    FROM jsonb_array_elements(allocs) d;
    SELECT count(*) INTO other_pending FROM budget_savings.obligation_approvals oa
      WHERE oa.kind='refund' AND oa.target_id=p_target_id AND oa.decision<>'approved';
    IF other_pending = 0 THEN
      UPDATE budget_savings.expense_refunds SET status='confirmed', decided_at=clock_timestamp() WHERE id=p_target_id;
    END IF;
    INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason, before_value, after_value)
      VALUES (cmd, exp_id, actor, op, p_reason,
        jsonb_build_object('netAmount', net_amt::text),
        jsonb_build_object('refundId', p_target_id, 'refundAmount', amt::text, 'refundedOn', dt,
          'status', CASE WHEN other_pending=0 THEN 'confirmed' ELSE 'pending' END));
    RETURN p_target_id;
  END IF;

  IF op IN ('refund.approve','refund.reject') THEN
    SELECT * INTO rf FROM budget_savings.expense_refunds WHERE id=p_target_id AND status='pending' FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    UPDATE budget_savings.obligation_approvals oa SET
      decision = CASE WHEN op='refund.approve' THEN 'approved' ELSE 'rejected' END,
      reason = p_reason, decided_at = clock_timestamp()
      WHERE oa.kind='refund' AND oa.target_id=p_target_id AND oa.account_id=actor AND oa.decision='pending';
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF op = 'refund.reject' THEN
      UPDATE budget_savings.expense_refunds SET status='rejected', decided_at=clock_timestamp() WHERE id=p_target_id;
    ELSE
      SELECT count(*) INTO other_pending FROM budget_savings.obligation_approvals oa
        WHERE oa.kind='refund' AND oa.target_id=p_target_id AND oa.decision<>'approved';
      IF other_pending = 0 THEN
        UPDATE budget_savings.expense_refunds SET status='confirmed', decided_at=clock_timestamp() WHERE id=p_target_id;
      END IF;
    END IF;
    INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason, before_value, after_value)
      VALUES (cmd, rf.expense_id, actor, op, coalesce(nullif(p_reason,''), op),
        jsonb_build_object('refundId', p_target_id, 'status', 'pending'),
        jsonb_build_object('refundId', p_target_id, 'status', (SELECT status FROM budget_savings.expense_refunds WHERE id=p_target_id)));
    RETURN p_target_id;
  END IF;

  IF op = 'adjustment.create' THEN
    SELECT * INTO r FROM account_platform.resources WHERE id=exp_id AND module='M07' AND kind='expense' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR app_internal.can_read_resource(h, exp_id) IS NOT TRUE THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    SELECT * INTO STRICT e FROM budget_savings.expenses WHERE id=exp_id FOR UPDATE;
    IF e.status <> 'confirmed' THEN RAISE EXCEPTION 'expense not confirmed' USING ERRCODE='22023'; END IF;
    IF p_reason = '' THEN RAISE EXCEPTION 'reason required' USING ERRCODE='22023'; END IF;
    amt := budget_savings.amount(q->'deltaAmount', e.currency);
    net_amt := budget_savings.expense_net_amount(exp_id);
    IF amt = 0 OR net_amt + amt <= 0 THEN RAISE EXCEPTION 'invalid adjustment delta' USING ERRCODE='22023'; END IF;
    allocs := q->'allocationsDelta';
    IF jsonb_typeof(allocs) IS DISTINCT FROM 'array' OR jsonb_array_length(allocs) = 0 THEN
      RAISE EXCEPTION 'adjustment allocations required' USING ERRCODE='22023';
    END IF;
    FOR item IN SELECT * FROM jsonb_array_elements(allocs) LOOP
      sum_alloc := sum_alloc + budget_savings.amount(item->'amount', e.currency);
    END LOOP;
    IF sum_alloc <> amt THEN RAISE EXCEPTION 'adjustment allocation mismatch' USING ERRCODE='22023'; END IF;

    p_target_id := gen_random_uuid();
    INSERT INTO budget_savings.expense_adjustments(
      id, expense_id, requested_by, delta_amount, currency, adjusted_on, reason,
      before_snapshot, after_snapshot, allocations_delta, status
    ) VALUES (
      p_target_id, exp_id, actor, amt, e.currency, dt, p_reason,
      jsonb_build_object('netAmount', net_amt::text),
      jsonb_build_object('netAmount', (net_amt + amt)::text),
      allocs, 'pending'
    );
    INSERT INTO budget_savings.obligation_approvals(kind, target_id, account_id, decision, decided_at)
    SELECT 'adjustment', p_target_id, (d->>'accountId')::uuid,
      CASE WHEN (d->>'accountId')::uuid=actor THEN 'approved' ELSE 'pending' END,
      CASE WHEN (d->>'accountId')::uuid=actor THEN clock_timestamp() ELSE NULL END
    FROM jsonb_array_elements(allocs) d;
    SELECT count(*) INTO other_pending FROM budget_savings.obligation_approvals oa
      WHERE oa.kind='adjustment' AND oa.target_id=p_target_id AND oa.decision<>'approved';
    IF other_pending = 0 THEN
      UPDATE budget_savings.expense_adjustments SET status='confirmed', decided_at=clock_timestamp() WHERE id=p_target_id;
    END IF;
    INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason, before_value, after_value)
      VALUES (cmd, exp_id, actor, op, p_reason,
        jsonb_build_object('netAmount', net_amt::text),
        jsonb_build_object('adjustmentId', p_target_id, 'delta', amt::text, 'adjustedOn', dt));
    RETURN p_target_id;
  END IF;

  IF op IN ('adjustment.approve','adjustment.reject') THEN
    SELECT * INTO adj FROM budget_savings.expense_adjustments WHERE id=p_target_id AND status='pending' FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    UPDATE budget_savings.obligation_approvals oa SET
      decision = CASE WHEN op='adjustment.approve' THEN 'approved' ELSE 'rejected' END,
      reason = p_reason, decided_at = clock_timestamp()
      WHERE oa.kind='adjustment' AND oa.target_id=p_target_id AND oa.account_id=actor AND oa.decision='pending';
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF op = 'adjustment.reject' THEN
      UPDATE budget_savings.expense_adjustments SET status='rejected', decided_at=clock_timestamp() WHERE id=p_target_id;
    ELSE
      SELECT count(*) INTO other_pending FROM budget_savings.obligation_approvals oa
        WHERE oa.kind='adjustment' AND oa.target_id=p_target_id AND oa.decision<>'approved';
      IF other_pending = 0 THEN
        UPDATE budget_savings.expense_adjustments SET status='confirmed', decided_at=clock_timestamp() WHERE id=p_target_id;
      END IF;
    END IF;
    RETURN p_target_id;
  END IF;

  RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
END $$;

ALTER FUNCTION app_internal.read_budget_savings(text, jsonb) RENAME TO read_budget_savings_0359;
CREATE FUNCTION app_internal.read_budget_savings(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  v text := q->>'view';
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF v = 'balances' THEN
    RETURN budget_savings.compute_balances(h);
  ELSIF v = 'settlements' THEN
    RETURN coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', s.id, 'senderMine', s.sender_id=actor, 'receiverMine', s.receiver_id=actor,
        'senderId', s.sender_id, 'receiverId', s.receiver_id,
        'amount', round(s.amount, budget_savings.currency_scale(s.currency))::text,
        'currency', s.currency, 'settledOn', s.settled_on, 'method', s.method,
        'note', s.note, 'status', s.status, 'version', s.version,
        'expenseId', CASE WHEN s.expense_id IS NOT NULL AND app_internal.can_read_resource(h, s.expense_id) THEN s.expense_id END,
        'reversesSettlementId', s.reverses_settlement_id,
        'correctionReason', s.correction_reason,
        'duplicateWarning', EXISTS (
          SELECT 1 FROM budget_savings.settlements o
          WHERE o.id<>s.id AND o.status<>'cancelled' AND o.sender_id=s.sender_id
            AND o.receiver_id=s.receiver_id AND o.amount=s.amount
            AND o.currency=s.currency AND o.settled_on=s.settled_on
        ),
        'createdAt', s.created_at, 'decidedAt', s.decided_at,
        'receivedAmount', CASE WHEN s.received_amount IS NOT NULL THEN round(s.received_amount, budget_savings.currency_scale(coalesce(s.received_currency,s.currency)))::text END,
        'receivedCurrency', s.received_currency,
        'fxRate', s.fx_rate::text, 'fxFee', s.fx_fee::text, 'fxRemainder', s.fx_remainder::text
      ) ORDER BY s.created_at DESC, s.id DESC)
      FROM budget_savings.settlements s
      WHERE s.sender_id=actor OR s.receiver_id=actor
    ), '[]');
  ELSIF v = 'refunds' THEN
    RETURN coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', rf.id, 'expenseId', rf.expense_id,
        'amount', round(rf.amount, budget_savings.currency_scale(rf.currency))::text,
        'currency', rf.currency, 'refundedOn', rf.refunded_on, 'reason', rf.reason,
        'status', rf.status, 'refundedToMine', rf.refunded_to=actor,
        'myPendingApproval', EXISTS (SELECT 1 FROM budget_savings.obligation_approvals oa
          WHERE oa.kind='refund' AND oa.target_id=rf.id AND oa.account_id=actor AND oa.decision='pending')
      ) ORDER BY rf.created_at DESC)
      FROM budget_savings.expense_refunds rf
      WHERE app_internal.can_read_resource(h, rf.expense_id)
    ), '[]');
  ELSIF v = 'adjustments' THEN
    RETURN coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', adj.id, 'expenseId', adj.expense_id,
        'deltaAmount', round(adj.delta_amount, budget_savings.currency_scale(adj.currency))::text,
        'currency', adj.currency, 'adjustedOn', adj.adjusted_on, 'reason', adj.reason,
        'status', adj.status,
        'before', adj.before_snapshot, 'after', adj.after_snapshot,
        'myPendingApproval', EXISTS (SELECT 1 FROM budget_savings.obligation_approvals oa
          WHERE oa.kind='adjustment' AND oa.target_id=adj.id AND oa.account_id=actor AND oa.decision='pending')
      ) ORDER BY adj.created_at DESC)
      FROM budget_savings.expense_adjustments adj
      WHERE app_internal.can_read_resource(h, adj.expense_id)
    ), '[]');
  END IF;
  RETURN app_internal.read_budget_savings_0359(h, q);
END $$;

ALTER FUNCTION app_internal.write_budget_savings(text, uuid, jsonb) RENAME TO write_budget_savings_0359;
CREATE FUNCTION app_internal.write_budget_savings(h text, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  target uuid;
  prior app_internal.command_receipts;
  fingerprint text := encode(sha256(convert_to(q::text,'UTF8')),'hex');
  op text := q->>'op';
BEGIN
  IF op IS NOT NULL AND op NOT LIKE 'settlement.%' AND op NOT LIKE 'refund.%' AND op NOT LIKE 'adjustment.%' AND op <> 'expense.void' THEN
    RETURN app_internal.write_budget_savings_0359(h, cmd, q);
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
  IF op LIKE 'settlement.%' THEN
    target := budget_savings.change_settlement(h, actor, cmd, q);
  ELSE
    target := budget_savings.change_refund_or_adjust(h, actor, cmd, q);
  END IF;
  IF app_internal.session_actor(h) IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES (actor, cmd, 'M07', op, fingerprint, target);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M07', op,
      coalesce(
        (SELECT r.id FROM account_platform.resources r WHERE r.id=target),
        nullif(q->>'expenseId','')::uuid,
        (SELECT st.space_id FROM budget_savings.settlements st WHERE st.id=target),
        (SELECT rf.expense_id FROM budget_savings.expense_refunds rf WHERE rf.id=target),
        (SELECT aj.expense_id FROM budget_savings.expense_adjustments aj WHERE aj.id=target),
        target
      ));
  RETURN target;
EXCEPTION
  WHEN data_exception OR check_violation OR not_null_violation THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA budget_savings FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_budget_savings(text,jsonb),
  app_internal.write_budget_savings(text,uuid,jsonb),
  app_internal.read_budget_savings_0359(text,jsonb),
  app_internal.write_budget_savings_0359(text,uuid,jsonb) FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.read_budget_savings_0359(text,jsonb),
      app_internal.write_budget_savings_0359(text,uuid,jsonb) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.read_budget_savings(text,jsonb),
      app_internal.write_budget_savings(text,uuid,jsonb) TO ourspace_runtime;
  END IF;
END $$;

-- Update expense_details so netAmount reflects confirmed adjustments/refunds and refundStatus stays separate (D09, BR-M07-32).
CREATE OR REPLACE FUNCTION budget_savings.expense_details(h text, e budget_savings.expenses)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object(
    'id', e.id,
    'title', e.title,
    'amount', round(e.amount, budget_savings.currency_scale(e.currency))::text,
    'netAmount', round(budget_savings.expense_net_amount(e.id), budget_savings.currency_scale(e.currency))::text,
    'refundStatus', budget_savings.expense_refund_status(e.id),
    'currency', e.currency,
    'spentOn', e.spent_on,
    'status', e.status,
    'notes', e.notes,
    'spaceId', e.space_id,
    'categoryId', e.category_id,
    'categoryLabel', (SELECT c.label FROM budget_savings.categories c WHERE c.id=e.category_id),
    'splitMethod', e.split_method,
    'splitConfig', e.split_config,
    'version', r.version,
    'updatedAt', e.updated_at,
    'confirmedAt', e.confirmed_at,
    'owner', r.owner_id=a.actor,
    'editable', r.owner_id=a.actor OR coalesce(g.role='editor',false),
    'shared', g.id IS NOT NULL,
    'grantId', CASE WHEN r.owner_id=a.actor THEN g.id END,
    'partner', CASE WHEN r.owner_id=a.actor AND g.id IS NULL THEN (
      SELECT jsonb_build_object('recipient',recipient_id,'space',space_id,'name',recipient_name)
      FROM app_internal.resource_sharing_options(h,e.id) WHERE role='editor' LIMIT 1) END,
    'receipt', CASE WHEN e.receipt_media_id IS NULL THEN NULL
      WHEN app_internal.can_read_resource(h, e.receipt_media_id)
        THEN jsonb_build_object('id', e.receipt_media_id, 'accessible', true)
      ELSE jsonb_build_object('accessible', false) END,
    'payments', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'accountId', p.payer_id,
        'mine', p.payer_id=a.actor,
        'amount', round(p.amount, budget_savings.currency_scale(e.currency))::text
      ) ORDER BY (p.payer_id=a.actor) DESC, p.payer_id)
      FROM budget_savings.expense_payments p WHERE p.expense_id=e.id
    ),'[]'),
    'allocations', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'accountId', al.account_id,
        'mine', al.account_id=a.actor,
        'amount', round(al.amount, budget_savings.currency_scale(e.currency))::text,
        'approval', (
          SELECT jsonb_build_object(
            'decision', ap.decision,
            'reason', ap.reason,
            'decidedAt', ap.decided_at,
            'expenseVersion', ap.expense_version
          )
          FROM budget_savings.expense_approvals ap
          WHERE ap.expense_id=e.id AND ap.beneficiary_id=al.account_id AND ap.expense_version=r.version
          LIMIT 1
        )
      ) ORDER BY (al.account_id=a.actor) DESC, al.account_id)
      FROM budget_savings.expense_allocations al WHERE al.expense_id=e.id
    ),'[]'),
    'sources', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'sourceId', s.source_id,
        'kind', s.source_kind,
        'accessible', true
      ) ORDER BY s.source_kind, s.source_id)
      FROM budget_savings.expense_sources s
      WHERE s.expense_id=e.id AND app_internal.can_read_resource(h, s.source_id)
    ),'[]'),
    'unavailableSourceCount', (
      SELECT count(*)::integer FROM budget_savings.expense_sources s
      WHERE s.expense_id=e.id AND NOT app_internal.can_read_resource(h, s.source_id)
    ),
    'duplicateWarning', EXISTS (
      SELECT 1 FROM budget_savings.expenses o
      JOIN account_platform.resources orr ON orr.id=o.id
      WHERE o.id<>e.id AND orr.deleted_at IS NULL AND o.status<>'void'
        AND o.currency=e.currency AND o.amount=e.amount AND o.spent_on=e.spent_on
        AND lower(btrim(o.title))=lower(btrim(e.title))
        AND app_internal.can_read_resource(h, o.id)
    ),
    'myPendingApproval', EXISTS (
      SELECT 1 FROM budget_savings.expense_approvals ap
      WHERE ap.expense_id=e.id AND ap.beneficiary_id=a.actor
        AND ap.expense_version=r.version AND ap.decision='pending'
    ),
    'history', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'commandId', hi.command_id,
        'action', hi.action,
        'at', hi.recorded_at,
        'mine', hi.actor_id=a.actor,
        'reason', hi.reason,
        'before', hi.before_value,
        'after', hi.after_value
      ) ORDER BY hi.recorded_at DESC, hi.command_id DESC)
      FROM budget_savings.history hi WHERE hi.resource_id=e.id
    ),'[]')
  )
  FROM account_platform.resources r
  CROSS JOIN (SELECT app_internal.session_actor(h) actor) a
  LEFT JOIN account_platform.resource_grants g ON g.resource_id=r.id AND g.revoked_at IS NULL
  WHERE r.id=e.id AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, r.id)
$$;
