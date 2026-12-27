-- REV-0080. Keep the original amounts and parties of every superseded
-- version internally. Never publish raw snapshots through a shared projection.
CREATE TABLE budget_savings.expense_revisions (
  expense_id uuid NOT NULL REFERENCES budget_savings.expenses(id),
  version bigint NOT NULL,
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  command_id uuid NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  original jsonb NOT NULL,
  PRIMARY KEY(expense_id,version)
);
ALTER TABLE budget_savings.expense_revisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE budget_savings.expense_revisions FORCE ROW LEVEL SECURITY;
REVOKE ALL ON budget_savings.expense_revisions FROM PUBLIC;

ALTER FUNCTION budget_savings.change_expense(text,uuid,uuid,jsonb) RENAME TO change_expense_0359;
CREATE FUNCTION budget_savings.change_expense(h text,actor uuid,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text := q->>'op';
  target uuid := (q->>'id')::uuid;
  r account_platform.resources;
  e budget_savings.expenses;
  g account_platform.resource_grants;
  party uuid;
  v bigint;
  owner_account uuid := actor;
  current_status text;
BEGIN
  IF op<>'expense.create' THEN
    SELECT * INTO r FROM account_platform.resources
      WHERE id=target AND module='M07' AND kind='expense' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR app_internal.can_read_resource(h,target) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    IF r.version IS DISTINCT FROM (q->>'version')::bigint THEN
      RAISE EXCEPTION 'stale version' USING ERRCODE='40001';
    END IF;
    SELECT * INTO STRICT e FROM budget_savings.expenses WHERE id=target FOR UPDATE;
    SELECT * INTO g FROM account_platform.resource_grants WHERE resource_id=target AND revoked_at IS NULL FOR SHARE;
    owner_account := r.owner_id;
    IF op IN ('expense.approve','expense.reject') THEN
      IF e.status<>'pending' OR g.id IS NULL OR NOT EXISTS (
        SELECT FROM budget_savings.expense_approvals ap
        WHERE ap.expense_id=target AND ap.expense_version=r.version AND ap.beneficiary_id=actor
          AND ap.decision='pending' AND (actor=owner_account OR ap.grant_id=g.id)
      ) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
      PERFORM 1 FROM account_platform.couple_spaces WHERE id=g.space_id AND state='active' FOR SHARE;
      IF NOT FOUND THEN RAISE EXCEPTION 'space frozen' USING ERRCODE='42501'; END IF;
    ELSIF op IN ('expense.edit','expense.submit') THEN
      IF (op='expense.submit' AND e.status<>'draft')
        OR EXISTS(SELECT FROM budget_savings.settlements WHERE expense_id=target)
        OR EXISTS(SELECT FROM budget_savings.expense_refunds WHERE expense_id=target)
        OR EXISTS(SELECT FROM budget_savings.expense_adjustments WHERE expense_id=target)
        OR (e.status='confirmed' AND (actor<>owner_account OR coalesce((q->>'draft')::boolean,false))) THEN
        RAISE EXCEPTION 'conflict: adjustment required' USING ERRCODE='40001';
      END IF;
      IF (q ?| ARRAY['amount','currency','payments','participants','splitMethod','remainderAssignee']
          OR (e.status='draft' AND q->'draft'='false'::jsonb))
        AND (jsonb_typeof(q->'payments') IS DISTINCT FROM 'array'
          OR jsonb_typeof(q->'participants') IS DISTINCT FROM 'array') THEN
        RAISE EXCEPTION 'invalid expense breakdown' USING ERRCODE='22023';
      END IF;
      INSERT INTO budget_savings.expense_revisions(expense_id,version,actor_id,command_id,original)
        VALUES(target,r.version,actor,cmd,jsonb_build_object('expense',to_jsonb(e),
          'payments',(SELECT jsonb_agg(to_jsonb(p)) FROM budget_savings.expense_payments p WHERE p.expense_id=target),
          'allocations',(SELECT jsonb_agg(to_jsonb(a)) FROM budget_savings.expense_allocations a WHERE a.expense_id=target)));
    ELSIF op='expense.source.unlink' AND app_internal.can_read_resource(h,(q->>'sourceId')::uuid) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    ELSIF op='expense.receipt.link' AND e.receipt_media_id IS NOT NULL THEN
      RAISE EXCEPTION 'conflict: remove previous receipt' USING ERRCODE='40001';
    END IF;
  END IF;

  IF op IN ('expense.create','expense.edit','expense.submit') THEN
    FOR party IN SELECT DISTINCT (x->>'accountId')::uuid
      FROM jsonb_array_elements(coalesce(q->'participants','[]') || coalesce(q->'payments','[]')) x
    LOOP
      IF party IS DISTINCT FROM owner_account THEN
        PERFORM 1 FROM account_platform.couple_spaces cs
          JOIN account_platform.couple_memberships a ON a.space_id=cs.id AND a.account_id=owner_account
          JOIN account_platform.couple_memberships b ON b.space_id=cs.id AND b.account_id=party
          WHERE cs.state='active' AND (g.id IS NULL OR g.space_id=cs.id) FOR SHARE OF cs;
        IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
      END IF;
    END LOOP;
  END IF;
  target := budget_savings.change_expense_0359(h,actor,cmd,q);
  SELECT version INTO v FROM account_platform.resources WHERE id=target;
  IF op IN ('expense.create','expense.edit','expense.submit') THEN
    SELECT status INTO current_status FROM budget_savings.expenses WHERE id=target;
    IF current_status<>'draft' THEN
      -- A payer may have no beneficiary allocation. Their payment still needs
      -- their own acknowledgement. An editor cannot approve for the owner.
      INSERT INTO budget_savings.expense_approvals(expense_id,beneficiary_id,expense_version,decision,decided_at,grant_id)
        SELECT target,p.id,v,CASE WHEN p.id=actor THEN 'approved' ELSE 'pending' END,
          CASE WHEN p.id=actor THEN clock_timestamp() END,CASE WHEN p.id=g.grantee_id THEN g.id END
        FROM (SELECT payer_id id FROM budget_savings.expense_payments WHERE expense_id=target
              UNION SELECT account_id FROM budget_savings.expense_allocations WHERE expense_id=target
              UNION SELECT owner_account) p
        ON CONFLICT(expense_id,beneficiary_id,expense_version) DO NOTHING;
      IF EXISTS(SELECT FROM budget_savings.expense_approvals WHERE expense_id=target
          AND expense_version=v AND decision='pending') THEN
        UPDATE budget_savings.expenses SET status='pending',confirmed_at=NULL WHERE id=target;
        UPDATE budget_savings.history SET after_value=after_value||'{"status":"pending"}'
          WHERE command_id=cmd AND actor_id=actor;
      END IF;
    END IF;
  ELSIF op IN ('expense.source.link','expense.source.unlink','expense.receipt.link','expense.receipt.unlink','expense.revoke') THEN
    INSERT INTO budget_savings.expense_approvals(expense_id,beneficiary_id,expense_version,decision,reason,decided_at,grant_id)
      SELECT target,beneficiary_id,v,decision,reason,decided_at,CASE WHEN op<>'expense.revoke' THEN grant_id END
      FROM budget_savings.expense_approvals WHERE expense_id=target AND expense_version=r.version;
  END IF;
  RETURN target;
END $$;

-- REV-0081. Lock the parent before any request/decision and bind each
-- proposal to the reviewed version, grant and confirmed net.
CREATE TABLE budget_savings.change_context (
  change_id uuid PRIMARY KEY,
  expense_id uuid NOT NULL REFERENCES budget_savings.expenses(id),
  version bigint NOT NULL,
  grant_id uuid REFERENCES account_platform.resource_grants(id),
  net_before numeric NOT NULL,
  paid_by uuid REFERENCES account_platform.accounts(id)
);
ALTER TABLE budget_savings.change_context ENABLE ROW LEVEL SECURITY;
ALTER TABLE budget_savings.change_context FORCE ROW LEVEL SECURITY;
REVOKE ALL ON budget_savings.change_context FROM PUBLIC;

ALTER FUNCTION budget_savings.change_refund_or_adjust(text,uuid,uuid,jsonb) RENAME TO change_refund_or_adjust_0360;
CREATE FUNCTION budget_savings.change_refund_or_adjust(h text,actor uuid,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text := q->>'op';
  target uuid := (q->>'id')::uuid;
  parent uuid;
  r account_platform.resources;
  e budget_savings.expenses;
  g account_platform.resource_grants;
  context_row budget_savings.change_context;
  net numeric;
  changes jsonb;
  required_accounts uuid[];
  paid uuid;
  amount_change numeric;
  updated_net numeric;
  audit_after jsonb;
BEGIN
  IF op='expense.void' THEN
    parent := target;
  ELSIF op IN ('refund.create','adjustment.create') THEN
    parent := (q->>'expenseId')::uuid;
  ELSE
    SELECT * INTO context_row FROM budget_savings.change_context WHERE change_id=target;
    parent := context_row.expense_id;
  END IF;
  SELECT * INTO r FROM account_platform.resources WHERE id=parent AND module='M07'
    AND kind='expense' AND deleted_at IS NULL FOR UPDATE;
  IF NOT FOUND OR app_internal.can_read_resource(h,parent) IS NOT TRUE THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  SELECT * INTO STRICT e FROM budget_savings.expenses WHERE id=parent FOR UPDATE;
  SELECT * INTO g FROM account_platform.resource_grants WHERE resource_id=parent AND revoked_at IS NULL FOR SHARE;
  IF g.id IS NOT NULL THEN
    PERFORM 1 FROM account_platform.couple_spaces WHERE id=g.space_id AND state='active' FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'space frozen' USING ERRCODE='42501'; END IF;
  END IF;
  IF q ? 'version' AND (q->>'version')::bigint IS DISTINCT FROM r.version THEN
    RAISE EXCEPTION 'stale version' USING ERRCODE='40001';
  END IF;
  SELECT array_agg(id) INTO required_accounts FROM (
    SELECT payer_id id FROM budget_savings.expense_payments WHERE expense_id=parent
    UNION SELECT account_id FROM budget_savings.expense_allocations WHERE expense_id=parent
    UNION SELECT r.owner_id
  ) p;
  IF op='expense.void' THEN
    IF EXISTS(SELECT FROM budget_savings.settlements WHERE expense_id=parent)
      OR EXISTS(SELECT FROM budget_savings.expense_refunds WHERE expense_id=parent)
      OR EXISTS(SELECT FROM budget_savings.expense_adjustments WHERE expense_id=parent)
      OR (e.status='confirmed' AND cardinality(required_accounts)>1) THEN
      RAISE EXCEPTION 'settled debt cannot be voided' USING ERRCODE='40001';
    END IF;
    IF nullif(btrim(q->>'reason'),'') IS NULL THEN RAISE EXCEPTION 'invalid reason' USING ERRCODE='22023'; END IF;
    RETURN budget_savings.change_refund_or_adjust_0360(h,actor,cmd,q);
  END IF;
  IF e.status<>'confirmed' OR (cardinality(required_accounts)>1 AND
       (g.id IS NULL OR NOT g.grantee_id=ANY(required_accounts))) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  net := budget_savings.expense_net_amount(parent);
  IF op IN ('refund.create','adjustment.create') THEN
    IF actor<>r.owner_id AND NOT coalesce(g.role='editor' AND g.grantee_id=actor,false) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    IF op='refund.create' THEN
      changes := q->'allocations';
      paid := coalesce((q->>'refundedTo')::uuid,actor);
    ELSE
      changes := q->'allocationsDelta';
      paid := (q->>'paidBy')::uuid;
    END IF;
    IF paid IS NULL OR NOT paid=ANY(required_accounts) OR NOT isfinite(coalesce((q->>'date')::date,current_date))
      OR jsonb_typeof(changes) IS DISTINCT FROM 'array' THEN
      RAISE EXCEPTION 'invalid change details' USING ERRCODE='22023';
    END IF;
    IF EXISTS(SELECT FROM jsonb_array_elements(changes) x WHERE (x->>'accountId') IS NULL
         OR NOT (x->>'accountId')::uuid=ANY(required_accounts)
         OR (op='refund.create' AND budget_savings.amount(x->'amount',e.currency)<0))
       OR (SELECT count(DISTINCT (x->>'accountId')::uuid) FROM jsonb_array_elements(changes) x)<>jsonb_array_length(changes) THEN
      RAISE EXCEPTION 'invalid allocation' USING ERRCODE='22023';
    END IF;
    -- Include a zero share for an omitted affected party. Their approval
    -- remains necessary even if they only paid for somebody else.
    changes := changes || coalesce((SELECT jsonb_agg(jsonb_build_object('accountId',u,'amount','0'))
      FROM unnest(required_accounts) u WHERE NOT EXISTS (
        SELECT FROM jsonb_array_elements(changes) x WHERE (x->>'accountId')::uuid=u)),'[]');
    q := q || jsonb_build_object(CASE WHEN op='refund.create' THEN 'allocations' ELSE 'allocationsDelta' END,changes);
  ELSE
    IF context_row.grant_id IS DISTINCT FROM g.id OR context_row.version<>r.version
      OR context_row.net_before<>net THEN
      RAISE EXCEPTION 'stale version' USING ERRCODE='40001';
    END IF;
    IF op='refund.approve' THEN
      SELECT -amount INTO amount_change FROM budget_savings.expense_refunds WHERE id=target;
    ELSIF op='adjustment.approve' THEN
      SELECT delta_amount INTO amount_change FROM budget_savings.expense_adjustments WHERE id=target;
    END IF;
    IF net+amount_change<0 THEN RAISE EXCEPTION 'invalid net amount' USING ERRCODE='22023'; END IF;
  END IF;
  target := budget_savings.change_refund_or_adjust_0360(h,actor,cmd,q);
  IF op IN ('refund.create','adjustment.create') THEN
    INSERT INTO budget_savings.change_context(change_id,expense_id,version,grant_id,net_before,paid_by)
      VALUES(target,parent,r.version,g.id,net,paid);
  END IF;
  updated_net := budget_savings.expense_net_amount(parent);
  IF updated_net<0 THEN RAISE EXCEPTION 'invalid net amount' USING ERRCODE='22023'; END IF;
  audit_after := jsonb_build_object('changeId',target,'netAmount',updated_net::text,
    'version',r.version,'decisions',(SELECT jsonb_agg(jsonb_build_object(
      'owner',a.account_id=r.owner_id,'decision',a.decision,'at',a.decided_at) ORDER BY a.account_id)
      FROM budget_savings.obligation_approvals a WHERE a.target_id=target));
  INSERT INTO budget_savings.history(command_id,resource_id,actor_id,action,reason,before_value,after_value)
    VALUES(cmd,parent,actor,op,coalesce(nullif(btrim(q->>'reason'),''),op),
      jsonb_build_object('netAmount',net::text,'version',r.version),audit_after)
    ON CONFLICT(actor_id,command_id) DO UPDATE SET
      before_value=budget_savings.history.before_value||excluded.before_value,
      after_value=budget_savings.history.after_value||excluded.after_value;
  RETURN target;
END $$;

-- The active pair and the debt it confirmed must both match. No fallback
-- to a previous couple or to a newly shared item after disconnection.
CREATE FUNCTION budget_savings.reconciliation_open(pair_id uuid,confirmed timestamptz)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS (SELECT FROM account_platform.couple_spaces cs WHERE cs.id=pair_id AND
   (cs.state='active' OR (cs.state IN ('disconnecting','frozen') AND EXISTS (
     SELECT FROM account_platform.space_disconnects d WHERE d.space_id=pair_id
       AND d.initiated_at>confirmed AND d.processing_until>statement_timestamp()
       AND d.initiated_at+interval '30 days'>statement_timestamp()))))
$$;

CREATE FUNCTION budget_savings.debt_visible(h text,expense uuid,pair_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT app_internal.can_read_resource(h,expense) AND EXISTS (
   SELECT FROM budget_savings.expenses e
   JOIN account_platform.resource_grants g ON g.resource_id=e.id AND g.revoked_at IS NULL
   WHERE e.id=expense AND e.status='confirmed' AND g.space_id=pair_id
     AND budget_savings.reconciliation_open(pair_id,e.confirmed_at))
$$;

CREATE FUNCTION budget_savings.settlement_visible(h text,s budget_savings.settlements)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT app_internal.session_actor(h) IN (s.sender_id,s.receiver_id)
   AND CASE WHEN s.expense_id IS NULL THEN budget_savings.reconciliation_open(s.space_id,NULL)
     ELSE budget_savings.debt_visible(h,s.expense_id,s.space_id) END
$$;

CREATE FUNCTION budget_savings.expense_position(expense uuid,person uuid)
RETURNS numeric LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT coalesce(sum(amount),0) FROM (
   SELECT amount FROM budget_savings.expense_payments WHERE expense_id=expense AND payer_id=person
   UNION ALL SELECT -amount FROM budget_savings.expense_allocations WHERE expense_id=expense AND account_id=person
   UNION ALL SELECT a.delta_amount FROM budget_savings.expense_adjustments a
     JOIN budget_savings.change_context c ON c.change_id=a.id
     WHERE a.expense_id=expense AND a.status='confirmed' AND c.paid_by=person
   UNION ALL SELECT -(d->>'amount')::numeric FROM budget_savings.expense_adjustments a,
     jsonb_array_elements(a.allocations_delta) d
     WHERE a.expense_id=expense AND a.status='confirmed' AND (d->>'accountId')::uuid=person
   UNION ALL SELECT -amount FROM budget_savings.expense_refunds
     WHERE expense_id=expense AND status='confirmed' AND refunded_to=person
   UNION ALL SELECT (d->>'amount')::numeric FROM budget_savings.expense_refunds f,
     jsonb_array_elements(f.allocations) d
     WHERE f.expense_id=expense AND f.status='confirmed' AND (d->>'accountId')::uuid=person
 ) changes
$$;

CREATE FUNCTION budget_savings.expense_remaining(expense uuid,person uuid,pair_id uuid)
RETURNS numeric LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT budget_savings.expense_position(expense,person)-coalesce((
   SELECT sum(CASE WHEN receiver_id=person THEN amount ELSE -amount END)
   FROM budget_savings.settlements WHERE expense_id=expense AND status='confirmed' AND space_id=pair_id
 ),0)
$$;


CREATE OR REPLACE FUNCTION budget_savings.compute_balances(h text)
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
  pair_id uuid;
  excess_a numeric;
BEGIN
  SELECT pm.account_id,cs.id INTO partner,pair_id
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
        WHERE r.deleted_at IS NULL AND e.status='confirmed' AND budget_savings.debt_visible(h,e.id,pair_id)
          AND (EXISTS (SELECT 1 FROM budget_savings.expense_allocations al WHERE al.expense_id=e.id AND al.account_id=partner)
               OR EXISTS (SELECT 1 FROM budget_savings.expense_payments p WHERE p.expense_id=e.id AND p.payer_id=partner))
      UNION
      SELECT s.currency FROM budget_savings.settlements s
        WHERE s.space_id=pair_id AND budget_savings.settlement_visible(h,s)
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
        AND budget_savings.debt_visible(h,e.id,pair_id)
        AND (EXISTS (SELECT 1 FROM budget_savings.expense_allocations al WHERE al.expense_id=e.id AND al.account_id=partner)
             OR EXISTS (SELECT 1 FROM budget_savings.expense_payments p WHERE p.expense_id=e.id AND p.payer_id=partner))
      ORDER BY e.spent_on, e.id
    LOOP
      excess_a := budget_savings.expense_position(e_rec.id,actor);
      IF excess_a > 0 THEN
        obligations_in := obligations_in + excess_a;
        lines := lines || jsonb_build_object(
          'expenseId', e_rec.id, 'title', e_rec.title, 'spentOn', e_rec.spent_on,
          'direction', 'partner_owes_me', 'amount', round(excess_a, scale)::text,
          'remaining',round(budget_savings.expense_remaining(e_rec.id,actor,pair_id),scale)::text,
          'netExpense', round(budget_savings.expense_net_amount(e_rec.id), scale)::text
        );
      ELSIF excess_a < 0 THEN
        obligations_out := obligations_out + (-excess_a);
        lines := lines || jsonb_build_object(
          'expenseId', e_rec.id, 'title', e_rec.title, 'spentOn', e_rec.spent_on,
          'direction', 'i_owe_partner', 'amount', round(-excess_a, scale)::text,
          'remaining',round(budget_savings.expense_remaining(e_rec.id,actor,pair_id),scale)::text,
          'netExpense', round(budget_savings.expense_net_amount(e_rec.id), scale)::text
        );
      END IF;
    END LOOP;

    SELECT coalesce(sum(s.amount), 0) INTO confirmed_in FROM budget_savings.settlements s
      WHERE s.space_id=pair_id AND budget_savings.settlement_visible(h,s) AND s.currency=curr AND s.status='confirmed' AND s.sender_id=partner AND s.receiver_id=actor;
    SELECT coalesce(sum(s.amount), 0) INTO confirmed_out FROM budget_savings.settlements s
      WHERE s.space_id=pair_id AND budget_savings.settlement_visible(h,s) AND s.currency=curr AND s.status='confirmed' AND s.sender_id=actor AND s.receiver_id=partner;
    SELECT coalesce(sum(s.amount), 0) INTO pending_in FROM budget_savings.settlements s
      WHERE s.space_id=pair_id AND budget_savings.settlement_visible(h,s) AND s.currency=curr AND s.status='pending' AND s.sender_id=partner AND s.receiver_id=actor;
    SELECT coalesce(sum(s.amount), 0) INTO pending_out FROM budget_savings.settlements s
      WHERE s.space_id=pair_id AND budget_savings.settlement_visible(h,s) AND s.currency=curr AND s.status='pending' AND s.sender_id=actor AND s.receiver_id=partner;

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

ALTER FUNCTION budget_savings.change_settlement(text,uuid,uuid,jsonb) RENAME TO change_settlement_0360;
CREATE FUNCTION budget_savings.change_settlement(h text,actor uuid,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text := q->>'op';
  previous budget_savings.settlements;
  s budget_savings.settlements;
  target uuid;
  outstanding numeric;
BEGIN
  IF op='settlement.create' THEN
    IF btrim(q->>'method')='cross_currency' OR q ?| ARRAY['fxRate','receivedCurrency','receivedAmount'] THEN
      RAISE EXCEPTION 'invalid method' USING ERRCODE='22023';
    END IF;
    target := budget_savings.change_settlement_0360(h,actor,cmd,q);
    SELECT * INTO STRICT s FROM budget_savings.settlements WHERE id=target;
  ELSE
    SELECT * INTO previous FROM budget_savings.settlements
      WHERE id=(q->>'id')::uuid AND actor IN (sender_id,receiver_id) FOR UPDATE;
    IF NOT FOUND OR (op='settlement.reverse' AND actor<>previous.receiver_id) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    s := previous;
    target := s.id;
  END IF;
  IF s.expense_id IS NOT NULL THEN
    PERFORM 1 FROM account_platform.resources WHERE id=s.expense_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    PERFORM 1 FROM account_platform.resource_grants WHERE resource_id=s.expense_id AND revoked_at IS NULL FOR SHARE;
  END IF;
  PERFORM 1 FROM account_platform.couple_spaces WHERE id=s.space_id FOR UPDATE;
  PERFORM budget_savings.check_space_policy(s.space_id,s.expense_id IS NOT NULL);
  IF budget_savings.settlement_visible(h,s) IS NOT TRUE OR NOT isfinite(s.settled_on) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  IF op IN ('settlement.create','settlement.confirm') THEN
    IF s.expense_id IS NOT NULL THEN
      IF NOT EXISTS(SELECT FROM budget_savings.expenses WHERE id=s.expense_id AND currency=s.currency)
        OR budget_savings.expense_remaining(s.expense_id,s.receiver_id,s.space_id)<s.amount THEN
        RAISE EXCEPTION 'invalid outstanding' USING ERRCODE='22023';
      END IF;
    END IF;
    SELECT (x->>'net')::numeric INTO outstanding FROM jsonb_array_elements(budget_savings.compute_balances(h)) x
      WHERE x->>'currency'=s.currency;
    IF outstanding IS NULL OR (CASE WHEN actor=s.receiver_id THEN outstanding ELSE -outstanding END)<s.amount THEN
      RAISE EXCEPTION 'invalid outstanding' USING ERRCODE='22023';
    END IF;
  END IF;
  IF op<>'settlement.create' THEN
    target := budget_savings.change_settlement_0360(h,actor,cmd,q);
    SELECT * INTO STRICT s FROM budget_savings.settlements WHERE id=target;
  END IF;
  IF s.expense_id IS NOT NULL THEN
    INSERT INTO budget_savings.history(command_id,resource_id,actor_id,action,reason,before_value,after_value)
      VALUES(cmd,s.expense_id,actor,op,coalesce(nullif(btrim(q->>'reason'),''),op),
        jsonb_build_object('status',previous.status,'version',previous.version),
        jsonb_build_object('settlementId',s.id,'status',s.status,'version',s.version,'amount',s.amount::text,'currency',s.currency));
  END IF;
  RETURN target;
END $$;

ALTER FUNCTION app_internal.read_budget_savings(text,jsonb) RENAME TO read_budget_savings_0362;
CREATE FUNCTION app_internal.read_budget_savings(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  projection jsonb := app_internal.read_budget_savings_0362(h,q);
BEGIN
  IF q->>'view'='workspace' THEN
    RETURN projection || jsonb_build_object(
      'receiptOptions',coalesce((SELECT jsonb_agg(jsonb_build_object('id',m.id,'title',m.title) ORDER BY m.title,m.id)
        FROM media_library.media m JOIN account_platform.resources r ON r.id=m.id
        WHERE r.deleted_at IS NULL AND r.owner_id=app_internal.session_actor(h)
          AND app_internal.can_read_resource(h,m.id)),'[]'),
      'sourceOptions',app_internal.read_budget_savings_0362(h,'{"view":"source_options"}'));
  ELSIF q->>'view' IN ('refunds','adjustments') THEN
    RETURN coalesce((SELECT jsonb_agg(x || jsonb_build_object(
      'moneyPartyMine',c.paid_by=app_internal.session_actor(h),
      'expenseVersion',c.version,
      'netBefore',round(c.net_before,budget_savings.currency_scale(x->>'currency'))::text,
      'netAfter',round(c.net_before+coalesce(a.delta_amount,-f.amount),
        budget_savings.currency_scale(x->>'currency'))::text,
      'shares',coalesce((SELECT jsonb_agg(jsonb_build_object(
          'mine',(d->>'accountId')::uuid=app_internal.session_actor(h),
          'amount',d->>'amount','decision',oa.decision) ORDER BY d->>'accountId')
        FROM jsonb_array_elements(coalesce(a.allocations_delta,f.allocations)) d
        JOIN budget_savings.obligation_approvals oa ON oa.target_id=c.change_id
          AND oa.account_id=(d->>'accountId')::uuid),'[]')) ORDER BY pos)
      FROM jsonb_array_elements(projection) WITH ORDINALITY rows(x,pos)
      LEFT JOIN budget_savings.change_context c ON c.change_id=(x->>'id')::uuid
      LEFT JOIN budget_savings.expense_adjustments a ON a.id=c.change_id
      LEFT JOIN budget_savings.expense_refunds f ON f.id=c.change_id),'[]');
  END IF;
  IF q->>'view'='settlements' THEN
    RETURN coalesce((SELECT jsonb_agg((x-'duplicateWarning')||jsonb_build_object(
      'duplicateWarning',EXISTS(SELECT FROM budget_savings.settlements other
        WHERE other.id<>s.id AND other.sender_id=s.sender_id AND other.receiver_id=s.receiver_id
          AND other.status<>'cancelled' AND other.currency=s.currency AND other.amount=s.amount
          AND other.settled_on=s.settled_on AND budget_savings.settlement_visible(h,other)))
      ORDER BY s.created_at DESC,s.id)
      FROM jsonb_array_elements(projection) x JOIN budget_savings.settlements s ON s.id=(x->>'id')::uuid
      WHERE budget_savings.settlement_visible(h,s)),'[]');
  END IF;
  RETURN projection;
END $$;
REVOKE ALL ON FUNCTION app_internal.read_budget_savings_0362(text,jsonb),
  app_internal.read_budget_savings(text,jsonb) FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.read_budget_savings_0362(text,jsonb) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.read_budget_savings(text,jsonb) TO ourspace_runtime;
  END IF;
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA budget_savings FROM PUBLIC;
