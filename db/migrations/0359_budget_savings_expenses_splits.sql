-- M07 D01–09, D26–27, D30 / P0-M07-02, P0-M07-03 / DEC-03.A1, OP-04.
-- Preserves full backward compatibility with M03 (0336/0339/0340) and M04 (0344/0345/0347).

CREATE TABLE budget_savings.categories (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id uuid REFERENCES account_platform.accounts(id),
  label text NOT NULL CHECK (length(btrim(label)) BETWEEN 1 AND 80),
  parent_id uuid REFERENCES budget_savings.categories(id),
  is_builtin boolean NOT NULL DEFAULT false,
  is_archived boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (is_builtin = (owner_id IS NULL))
);
CREATE UNIQUE INDEX categories_builtin_label ON budget_savings.categories(lower(btrim(label))) WHERE is_builtin;
CREATE UNIQUE INDEX categories_owner_label ON budget_savings.categories(owner_id, lower(btrim(label))) WHERE NOT is_builtin;

INSERT INTO budget_savings.categories(id, owner_id, label, is_builtin) VALUES
  ('20000000-0000-4000-8000-000000000001', NULL, 'Ăn uống', true),
  ('20000000-0000-4000-8000-000000000002', NULL, 'Di chuyển', true),
  ('20000000-0000-4000-8000-000000000003', NULL, 'Lưu trú', true),
  ('20000000-0000-4000-8000-000000000004', NULL, 'Mua sắm', true),
  ('20000000-0000-4000-8000-000000000005', NULL, 'Giải trí', true),
  ('20000000-0000-4000-8000-000000000006', NULL, 'Sức khỏe', true),
  ('20000000-0000-4000-8000-000000000007', NULL, 'Hóa đơn', true),
  ('20000000-0000-4000-8000-000000000008', NULL, 'Quà tặng', true),
  ('20000000-0000-4000-8000-000000000009', NULL, 'Khác', true)
ON CONFLICT (id) DO NOTHING;

ALTER TABLE budget_savings.expenses
  DROP CONSTRAINT expenses_status_check,
  ADD CONSTRAINT expenses_status_check CHECK (status IN ('draft','pending','confirmed','rejected','void')),
  ADD COLUMN space_id uuid REFERENCES budget_savings.spaces(id),
  ADD COLUMN category_id uuid REFERENCES budget_savings.categories(id),
  ADD COLUMN split_method text NOT NULL DEFAULT 'equal' CHECK (split_method IN ('equal','fixed','percentage','weighted')),
  ADD COLUMN split_config jsonb NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN receipt_media_id uuid REFERENCES account_platform.resources(id),
  ADD COLUMN updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  ADD COLUMN confirmed_at timestamptz,
  ADD COLUMN confirmed_before_frozen boolean NOT NULL DEFAULT false;

UPDATE budget_savings.expenses SET confirmed_at = updated_at WHERE status = 'confirmed' AND confirmed_at IS NULL;

CREATE TABLE budget_savings.expense_approvals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  expense_id uuid NOT NULL REFERENCES budget_savings.expenses(id),
  beneficiary_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  expense_version bigint NOT NULL CHECK (expense_version > 0),
  decision text NOT NULL DEFAULT 'pending' CHECK (decision IN ('pending','approved','rejected')),
  reason text NOT NULL DEFAULT '' CHECK (length(reason) <= 500),
  decided_at timestamptz,
  grant_id uuid REFERENCES account_platform.resource_grants(id),
  CHECK ((decision = 'pending') = (decided_at IS NULL)),
  UNIQUE (expense_id, beneficiary_id, expense_version)
);
CREATE INDEX expense_approvals_by_expense ON budget_savings.expense_approvals(expense_id, expense_version);

DO $rls$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['categories','expense_approvals'] LOOP
    EXECUTE format('ALTER TABLE budget_savings.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE budget_savings.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON budget_savings.%I FROM PUBLIC', t);
  END LOOP;
END $rls$;

INSERT INTO app_internal.resource_role_policies(module, kind, role)
VALUES ('M07','expense','editor')
ON CONFLICT DO NOTHING;

-- Extend M02 media usage links to allow M07 receipt references with independent M02 ACL.
ALTER TABLE media_library.media_usage_links
  DROP CONSTRAINT media_usage_links_consumer_module_check,
  ADD CONSTRAINT media_usage_links_consumer_module_check
    CHECK (consumer_module IN ('M01','M03','M04','M05','M06','M07','M08','M10')),
  DROP CONSTRAINT media_usage_links_usage_type_check,
  ADD CONSTRAINT media_usage_links_usage_type_check CHECK (usage_type IN (
    'photobook_page','diary_entry','place','visit','date_plan','trip','activity',
    'trip_recap','event','anniversary','moment','capsule','avatar','cover','inspiration','receipt'
  ));

