-- Review fixes for M07-NEW-01 (private receipt unlink ACL), M07-NEW-02 (single active
-- movement reversal), and M07-NEW-05 (lock ordering on settlement.create).

-- M07-NEW-01: Prevent an editor from unlinking a private M02 receipt they cannot read.
ALTER FUNCTION budget_savings.change_expense(text,uuid,uuid,jsonb) RENAME TO change_expense_0363;
CREATE FUNCTION budget_savings.change_expense(h text,actor uuid,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text := q->>'op';
  target uuid := (q->>'id')::uuid;
  receipt_id uuid;
BEGIN
  IF op='expense.receipt.unlink' AND target IS NOT NULL THEN
    PERFORM 1 FROM account_platform.resources
      WHERE id=target AND module='M07' AND kind='expense' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR app_internal.can_read_resource(h,target) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    SELECT receipt_media_id INTO receipt_id FROM budget_savings.expenses WHERE id=target FOR UPDATE;
    IF receipt_id IS NOT NULL AND app_internal.can_read_resource(h,receipt_id) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
  END IF;
  RETURN budget_savings.change_expense_0363(h,actor,cmd,q);
END $$;
REVOKE ALL ON FUNCTION budget_savings.change_expense_0363(text,uuid,uuid,jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION budget_savings.change_expense(text,uuid,uuid,jsonb) FROM PUBLIC;

-- M07-NEW-02: Enforce at most one pending or confirmed reversal per confirmed fund movement.
CREATE UNIQUE INDEX movements_single_reversal
  ON budget_savings.movements (reverses_movement_id)
  WHERE reverses_movement_id IS NOT NULL AND decision IN ('pending','confirmed');

ALTER FUNCTION budget_savings.change_fund(text,uuid,uuid,jsonb) RENAME TO change_fund_0358;
CREATE FUNCTION budget_savings.change_fund(h text,actor uuid,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text := q->>'op';
  fund_key uuid := (q->>'id')::uuid;
  orig_id uuid := nullif(q->>'movement','')::uuid;
  rev_target uuid;
BEGIN
  IF op='fund.correct_movement' AND fund_key IS NOT NULL AND orig_id IS NOT NULL THEN
    PERFORM 1 FROM account_platform.resources
      WHERE id=fund_key AND module='M07' AND kind='fund' AND deleted_at IS NULL FOR UPDATE;
    IF EXISTS (
      SELECT 1 FROM budget_savings.movements
      WHERE reverses_movement_id=orig_id AND decision IN ('pending','confirmed')
    ) THEN
      RAISE EXCEPTION 'conflict: movement already reversed' USING ERRCODE='40001';
    END IF;
  ELSIF op='fund.confirm' AND fund_key IS NOT NULL AND orig_id IS NOT NULL THEN
    PERFORM 1 FROM account_platform.resources
      WHERE id=fund_key AND module='M07' AND kind='fund' AND deleted_at IS NULL FOR UPDATE;
    SELECT reverses_movement_id INTO rev_target FROM budget_savings.movements
      WHERE id=orig_id AND fund_id=fund_key AND decision='pending' FOR UPDATE;
    IF rev_target IS NOT NULL AND EXISTS (
      SELECT 1 FROM budget_savings.movements
      WHERE reverses_movement_id=rev_target AND id<>orig_id AND decision IN ('confirmed')
    ) THEN
      RAISE EXCEPTION 'conflict: movement already reversed' USING ERRCODE='40001';
    END IF;
  END IF;
  RETURN budget_savings.change_fund_0358(h,actor,cmd,q);
EXCEPTION WHEN unique_violation THEN
  RAISE EXCEPTION 'conflict: movement already reversed' USING ERRCODE='40001';
END $$;
REVOKE ALL ON FUNCTION budget_savings.change_fund_0358(text,uuid,uuid,jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION budget_savings.change_fund(text,uuid,uuid,jsonb) FROM PUBLIC;

-- M07-NEW-05: Lock expense resource BEFORE inserting a settlement row to keep lock ordering consistent.
ALTER FUNCTION budget_savings.change_settlement(text,uuid,uuid,jsonb) RENAME TO change_settlement_0363;
CREATE FUNCTION budget_savings.change_settlement(h text,actor uuid,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text := q->>'op';
  exp_id uuid := nullif(q->>'expenseId','')::uuid;
BEGIN
  IF op='settlement.create' AND exp_id IS NOT NULL THEN
    PERFORM 1 FROM account_platform.resources
      WHERE id=exp_id AND module='M07' AND kind='expense' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  END IF;
  RETURN budget_savings.change_settlement_0363(h,actor,cmd,q);
END $$;
REVOKE ALL ON FUNCTION budget_savings.change_settlement_0363(text,uuid,uuid,jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION budget_savings.change_settlement(text,uuid,uuid,jsonb) FROM PUBLIC;