CREATE OR REPLACE FUNCTION app_internal.register_media_usage_link(
  p_session_hash text,
  p_command_id uuid,
  p_media_id uuid,
  p_variant_id uuid,
  p_consumer_module text,
  p_consumer_resource_id uuid,
  p_placement_id uuid,
  p_usage_type text,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  media_owner uuid;
  resolved_consumer_module text;
  prior app_internal.command_receipts%ROWTYPE;
  usage_id uuid;
  fingerprint text;
  expected_module text;
  created boolean:=false;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command_id IS NULL OR p_media_id IS NULL
    OR p_consumer_module IS NULL OR p_consumer_resource_id IS NULL OR p_placement_id IS NULL
    OR p_usage_type IS NULL OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid media usage link' USING ERRCODE='22023';
  END IF;

  expected_module:=CASE p_usage_type
    WHEN 'photobook_page' THEN 'M01'
    WHEN 'diary_entry' THEN 'M01'
    WHEN 'place' THEN 'M03'
    WHEN 'visit' THEN 'M03'
    WHEN 'date_plan' THEN 'M03'
    WHEN 'trip' THEN 'M04'
    WHEN 'activity' THEN 'M04'
    WHEN 'trip_recap' THEN 'M04'
    WHEN 'event' THEN 'M05'
    WHEN 'anniversary' THEN 'M05'
    WHEN 'inspiration' THEN 'M06'
    WHEN 'receipt' THEN 'M07'
    WHEN 'moment' THEN 'M08'
    WHEN 'capsule' THEN 'M08'
    WHEN 'avatar' THEN 'M10'
    WHEN 'cover' THEN 'M10'
    ELSE NULL
  END;
  IF expected_module IS NULL OR expected_module<>p_consumer_module THEN
    RAISE EXCEPTION 'invalid media usage target' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command_id::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_media_id,p_variant_id,p_consumer_module,p_consumer_resource_id,p_placement_id,p_usage_type,p_confirmed
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command_id;
  IF FOUND THEN
    IF prior.module<>'M02' OR prior.action<>'media.usage.link' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'media usage command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT r.owner_id INTO media_owner
    FROM media_library.media m JOIN account_platform.resources r ON r.id=m.id
    WHERE m.id=p_media_id AND r.module='M02' AND r.kind='media'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
      AND app_internal.can_read_resource(p_session_hash,m.id)
    FOR SHARE OF r;
  IF NOT FOUND THEN RAISE EXCEPTION 'media usage source denied' USING ERRCODE='42501'; END IF;
  IF p_variant_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM media_library.media_variants v
    WHERE v.id=p_variant_id AND v.media_id=p_media_id AND v.state='ready'
  ) THEN
    RAISE EXCEPTION 'media usage variant unavailable' USING ERRCODE='22023';
  END IF;

  SELECT r.module INTO resolved_consumer_module FROM account_platform.resources r
    WHERE r.id=p_consumer_resource_id AND r.module=p_consumer_module
      AND r.deleted_at IS NULL AND r.access_mode='standard'
      AND app_internal.can_write_media_usage_consumer(
        p_session_hash,p_consumer_module,p_consumer_resource_id
      )
    FOR SHARE OF r;
  IF NOT FOUND THEN RAISE EXCEPTION 'media usage consumer denied' USING ERRCODE='42501'; END IF;

  SELECT id INTO usage_id FROM media_library.media_usage_links
    WHERE media_library.media_usage_links.media_id=p_media_id
      AND media_library.media_usage_links.variant_id IS NOT DISTINCT FROM p_variant_id
      AND media_library.media_usage_links.consumer_module=p_consumer_module
      AND media_library.media_usage_links.consumer_resource_id=p_consumer_resource_id
      AND media_library.media_usage_links.placement_id=p_placement_id
      AND media_library.media_usage_links.usage_type=p_usage_type
      AND media_library.media_usage_links.revoked_at IS NULL
    FOR UPDATE;
  IF NOT FOUND THEN
    usage_id:=gen_random_uuid();
    INSERT INTO media_library.media_usage_links(
      id,media_id,variant_id,consumer_module,consumer_resource_id,placement_id,usage_type,created_by
    ) VALUES (
      usage_id,p_media_id,p_variant_id,p_consumer_module,p_consumer_resource_id,
      p_placement_id,p_usage_type,actor
    );
    created:=true;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command_id,'M02','media.usage.link',fingerprint,usage_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command_id,'M02','media.usage.link',usage_id);
  IF created THEN
    INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
      VALUES(gen_random_uuid(),actor,p_command_id,'M02',usage_id,1,'media.usage.linked');
  END IF;
  RETURN usage_id;
END $function$;

-- Exact minor-unit scale per currency (OP-04: documented boundary, never auto-assign remainder).
CREATE FUNCTION budget_savings.currency_scale(currency text)
RETURNS integer LANGUAGE sql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT CASE WHEN currency IN ('VND','JPY') THEN 0 ELSE 2 END
$$;

-- Pure exact split calculation (no floating point). Remainder requires explicit user choice (OP-04).
CREATE FUNCTION budget_savings.compute_split(
  p_total numeric,
  p_currency text,
  p_method text,
  p_participants jsonb,
  p_remainder_assignee uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  scale integer := budget_savings.currency_scale(p_currency);
  factor numeric := power(10::numeric, scale);
  total_minor numeric := round(p_total * factor);
  n integer;
  item jsonb;
  acct uuid;
  val numeric;
  sum_val numeric := 0;
  base_sum numeric := 0;
  remainder numeric := 0;
  raw_shares jsonb := '[]'::jsonb;
  final_shares jsonb := '[]'::jsonb;
  share_minor numeric;
  assigned_found boolean := false;
  idx integer := 0;
  seen_ids uuid[] := ARRAY[]::uuid[];
BEGIN
  IF p_total IS NULL OR p_total <= 0 OR p_total * factor <> trunc(p_total * factor) THEN
    RAISE EXCEPTION 'invalid split total' USING ERRCODE='22023';
  END IF;
  IF p_method NOT IN ('equal','fixed','percentage','weighted') THEN
    RAISE EXCEPTION 'invalid split method' USING ERRCODE='22023';
  END IF;
  IF jsonb_typeof(p_participants) IS DISTINCT FROM 'array' OR jsonb_array_length(p_participants) = 0 THEN
    RAISE EXCEPTION 'invalid participants' USING ERRCODE='22023';
  END IF;
  n := jsonb_array_length(p_participants);

  FOR item IN SELECT * FROM jsonb_array_elements(p_participants) LOOP
    acct := (item->>'accountId')::uuid;
    IF acct IS NULL OR acct = ANY(seen_ids) THEN
      RAISE EXCEPTION 'duplicate or invalid participant' USING ERRCODE='22023';
    END IF;
    seen_ids := array_append(seen_ids, acct);
    IF p_method = 'fixed' THEN
      val := budget_savings.amount(item->'value', p_currency);
      IF val <= 0 THEN RAISE EXCEPTION 'invalid fixed share' USING ERRCODE='22023'; END IF;
      sum_val := sum_val + round(val * factor);
      raw_shares := raw_shares || jsonb_build_object('accountId', acct, 'minor', round(val * factor));
    ELSIF p_method = 'percentage' THEN
      IF jsonb_typeof(item->'value') IS DISTINCT FROM 'string' OR (item->>'value') !~ '^[0-9]{1,3}([.][0-9]{1,4})?$' THEN
        RAISE EXCEPTION 'invalid percentage' USING ERRCODE='22023';
      END IF;
      val := (item->>'value')::numeric;
      IF val <= 0 THEN RAISE EXCEPTION 'invalid percentage' USING ERRCODE='22023'; END IF;
      sum_val := sum_val + val;
      raw_shares := raw_shares || jsonb_build_object('accountId', acct, 'weight', val);
    ELSIF p_method = 'weighted' THEN
      IF jsonb_typeof(item->'value') IS DISTINCT FROM 'string' OR (item->>'value') !~ '^[0-9]{1,8}([.][0-9]{1,4})?$' THEN
        RAISE EXCEPTION 'invalid weight' USING ERRCODE='22023';
      END IF;
      val := (item->>'value')::numeric;
      IF val <= 0 THEN RAISE EXCEPTION 'invalid weight' USING ERRCODE='22023'; END IF;
      sum_val := sum_val + val;
      raw_shares := raw_shares || jsonb_build_object('accountId', acct, 'weight', val);
    ELSE
      sum_val := sum_val + 1;
      raw_shares := raw_shares || jsonb_build_object('accountId', acct, 'weight', 1);
    END IF;
  END LOOP;

  IF p_method = 'fixed' THEN
    IF sum_val <> total_minor THEN
      RAISE EXCEPTION 'allocation mismatch' USING ERRCODE='22023';
    END IF;
    FOR item IN SELECT * FROM jsonb_array_elements(raw_shares) LOOP
      share_minor := (item->>'minor')::numeric;
      final_shares := final_shares || jsonb_build_object(
        'accountId', item->>'accountId',
        'amount', round(share_minor / factor, scale)::text
      );
    END LOOP;
    RETURN jsonb_build_object(
      'method', p_method, 'currency', p_currency, 'total', round(p_total, scale)::text,
      'remainder', '0', 'needsRemainderChoice', false, 'shares', final_shares
    );
  END IF;

  IF p_method = 'percentage' AND sum_val <> 100 THEN
    RAISE EXCEPTION 'percentage must equal 100' USING ERRCODE='22023';
  END IF;
  IF sum_val <= 0 THEN
    RAISE EXCEPTION 'invalid split weights' USING ERRCODE='22023';
  END IF;

  FOR item IN SELECT * FROM jsonb_array_elements(raw_shares) LOOP
    share_minor := floor((total_minor * (item->>'weight')::numeric) / sum_val);
    base_sum := base_sum + share_minor;
    final_shares := final_shares || jsonb_build_object(
      'accountId', item->>'accountId',
      'minor', share_minor
    );
  END LOOP;

  remainder := total_minor - base_sum;
  IF remainder > 0 THEN
    IF p_remainder_assignee IS NOT NULL THEN
      IF NOT (p_remainder_assignee = ANY(seen_ids)) THEN
        RAISE EXCEPTION 'invalid remainder assignee' USING ERRCODE='22023';
      END IF;
      raw_shares := '[]'::jsonb;
      FOR item IN SELECT * FROM jsonb_array_elements(final_shares) LOOP
        acct := (item->>'accountId')::uuid;
        share_minor := (item->>'minor')::numeric;
        IF acct = p_remainder_assignee AND NOT assigned_found THEN
          share_minor := share_minor + remainder;
          assigned_found := true;
        END IF;
        raw_shares := raw_shares || jsonb_build_object(
          'accountId', acct,
          'amount', round(share_minor / factor, scale)::text
        );
      END LOOP;
      RETURN jsonb_build_object(
        'method', p_method, 'currency', p_currency, 'total', round(p_total, scale)::text,
        'remainder', round(remainder / factor, scale)::text, 'remainderAssignee', p_remainder_assignee,
        'needsRemainderChoice', false, 'shares', raw_shares
      );
    END IF;
    -- OP-04: Never auto-assign remainder silently; expose preview for explicit choice.
    raw_shares := '[]'::jsonb;
    FOR item IN SELECT * FROM jsonb_array_elements(final_shares) LOOP
      raw_shares := raw_shares || jsonb_build_object(
        'accountId', item->>'accountId',
        'amount', round(((item->>'minor')::numeric) / factor, scale)::text
      );
    END LOOP;
    RETURN jsonb_build_object(
      'method', p_method, 'currency', p_currency, 'total', round(p_total, scale)::text,
      'remainder', round(remainder / factor, scale)::text,
      'needsRemainderChoice', true, 'shares', raw_shares
    );
  END IF;

  raw_shares := '[]'::jsonb;
  FOR item IN SELECT * FROM jsonb_array_elements(final_shares) LOOP
    raw_shares := raw_shares || jsonb_build_object(
      'accountId', item->>'accountId',
      'amount', round(((item->>'minor')::numeric) / factor, scale)::text
    );
  END LOOP;
  RETURN jsonb_build_object(
    'method', p_method, 'currency', p_currency, 'total', round(p_total, scale)::text,
    'remainder', '0', 'needsRemainderChoice', false, 'shares', raw_shares
  );
END $$;

CREATE FUNCTION budget_savings.expense_details(h text, e budget_savings.expenses)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object(
    'id', e.id,
    'title', e.title,
    'amount', round(e.amount, budget_savings.currency_scale(e.currency))::text,
    'netAmount', round(e.amount, budget_savings.currency_scale(e.currency))::text,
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

-- Helper: sync payment/allocation rows and determine target status.
CREATE FUNCTION budget_savings.sync_expense_parties(
  p_expense_id uuid,
  p_owner_id uuid,
  p_amount numeric,
  p_currency text,
  p_payments jsonb,
  p_split_method text,
  p_participants jsonb,
  p_remainder_assignee uuid,
  p_draft boolean
)
RETURNS jsonb LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  pay_item jsonb;
  pay_acct uuid;
  pay_amt numeric;
  pay_sum numeric := 0;
  primary_payer uuid := p_owner_id;
  seen_payers uuid[] := ARRAY[]::uuid[];
  split_res jsonb;
  share_item jsonb;
  alloc_sum numeric := 0;
  other_count integer := 0;
BEGIN
  DELETE FROM budget_savings.expense_payments WHERE expense_id=p_expense_id;
  IF jsonb_typeof(p_payments) = 'array' AND jsonb_array_length(p_payments) > 0 THEN
    FOR pay_item IN SELECT * FROM jsonb_array_elements(p_payments) LOOP
      pay_acct := (pay_item->>'accountId')::uuid;
      pay_amt := budget_savings.amount(pay_item->'amount', p_currency);
      IF pay_acct IS NULL OR pay_amt <= 0 OR pay_acct = ANY(seen_payers) THEN
        RAISE EXCEPTION 'invalid payment' USING ERRCODE='22023';
      END IF;
      IF NOT EXISTS (SELECT 1 FROM account_platform.accounts WHERE id=pay_acct AND state='active') THEN
        RAISE EXCEPTION 'invalid payer account' USING ERRCODE='22023';
      END IF;
      IF jsonb_array_length(to_jsonb(seen_payers)) = 0 THEN primary_payer := pay_acct; END IF;
      seen_payers := array_append(seen_payers, pay_acct);
      pay_sum := pay_sum + pay_amt;
      INSERT INTO budget_savings.expense_payments(expense_id, payer_id, amount) VALUES (p_expense_id, pay_acct, pay_amt);
    END LOOP;
    IF NOT p_draft AND pay_sum <> p_amount THEN
      RAISE EXCEPTION 'payment mismatch' USING ERRCODE='22023';
    END IF;
  ELSIF NOT p_draft THEN
    RAISE EXCEPTION 'payment required' USING ERRCODE='22023';
  END IF;

  DELETE FROM budget_savings.expense_allocations WHERE expense_id=p_expense_id;
  IF jsonb_typeof(p_participants) = 'array' AND jsonb_array_length(p_participants) > 0 THEN
    split_res := budget_savings.compute_split(p_amount, p_currency, p_split_method, p_participants, p_remainder_assignee);
    IF NOT p_draft AND (split_res->>'needsRemainderChoice')::boolean THEN
      RAISE EXCEPTION 'remainder choice required' USING ERRCODE='22023';
    END IF;
    FOR share_item IN SELECT * FROM jsonb_array_elements(split_res->'shares') LOOP
      IF NOT EXISTS (SELECT 1 FROM account_platform.accounts WHERE id=(share_item->>'accountId')::uuid AND state='active') THEN
        RAISE EXCEPTION 'invalid beneficiary account' USING ERRCODE='22023';
      END IF;
      IF (share_item->>'amount')::numeric > 0 THEN
        alloc_sum := alloc_sum + (share_item->>'amount')::numeric;
        INSERT INTO budget_savings.expense_allocations(expense_id, account_id, amount)
          VALUES (p_expense_id, (share_item->>'accountId')::uuid, (share_item->>'amount')::numeric);
        IF (share_item->>'accountId')::uuid <> p_owner_id THEN
          other_count := other_count + 1;
        END IF;
      END IF;
    END LOOP;
    IF NOT p_draft AND alloc_sum <> p_amount THEN
      RAISE EXCEPTION 'allocation mismatch' USING ERRCODE='22023';
    END IF;
  ELSIF NOT p_draft THEN
    INSERT INTO budget_savings.expense_allocations(expense_id, account_id, amount)
      VALUES (p_expense_id, p_owner_id, p_amount);
    split_res := jsonb_build_object(
      'method', 'equal', 'currency', p_currency, 'total', p_amount::text,
      'remainder', '0', 'needsRemainderChoice', false,
      'shares', jsonb_build_array(jsonb_build_object('accountId', p_owner_id, 'amount', p_amount::text))
    );
  END IF;

  UPDATE budget_savings.expenses SET payer_id=primary_payer WHERE id=p_expense_id;
  RETURN jsonb_build_object('split', coalesce(split_res,'{}'::jsonb), 'otherCount', other_count);
END $$;

CREATE FUNCTION budget_savings.change_category(actor uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text := q->>'op';
  cat_id uuid := (q->>'id')::uuid;
  target_id uuid := (q->>'targetId')::uuid;
  p_label text := btrim(coalesce(q->>'label',''));
BEGIN
  IF op = 'category.create' THEN
    IF p_label = '' OR length(p_label) > 80 THEN RAISE EXCEPTION 'invalid label' USING ERRCODE='22023'; END IF;
    INSERT INTO budget_savings.categories(owner_id, label, is_builtin) VALUES (actor, p_label, false)
      RETURNING id INTO cat_id;
    RETURN cat_id;
  ELSIF op = 'category.rename' THEN
    IF p_label = '' OR length(p_label) > 80 THEN RAISE EXCEPTION 'invalid label' USING ERRCODE='22023'; END IF;
    UPDATE budget_savings.categories SET label=p_label, updated_at=clock_timestamp()
      WHERE id=cat_id AND owner_id=actor AND NOT is_builtin;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    RETURN cat_id;
  ELSIF op = 'category.archive' THEN
    UPDATE budget_savings.categories SET is_archived=true, updated_at=clock_timestamp()
      WHERE id=cat_id AND owner_id=actor AND NOT is_builtin;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    RETURN cat_id;
  ELSIF op = 'category.remap' THEN
    IF NOT EXISTS (SELECT 1 FROM budget_savings.categories WHERE id=cat_id AND owner_id=actor AND NOT is_builtin)
      OR NOT EXISTS (SELECT 1 FROM budget_savings.categories WHERE id=target_id AND (is_builtin OR owner_id=actor) AND NOT is_archived) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    UPDATE budget_savings.expenses e SET category_id=target_id, updated_at=clock_timestamp()
      FROM account_platform.resources r
      WHERE r.id=e.id AND r.owner_id=actor AND e.category_id=cat_id;
    RETURN cat_id;
  END IF;
  RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
END $$;

CREATE FUNCTION budget_savings.change_expense(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text := q->>'op';
  exp_id uuid := (q->>'id')::uuid;
  r account_platform.resources;
  e budget_savings.expenses;
  g account_platform.resource_grants;
  prior jsonb;
  amt numeric;
  curr text;
  ttl text;
  dt date;
  space_ref uuid := nullif(q->>'spaceId','')::uuid;
  cat_ref uuid := nullif(q->>'categoryId','')::uuid;
  split_m text := coalesce(nullif(q->>'splitMethod',''),'equal');
  rem_assignee uuid := nullif(q->>'remainderAssignee','')::uuid;
  is_draft boolean := coalesce((q->>'draft')::boolean, false);
  party_res jsonb;
  other_count integer := 0;
  new_status text;
  opt record;
  src_id uuid := nullif(q->>'sourceId','')::uuid;
  src_kind text;
  media_id uuid := nullif(q->>'mediaId','')::uuid;
  ap budget_savings.expense_approvals;
  pending_others integer;
  p_reason text := btrim(coalesce(q->>'reason',''));
  new_ver bigint;
  has_partner_space boolean := false;
BEGIN
  IF op = 'expense.create' THEN
    ttl := btrim(coalesce(q->>'title',''));
    IF NOT is_draft AND ttl = '' THEN RAISE EXCEPTION 'title required' USING ERRCODE='22023'; END IF;
    IF ttl = '' THEN ttl := 'Khoản nháp'; END IF;
    curr := q->>'currency';
    IF curr IS NULL OR curr !~ '^[A-Z]{3}$' THEN RAISE EXCEPTION 'invalid currency' USING ERRCODE='22023'; END IF;
    amt := budget_savings.amount(q->'amount', curr);
    IF amt <= 0 THEN RAISE EXCEPTION 'invalid amount' USING ERRCODE='22023'; END IF;
    dt := (q->>'spentOn')::date;
    IF dt IS NULL OR NOT isfinite(dt) THEN RAISE EXCEPTION 'invalid date' USING ERRCODE='22023'; END IF;
    IF space_ref IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM budget_savings.spaces sp JOIN account_platform.resources sr ON sr.id=sp.id
      WHERE sp.id=space_ref AND sr.deleted_at IS NULL AND sp.state='active' AND sr.owner_id=actor
    ) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF cat_ref IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM budget_savings.categories c WHERE c.id=cat_ref AND (c.is_builtin OR c.owner_id=actor) AND NOT c.is_archived
    ) THEN RAISE EXCEPTION 'invalid category' USING ERRCODE='22023'; END IF;
    exp_id := gen_random_uuid();
    INSERT INTO account_platform.resources(id, module, kind, owner_id) VALUES (exp_id, 'M07', 'expense', actor);
    INSERT INTO budget_savings.expenses(
      id, space_id, category_id, title, amount, currency, spent_on, payer_id, status, notes, split_method, split_config
    ) VALUES (
      exp_id, space_ref, cat_ref, ttl, amt, curr, dt, actor, 'draft', coalesce(q->>'notes',''), split_m, '{}'::jsonb
    );
    party_res := budget_savings.sync_expense_parties(
      exp_id, actor, amt, curr, q->'payments', split_m, q->'participants', rem_assignee, is_draft
    );
    other_count := (party_res->>'otherCount')::integer;
    IF is_draft THEN
      new_status := 'draft';
    ELSIF other_count > 0 THEN
      -- DEC-03.A1: Block creating new shared obligation when couple space is not active.
      IF EXISTS (
        SELECT 1 FROM account_platform.couple_memberships cm
        JOIN account_platform.couple_spaces cs ON cs.id=cm.space_id
        WHERE cm.account_id=actor AND cs.state<>'active'
      ) AND NOT EXISTS (
        SELECT 1 FROM account_platform.couple_memberships cm
        JOIN account_platform.couple_spaces cs ON cs.id=cm.space_id
        WHERE cm.account_id=actor AND cs.state='active'
      ) THEN
        RAISE EXCEPTION 'space frozen' USING ERRCODE='42501';
      END IF;
      new_status := 'pending';
    ELSE
      new_status := 'confirmed';
    END IF;
    UPDATE budget_savings.expenses SET
      status = new_status,
      split_config = coalesce(party_res->'split', '{}'::jsonb) || jsonb_build_object(
        'participants', coalesce(q->'participants', '[]'::jsonb),
        'remainderAssignee', rem_assignee
      ),
      confirmed_at = CASE WHEN new_status='confirmed' THEN clock_timestamp() ELSE NULL END
      WHERE id=exp_id;
    IF NOT is_draft THEN
      INSERT INTO budget_savings.expense_approvals(expense_id, beneficiary_id, expense_version, decision, decided_at)
      SELECT exp_id, al.account_id, 1,
        CASE WHEN al.account_id=actor THEN 'approved' ELSE 'pending' END,
        CASE WHEN al.account_id=actor THEN clock_timestamp() ELSE NULL END
      FROM budget_savings.expense_allocations al WHERE al.expense_id=exp_id
      ON CONFLICT DO NOTHING;
    END IF;
    INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason, before_value, after_value)
      VALUES (cmd, exp_id, actor, op, coalesce(nullif(p_reason,''), op), NULL,
        jsonb_build_object('title', ttl, 'amount', amt::text, 'currency', curr, 'status', new_status, 'version', 1));
    RETURN exp_id;
  END IF;

  SELECT * INTO r FROM account_platform.resources WHERE id=exp_id AND module='M07'
    AND kind='expense' AND deleted_at IS NULL FOR UPDATE;
  IF NOT FOUND OR app_internal.can_read_resource(h, exp_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  SELECT * INTO STRICT e FROM budget_savings.expenses WHERE id=exp_id FOR UPDATE;
  SELECT * INTO g FROM account_platform.resource_grants WHERE resource_id=exp_id AND revoked_at IS NULL FOR SHARE;
  IF r.version IS DISTINCT FROM (q->>'version')::bigint THEN
    RAISE EXCEPTION 'stale version' USING ERRCODE='40001';
  END IF;
  prior := jsonb_build_object('title', e.title, 'amount', e.amount::text, 'currency', e.currency,
    'status', e.status, 'splitMethod', e.split_method, 'version', r.version);

  IF op IN ('expense.approve','expense.reject') THEN
    -- D08 / AC-M07-75: Only the beneficiary themselves may approve/reject their obligation.
    SELECT * INTO ap FROM budget_savings.expense_approvals
      WHERE expense_id=exp_id AND beneficiary_id=actor AND expense_version=r.version AND decision='pending'
      FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    IF g.id IS NOT NULL AND actor <> r.owner_id THEN
      PERFORM 1 FROM account_platform.couple_spaces WHERE id=g.space_id AND state='active' FOR SHARE;
      IF NOT FOUND THEN RAISE EXCEPTION 'space frozen' USING ERRCODE='42501'; END IF;
    END IF;
    IF op = 'expense.reject' THEN
      UPDATE budget_savings.expense_approvals SET decision='rejected', reason=p_reason, decided_at=clock_timestamp()
        WHERE id=ap.id;
      UPDATE budget_savings.expenses SET status='rejected', updated_at=clock_timestamp() WHERE id=exp_id;
    ELSE
      UPDATE budget_savings.expense_approvals SET decision='approved', reason=p_reason, decided_at=clock_timestamp()
        WHERE id=ap.id;
      SELECT count(*) INTO pending_others FROM budget_savings.expense_approvals
        WHERE expense_id=exp_id AND expense_version=r.version AND decision<>'approved';
      IF pending_others = 0 THEN
        UPDATE budget_savings.expenses SET status='confirmed', confirmed_at=clock_timestamp(), updated_at=clock_timestamp()
          WHERE id=exp_id;
      END IF;
    END IF;
    UPDATE account_platform.resources SET version=version+1 WHERE id=exp_id RETURNING version INTO new_ver;
    -- Carry forward approvals only when moving to final confirmed/rejected? No: version bump marks decision.
    INSERT INTO budget_savings.expense_approvals(expense_id, beneficiary_id, expense_version, decision, reason, decided_at, grant_id)
    SELECT expense_id, beneficiary_id, new_ver, decision, reason, decided_at, grant_id
    FROM budget_savings.expense_approvals WHERE expense_id=exp_id AND expense_version=r.version;
    INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason, before_value, after_value)
      VALUES (cmd, exp_id, actor, op, coalesce(nullif(p_reason,''), op), prior,
        jsonb_build_object('status', (SELECT status FROM budget_savings.expenses WHERE id=exp_id), 'version', new_ver));
    RETURN exp_id;
  END IF;

  IF actor <> r.owner_id AND (g.grantee_id IS DISTINCT FROM actor OR g.role IS DISTINCT FROM 'editor'
      OR op NOT IN ('expense.edit','expense.source.link','expense.source.unlink','expense.receipt.link','expense.receipt.unlink')) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  IF g.id IS NOT NULL AND op <> 'expense.revoke' THEN
    PERFORM 1 FROM account_platform.couple_spaces WHERE id=g.space_id AND state='active' FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'space frozen' USING ERRCODE='42501'; END IF;
  END IF;

  IF op = 'expense.grant' THEN
    IF g.id IS NOT NULL THEN RAISE EXCEPTION 'already shared' USING ERRCODE='40001'; END IF;
    SELECT * INTO opt FROM app_internal.resource_sharing_options(h, exp_id)
      WHERE role=q->>'role' AND space_id=(q->>'space')::uuid AND recipient_id=(q->>'recipient')::uuid;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    PERFORM app_internal.issue_resource_grant(h, gen_random_uuid(), exp_id, opt.space_id, opt.recipient_id, opt.role, r.version, true);
    UPDATE budget_savings.expense_approvals SET grant_id=(
      SELECT id FROM account_platform.resource_grants WHERE resource_id=exp_id AND revoked_at IS NULL LIMIT 1
    ) WHERE expense_id=exp_id AND expense_version=r.version AND beneficiary_id=opt.recipient_id;
    new_ver := r.version + 1;
    INSERT INTO budget_savings.expense_approvals(expense_id, beneficiary_id, expense_version, decision, reason, decided_at, grant_id)
    SELECT expense_id, beneficiary_id, new_ver, decision, reason, decided_at, grant_id
    FROM budget_savings.expense_approvals WHERE expense_id=exp_id AND expense_version=r.version
    ON CONFLICT DO NOTHING;
  ELSIF op = 'expense.revoke' THEN
    IF g.id IS NULL OR g.id IS DISTINCT FROM (q->>'grant')::uuid THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    PERFORM app_internal.revoke_resource_grant(h, gen_random_uuid(), exp_id, g.id, r.version, true);
    new_ver := r.version + 1;
  ELSIF op IN ('expense.edit','expense.submit') THEN
    IF e.status = 'void' THEN RAISE EXCEPTION 'expense voided' USING ERRCODE='22023'; END IF;
    ttl := btrim(coalesce(q->>'title', e.title));
    IF ttl = '' THEN RAISE EXCEPTION 'title required' USING ERRCODE='22023'; END IF;
    curr := coalesce(nullif(q->>'currency',''), e.currency);
    amt := CASE WHEN q ? 'amount' THEN budget_savings.amount(q->'amount', curr) ELSE e.amount END;
    IF amt <= 0 THEN RAISE EXCEPTION 'invalid amount' USING ERRCODE='22023'; END IF;
    dt := coalesce((q->>'spentOn')::date, e.spent_on);
    cat_ref := CASE WHEN q ? 'categoryId' THEN nullif(q->>'categoryId','')::uuid ELSE e.category_id END;
    split_m := coalesce(nullif(q->>'splitMethod',''), e.split_method);
    is_draft := CASE WHEN op='expense.submit' THEN false ELSE coalesce((q->>'draft')::boolean, e.status='draft') END;
    IF cat_ref IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM budget_savings.categories c WHERE c.id=cat_ref AND (c.is_builtin OR c.owner_id=r.owner_id) AND NOT c.is_archived
    ) THEN RAISE EXCEPTION 'invalid category' USING ERRCODE='22023'; END IF;
    UPDATE budget_savings.expenses SET
      title=ttl, amount=amt, currency=curr, spent_on=dt, category_id=cat_ref,
      notes=coalesce(q->>'notes', e.notes), split_method=split_m, updated_at=clock_timestamp()
      WHERE id=exp_id;
    IF q ? 'payments' OR q ? 'participants' OR op = 'expense.submit' THEN
      party_res := budget_savings.sync_expense_parties(
        exp_id, r.owner_id, amt, curr,
        CASE WHEN q ? 'payments' THEN q->'payments' ELSE (
          SELECT coalesce(jsonb_agg(jsonb_build_object('accountId',p.payer_id,'amount',p.amount::text)),'[]'::jsonb)
          FROM budget_savings.expense_payments p WHERE p.expense_id=exp_id) END,
        split_m,
        CASE WHEN q ? 'participants' THEN q->'participants' ELSE (
          SELECT coalesce(jsonb_agg(jsonb_build_object('accountId',al.account_id,'value',al.amount::text)),'[]'::jsonb)
          FROM budget_savings.expense_allocations al WHERE al.expense_id=exp_id) END,
        CASE WHEN q ? 'remainderAssignee' THEN rem_assignee ELSE nullif(e.split_config->>'remainderAssignee','')::uuid END,
        is_draft
      );
      other_count := (party_res->>'otherCount')::integer;
      UPDATE budget_savings.expenses SET split_config = coalesce(party_res->'split', '{}'::jsonb) || jsonb_build_object(
        'participants', CASE WHEN q ? 'participants' THEN q->'participants' ELSE coalesce(e.split_config->'participants','[]'::jsonb) END,
        'remainderAssignee', CASE WHEN q ? 'remainderAssignee' THEN rem_assignee ELSE nullif(e.split_config->>'remainderAssignee','')::uuid END
      ) WHERE id=exp_id;
    ELSE
      SELECT count(*) INTO other_count FROM budget_savings.expense_allocations
        WHERE expense_id=exp_id AND account_id<>r.owner_id;
    END IF;
    UPDATE account_platform.resources SET version=version+1 WHERE id=exp_id RETURNING version INTO new_ver;
    IF is_draft THEN
      new_status := 'draft';
    ELSIF other_count > 0 THEN
      -- Any financial edit invalidates old partner approvals for the new version (BR-M07-76, AC-M07-13).
      new_status := 'pending';
      INSERT INTO budget_savings.expense_approvals(expense_id, beneficiary_id, expense_version, decision, decided_at, grant_id)
      SELECT exp_id, al.account_id, new_ver,
        CASE WHEN al.account_id=actor THEN 'approved' ELSE 'pending' END,
        CASE WHEN al.account_id=actor THEN clock_timestamp() ELSE NULL END,
        CASE WHEN al.account_id=g.grantee_id THEN g.id ELSE NULL END
      FROM budget_savings.expense_allocations al WHERE al.expense_id=exp_id;
    ELSE
      new_status := 'confirmed';
    END IF;
    UPDATE budget_savings.expenses SET status=new_status,
      confirmed_at = CASE WHEN new_status='confirmed' THEN clock_timestamp() ELSE confirmed_at END
      WHERE id=exp_id;
  ELSIF op = 'expense.receipt.link' THEN
    IF media_id IS NULL OR NOT EXISTS (
      SELECT 1 FROM media_library.media m JOIN account_platform.resources mr ON mr.id=m.id
      WHERE m.id=media_id AND mr.module='M02' AND mr.deleted_at IS NULL AND app_internal.can_read_resource(h, media_id)
    ) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    UPDATE budget_savings.expenses SET receipt_media_id=media_id, updated_at=clock_timestamp() WHERE id=exp_id;
    INSERT INTO media_library.media_usage_links(
      id, media_id, consumer_module, consumer_resource_id, placement_id, usage_type, created_by
    ) VALUES (gen_random_uuid(), media_id, 'M07', exp_id, exp_id, 'receipt', actor)
    ON CONFLICT DO NOTHING;
    UPDATE account_platform.resources SET version=version+1 WHERE id=exp_id RETURNING version INTO new_ver;
  ELSIF op = 'expense.receipt.unlink' THEN
    UPDATE media_library.media_usage_links SET revoked_at=clock_timestamp(), revoked_by=actor
      WHERE consumer_module='M07' AND consumer_resource_id=exp_id AND usage_type='receipt' AND revoked_at IS NULL;
    UPDATE budget_savings.expenses SET receipt_media_id=NULL, updated_at=clock_timestamp() WHERE id=exp_id;
    UPDATE account_platform.resources SET version=version+1 WHERE id=exp_id RETURNING version INTO new_ver;
  ELSIF op = 'expense.source.link' THEN
    SELECT sr.kind INTO src_kind FROM account_platform.resources sr
      WHERE sr.id=src_id AND sr.deleted_at IS NULL AND app_internal.can_read_resource(h, src_id)
        AND sr.kind IN ('visit','place','trip','event','activity','booking');
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    INSERT INTO budget_savings.expense_sources(expense_id, source_id, source_kind, linked_by)
      VALUES (exp_id, src_id, src_kind, actor) ON CONFLICT DO NOTHING;
    UPDATE account_platform.resources SET version=version+1 WHERE id=exp_id RETURNING version INTO new_ver;
  ELSIF op = 'expense.source.unlink' THEN
    DELETE FROM budget_savings.expense_sources WHERE expense_id=exp_id AND source_id=src_id;
    UPDATE account_platform.resources SET version=version+1 WHERE id=exp_id RETURNING version INTO new_ver;
  ELSE
    RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
  END IF;

  INSERT INTO budget_savings.history(command_id, resource_id, actor_id, action, reason, before_value, after_value)
    VALUES (cmd, exp_id, actor, op, coalesce(nullif(p_reason,''), op), prior,
      jsonb_build_object('status', (SELECT status FROM budget_savings.expenses WHERE id=exp_id),
        'amount', (SELECT amount::text FROM budget_savings.expenses WHERE id=exp_id),
        'version', coalesce(new_ver, r.version+1)));
  RETURN exp_id;
END $$;

ALTER FUNCTION app_internal.read_budget_savings(text, jsonb) RENAME TO read_budget_savings_0358;
CREATE FUNCTION app_internal.read_budget_savings(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  v text := q->>'view';
  result jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF v = 'context' THEN
    RETURN jsonb_build_object(
      'actorId', actor,
      'partner', (
        SELECT jsonb_build_object(
          'id', pm.account_id,
          'spaceId', cs.id,
          'spaceState', cs.state,
          'name', coalesce(nullif(btrim(pr.display_name),''), 'Người đồng hành')
        )
        FROM account_platform.couple_memberships am
        JOIN account_platform.couple_spaces cs ON cs.id=am.space_id
        JOIN account_platform.couple_memberships pm ON pm.space_id=cs.id AND pm.account_id<>actor
        LEFT JOIN account_platform.profiles pr ON pr.user_id=pm.account_id
        WHERE am.account_id=actor
        ORDER BY (cs.state='active') DESC, cs.created_at DESC
        LIMIT 1
      )
    );
  ELSIF v = 'categories' THEN
    RETURN coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', c.id, 'label', c.label, 'isBuiltin', c.is_builtin, 'isArchived', c.is_archived
      ) ORDER BY c.is_builtin DESC, c.label)
      FROM budget_savings.categories c
      WHERE (c.is_builtin OR c.owner_id=actor)
    ), '[]');
  ELSIF v = 'split_preview' THEN
    RETURN budget_savings.compute_split(
      budget_savings.amount(q->'amount', q->>'currency'),
      q->>'currency',
      coalesce(nullif(q->>'splitMethod',''),'equal'),
      q->'participants',
      nullif(q->>'remainderAssignee','')::uuid
    );
  ELSIF v = 'source_options' THEN
    RETURN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', r.id, 'kind', r.kind, 'module', r.module) ORDER BY r.module, r.kind, r.created_at DESC)
      FROM account_platform.resources r
      WHERE r.deleted_at IS NULL AND r.kind IN ('visit','place','trip','event','activity','booking')
        AND app_internal.can_read_resource(h, r.id)
    ), '[]');
  ELSIF v = 'expenses' THEN
    SELECT coalesce(jsonb_agg(budget_savings.expense_details(h, e) ORDER BY e.spent_on DESC, e.updated_at DESC, e.id DESC), '[]')
      INTO result
      FROM budget_savings.expenses e
      JOIN account_platform.resources r ON r.id=e.id
      WHERE r.deleted_at IS NULL AND app_internal.can_read_resource(h, e.id)
        AND (q->>'id' IS NULL OR e.id=(q->>'id')::uuid)
        AND (q->>'spaceId' IS NULL OR e.space_id=(q->>'spaceId')::uuid)
        AND (q->>'status' IS NULL OR e.status=q->>'status')
        AND (q->>'currency' IS NULL OR e.currency=q->>'currency')
        AND (q->>'categoryId' IS NULL OR e.category_id=(q->>'categoryId')::uuid);
    IF q->>'id' IS NOT NULL AND result='[]'::jsonb THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    RETURN result;
  END IF;
  RETURN app_internal.read_budget_savings_0358(h, q);
END $$;

ALTER FUNCTION app_internal.write_budget_savings(text, uuid, jsonb) RENAME TO write_budget_savings_0358;
CREATE FUNCTION app_internal.write_budget_savings(h text, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  target uuid;
  prior app_internal.command_receipts;
  fingerprint text := encode(sha256(convert_to(q::text,'UTF8')),'hex');
  op text := q->>'op';
BEGIN
  IF op IS NOT NULL AND op NOT LIKE 'expense.%' AND op NOT LIKE 'category.%' THEN
    RETURN app_internal.write_budget_savings_0358(h, cmd, q);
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
    IF op NOT LIKE 'category.%' AND app_internal.can_read_resource(h, prior.result_ref) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF op LIKE 'category.%' THEN
    target := budget_savings.change_category(actor, q);
  ELSE
    target := budget_savings.change_expense(h, actor, cmd, q);
  END IF;
  IF app_internal.session_actor(h) IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES (actor, cmd, 'M07', op, fingerprint, target);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M07', op, target);
  RETURN target;
EXCEPTION
  WHEN data_exception OR check_violation OR not_null_violation THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA budget_savings FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_budget_savings(text,jsonb),
  app_internal.write_budget_savings(text,uuid,jsonb),
  app_internal.read_budget_savings_0358(text,jsonb),
  app_internal.write_budget_savings_0358(text,uuid,jsonb) FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.read_budget_savings_0358(text,jsonb),
      app_internal.write_budget_savings_0358(text,uuid,jsonb) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.read_budget_savings(text,jsonb),
      app_internal.write_budget_savings(text,uuid,jsonb) TO ourspace_runtime;
  END IF;
END $$;
