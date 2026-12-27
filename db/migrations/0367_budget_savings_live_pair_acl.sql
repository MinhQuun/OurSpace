-- REV-0083 / OP-03. A space can still be active while a member is already deleted.
-- Recheck both accounts, including for owner reads and previously issued files.
CREATE FUNCTION budget_savings.members_active(pair_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT count(*)=2 FROM account_platform.couple_memberships m
    JOIN account_platform.accounts a ON a.id=m.account_id AND a.state='active'
    WHERE m.space_id=pair_id
$$;

CREATE FUNCTION budget_savings.shared_export_allowed(actor uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT EXISTS (SELECT FROM account_platform.couple_memberships m
    JOIN account_platform.couple_spaces cs ON cs.id=m.space_id AND cs.state='active'
    WHERE m.account_id=actor AND budget_savings.members_active(cs.id))
$$;
REVOKE ALL ON FUNCTION budget_savings.members_active(uuid),
  budget_savings.shared_export_allowed(uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION budget_savings.reconciliation_open(pair_id uuid,confirmed timestamptz)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
 SELECT EXISTS (SELECT FROM account_platform.couple_spaces cs WHERE cs.id=pair_id AND
   budget_savings.members_active(pair_id) AND
   (cs.state='active' OR (cs.state IN ('disconnecting','frozen') AND EXISTS (
     SELECT FROM account_platform.space_disconnects d WHERE d.space_id=pair_id
       AND d.initiated_at>confirmed AND d.processing_until>statement_timestamp()
       AND d.initiated_at+interval '30 days'>statement_timestamp()))))
$$;

-- Preserve the M10 read gate for every other module. For M07, a current grant
-- marks a shared record even when the requester owns the underlying resource.
CREATE OR REPLACE FUNCTION app_internal.can_read_resource(p_session_hash text, p_resource uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM account_platform.resources r
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
    WHERE r.id=p_resource AND caller.actor IS NOT NULL
      AND r.deleted_at IS NULL AND r.access_mode='standard'
      AND (r.module<>'M07' OR NOT EXISTS (
        SELECT FROM account_platform.resource_grants mg
        WHERE mg.resource_id=r.id AND mg.revoked_at IS NULL
          AND NOT budget_savings.reconciliation_open(mg.space_id,
            CASE WHEN r.kind='expense' THEN (
              SELECT e.confirmed_at FROM budget_savings.expenses e WHERE e.id=r.id AND e.status='confirmed'
            ) ELSE '-infinity'::timestamptz END)
      ))
      AND (r.owner_id=caller.actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id
        LEFT JOIN account_platform.space_disconnects d ON d.space_id=s.id
        WHERE g.resource_id=r.id AND g.grantee_id=caller.actor AND g.revoked_at IS NULL
          -- Contributor scope requires a domain resolver; never assume whole-object read.
          AND g.role IN ('viewer','commenter','editor')
          AND (s.state='active' OR (s.state IN ('disconnecting','frozen')
            AND d.processing_until>statement_timestamp()))
      ))
  );
$function$;

CREATE OR REPLACE FUNCTION app_internal.read_budget_savings_0362(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  v text := q->>'view';
  requested text;
  original jsonb;
  rows_json jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF q->>'spaceId' IS NOT NULL AND app_internal.can_read_resource(h,(q->>'spaceId')::uuid) IS NOT TRUE THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  IF v='context' THEN
    rows_json:=app_internal.read_budget_savings_0361(h,q);
    IF NOT budget_savings.reconciliation_open((rows_json#>>'{partner,spaceId}')::uuid,'-infinity'::timestamptz) THEN
      RETURN rows_json || jsonb_build_object('partner',NULL);
    END IF;
    RETURN rows_json;
  END IF;
  IF v='download' THEN
    SELECT j.scope,x.manifest INTO requested,original
      FROM account_platform.export_jobs j JOIN budget_savings.export_requests x ON x.job_id=j.id
      WHERE j.id=(q->>'id')::uuid AND j.account_id=actor AND j.status='completed';
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF requested='shared' AND NOT budget_savings.shared_export_allowed(actor) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    SELECT coalesce(jsonb_agg(item ORDER BY item->>'kind',item->>'id'),'[]') INTO rows_json
      FROM budget_savings.export_rows(h,requested) WHERE original ? fingerprint;
    IF jsonb_array_length(rows_json)<>jsonb_array_length(original) THEN
      RAISE EXCEPTION 'forbidden: scope changed' USING ERRCODE='42501';
    END IF;
    RETURN jsonb_build_object('schema','ourspace.m07.v1','scope',requested,
      'exportedAt',statement_timestamp(),'items',rows_json);
  ELSIF v='workspace' THEN
    RETURN app_internal.read_budget_savings_0361(h,q) || jsonb_build_object(
      'trash',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'id',ti.id,'title',ti.title_key,'expiresAt',ti.expires_at) ORDER BY ti.trashed_at DESC)
        FROM account_platform.trashed_items ti WHERE ti.source_module='M07' AND ti.source_type='expense'
        AND ti.owner_id=actor AND ti.state='trashed' AND ti.expires_at>statement_timestamp()),'[]'),
      'exports',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'id',j.id,'scope',j.scope,'createdAt',j.created_at) ORDER BY j.created_at DESC,j.id)
        FROM account_platform.export_jobs j JOIN budget_savings.export_requests x ON x.job_id=j.id
        WHERE j.account_id=actor AND j.status='completed'
        AND (j.scope='personal' OR budget_savings.shared_export_allowed(actor))),'[]'),
      'permissions',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'id',g.resource_id,'grant',g.id,'revision',p.revision,'allowed',coalesce(p.allowed,false)) ORDER BY g.id)
        FROM account_platform.resources r JOIN account_platform.resource_grants g ON g.resource_id=r.id
        JOIN account_platform.couple_spaces cs ON cs.id=g.space_id AND cs.state='active'
        LEFT JOIN budget_savings.export_permissions p ON p.grant_id=g.id
        WHERE r.module='M07' AND r.owner_id=actor AND r.deleted_at IS NULL AND g.revoked_at IS NULL
          AND app_internal.can_read_resource(h,r.id)),'[]')
    );
  END IF;
  RETURN app_internal.read_budget_savings_0361(h,q);
END $$;

CREATE OR REPLACE FUNCTION budget_savings.check_space_policy(
  p_space_id uuid,
  p_allow_legacy boolean
)
RETURNS void LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  cs account_platform.couple_spaces;
  disc account_platform.space_disconnects;
  live_members integer;
BEGIN
  -- Serialize with account state changes, including the FX creation path.
  PERFORM a.id FROM account_platform.couple_memberships m
    JOIN account_platform.accounts a ON a.id=m.account_id AND a.state='active'
    WHERE m.space_id=p_space_id ORDER BY a.id FOR SHARE OF a;
  GET DIAGNOSTICS live_members = ROW_COUNT;
  IF live_members<>2 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  SELECT * INTO cs FROM account_platform.couple_spaces WHERE id=p_space_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF cs.state = 'active' THEN RETURN; END IF;
  IF cs.state IN ('closed','archived') THEN
    RAISE EXCEPTION 'policy_blocked: OP-03 closed space' USING ERRCODE='42501';
  END IF;
  -- disconnecting or frozen: DEC-03.A1 allows 30-day legacy reconciliation only.
  SELECT * INTO disc FROM account_platform.space_disconnects
    WHERE space_id=p_space_id ORDER BY initiated_at DESC LIMIT 1;
  IF disc.initiated_at IS NULL OR clock_timestamp()>=disc.processing_until OR clock_timestamp() >= disc.initiated_at + interval '30 days' THEN
    RAISE EXCEPTION 'policy_blocked: OP-03 grace window expired' USING ERRCODE='42501';
  END IF;
  IF NOT p_allow_legacy THEN
    RAISE EXCEPTION 'space frozen' USING ERRCODE='42501';
  END IF;
END $$;

-- Lock the two users and the space without upgrading an existing share lock.
CREATE FUNCTION budget_savings.require_active_pair(pair_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE live_members integer;
BEGIN
  PERFORM a.id FROM account_platform.couple_spaces cs
    JOIN account_platform.couple_memberships m ON m.space_id=cs.id
    JOIN account_platform.accounts a ON a.id=m.account_id AND a.state='active'
    WHERE cs.id=pair_id AND cs.state='active' ORDER BY a.id FOR SHARE OF cs,a;
  GET DIAGNOSTICS live_members = ROW_COUNT;
  IF live_members<>2 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
END $$;
REVOKE ALL ON FUNCTION budget_savings.require_active_pair(uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION budget_savings.change_expense(h text,actor uuid,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text := q->>'op';
  target uuid := (q->>'id')::uuid;
  receipt_id uuid;
BEGIN
  IF op IN ('expense.receipt.unlink','expense.submit') AND target IS NOT NULL THEN
    PERFORM 1 FROM account_platform.resources
      WHERE id=target AND module='M07' AND kind='expense' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR app_internal.can_read_resource(h,target) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
  END IF;
  IF op='expense.submit' AND NOT q ?| ARRAY['payments','participants'] THEN
    -- A draft can outlive a grant. Revalidate the original parties and the
    -- original percentage/weight inputs, never the computed monetary shares.
    SELECT q || jsonb_build_object(
      'participants',e.split_config->'participants',
      'payments',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'accountId',p.payer_id,'amount',round(p.amount,budget_savings.currency_scale(e.currency))::text)
        ORDER BY p.payer_id) FROM budget_savings.expense_payments p WHERE p.expense_id=e.id),'[]'::jsonb)
    ) INTO STRICT q FROM budget_savings.expenses e WHERE e.id=target FOR UPDATE;
  ELSIF op='expense.receipt.unlink' AND target IS NOT NULL THEN
    SELECT receipt_media_id INTO receipt_id FROM budget_savings.expenses WHERE id=target FOR UPDATE;
    IF receipt_id IS NOT NULL AND app_internal.can_read_resource(h,receipt_id) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
  END IF;
  RETURN budget_savings.change_expense_0363(h,actor,cmd,q);
END $$;

CREATE OR REPLACE FUNCTION budget_savings.change_category(actor uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  item uuid;
  pair_id uuid;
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
    -- Category ownership alone cannot authorize rewriting a closed shared record.
    FOR item IN
      SELECT e.id FROM budget_savings.expenses e
        JOIN account_platform.resources r ON r.id=e.id
        WHERE r.owner_id=actor AND r.deleted_at IS NULL AND r.access_mode='standard'
          AND e.category_id=cat_id
        ORDER BY e.id FOR UPDATE OF r
    LOOP
      SELECT g.space_id INTO pair_id FROM account_platform.resource_grants g
        WHERE g.resource_id=item AND g.revoked_at IS NULL;
      IF FOUND THEN
        IF NOT EXISTS(SELECT FROM account_platform.couple_spaces cs WHERE cs.id=pair_id
            AND cs.state='active' AND budget_savings.members_active(cs.id)) THEN
          CONTINUE;
        END IF;
        PERFORM budget_savings.require_active_pair(pair_id);
      END IF;
      UPDATE budget_savings.expenses SET category_id=target_id,updated_at=clock_timestamp()
        WHERE id=item AND category_id=cat_id;
    END LOOP;
    RETURN cat_id;
  END IF;
  RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
END $$;

CREATE OR REPLACE FUNCTION budget_savings.fund_details(h text, f budget_savings.funds)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT budget_savings.summary(f) || jsonb_build_object(
    'id',f.id,'title',f.title,'spaceId',CASE WHEN app_internal.can_read_resource(h,f.space_id) THEN f.space_id END,'opening',f.opening::text,'deadline',f.deadline,
    'version',r.version,'owner',r.owner_id=a.actor,
    'editable',r.owner_id=a.actor OR coalesce(g.role='editor',false),
    'shared',g.id IS NOT NULL,'grantId',CASE WHEN r.owner_id=a.actor THEN g.id END,
    'partner',CASE WHEN r.owner_id=a.actor AND g.id IS NULL THEN (
      SELECT jsonb_build_object('recipient',recipient_id,'space',space_id,'name',recipient_name)
      FROM app_internal.resource_sharing_options(h,f.id) WHERE role='editor' LIMIT 1) END,
    'contributorTotals',coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'mine', c.requested_by=a.actor,
        'contributed', c.contributed::text,
        'withdrawn', c.withdrawn::text,
        'adjusted', c.adjusted::text
      ) ORDER BY (c.requested_by=a.actor) DESC)
      FROM (
        SELECT requested_by,
          coalesce(sum(CASE WHEN kind='contribution' THEN amount ELSE 0 END),0) AS contributed,
          coalesce(sum(CASE WHEN kind='withdrawal' THEN -amount ELSE 0 END),0) AS withdrawn,
          coalesce(sum(CASE WHEN kind='adjustment' THEN amount ELSE 0 END),0) AS adjusted
        FROM budget_savings.movements
        WHERE fund_id=f.id AND decision='confirmed' AND kind<>'target'
        GROUP BY requested_by
      ) c
    ),'[]'),
    'movements',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'id',m.id,'kind',m.kind,'amount',m.amount::text,'reason',m.reason,
      'at',m.created_at,'decision',m.decision,'decidedAt',m.decided_at,
      'mine',m.requested_by=a.actor,'canConfirm',m.approver=a.actor AND m.grant_id IS NOT DISTINCT FROM g.id,
      'reversesMovementId',m.reverses_movement_id,
      'expense',CASE WHEN app_internal.can_read_resource(h,m.expense_id) THEN m.expense_id END
    ) ORDER BY m.created_at DESC, m.id DESC) FROM budget_savings.movements m WHERE m.fund_id=f.id),'[]'),
    'history',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'commandId',e.command_id,'action',e.action,'at',e.recorded_at,'mine',e.actor_id=a.actor,'reason',e.reason,
      'before',coalesce(e.before_value->>'target',e.before_value->>'state'),
      'after',coalesce(e.after_value->>'target',e.after_value->>'state')
    ) ORDER BY e.recorded_at DESC, e.command_id DESC) FROM budget_savings.history e WHERE e.resource_id=f.id
      AND e.action IN ('fund.create','fund.state','fund.confirm','fund.reject','fund.cancel','fund.grant','fund.revoke','fund.correct_movement')),'[]')
  )
  FROM account_platform.resources r CROSS JOIN (SELECT app_internal.session_actor(h) actor) a
  LEFT JOIN account_platform.resource_grants g ON g.resource_id=r.id AND g.revoked_at IS NULL
  WHERE r.id=f.id AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,r.id)
$$;

CREATE OR REPLACE FUNCTION budget_savings.change_fund(h text,actor uuid,cmd uuid,q jsonb)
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
    IF NOT FOUND OR app_internal.can_read_resource(h,fund_key) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    IF EXISTS (
      SELECT 1 FROM budget_savings.movements
      WHERE fund_id=fund_key AND reverses_movement_id=orig_id AND decision IN ('pending','confirmed')
    ) THEN
      RAISE EXCEPTION 'conflict: movement already reversed' USING ERRCODE='40001';
    END IF;
  ELSIF op='fund.confirm' AND fund_key IS NOT NULL AND orig_id IS NOT NULL THEN
    PERFORM 1 FROM account_platform.resources
      WHERE id=fund_key AND module='M07' AND kind='fund' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR app_internal.can_read_resource(h,fund_key) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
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

-- All paths, including retries, must still be visible at the end of this command.
-- A failure rolls back the delegated mutation, receipt and audit atomically.
CREATE FUNCTION budget_savings.check_command_result(h text, actor uuid, q jsonb, result_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text:=q->>'op';
  resource_id_to_check uuid:=result_id;
  linked_space uuid;
  party uuid;
  template_data jsonb;
BEGIN
  IF op IN ('fund.create','expense.create','budget.create','budget.edit')
      AND nullif(q->>'spaceId','') IS NOT NULL THEN
    IF app_internal.can_read_resource(h,(q->>'spaceId')::uuid) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    SELECT g.space_id INTO linked_space FROM account_platform.resource_grants g
      WHERE g.resource_id=(q->>'spaceId')::uuid AND g.revoked_at IS NULL;
    IF FOUND THEN PERFORM budget_savings.require_active_pair(linked_space); END IF;
  END IF;
  IF op LIKE 'settlement.%' THEN
    IF NOT EXISTS(SELECT FROM budget_savings.settlements s
        WHERE s.id=result_id AND budget_savings.settlement_visible(h,s)) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    RETURN;
  ELSIF op LIKE 'refund.%' OR op LIKE 'adjustment.%' THEN
    SELECT expense_id INTO resource_id_to_check FROM budget_savings.change_context WHERE change_id=result_id;
  ELSIF op IN ('recurring.confirm','recurring.skip','recurring.generate') THEN
    SELECT rule_id,template INTO resource_id_to_check,template_data
      FROM budget_savings.recurring_candidates
      WHERE id=CASE WHEN op='recurring.generate' THEN result_id ELSE (q->>'id')::uuid END;
    IF op='recurring.confirm' AND app_internal.can_read_resource(h,result_id) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
  ELSIF op IN ('recurring.create','recurring.edit') THEN
    SELECT template INTO template_data FROM budget_savings.recurring_rules WHERE id=result_id;
  ELSIF op LIKE 'category.%' OR op='fx.save' THEN
    RETURN;
  END IF;
  IF app_internal.can_read_resource(h,resource_id_to_check) IS NOT TRUE THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  SELECT g.space_id INTO linked_space FROM account_platform.resource_grants g
    WHERE g.resource_id=resource_id_to_check AND g.revoked_at IS NULL;
  IF FOUND THEN PERFORM budget_savings.require_active_pair(linked_space); END IF;
  IF template_data IS NOT NULL AND op<>'recurring.skip' THEN
    FOR party IN SELECT DISTINCT (x->>'accountId')::uuid
      FROM jsonb_array_elements((template_data->'participants') || (template_data->'payments')) x
      WHERE (x->>'accountId')::uuid IS DISTINCT FROM actor
    LOOP
      SELECT m.space_id INTO linked_space FROM account_platform.couple_memberships m
        JOIN account_platform.couple_memberships p ON p.space_id=m.space_id AND p.account_id=party
        JOIN account_platform.couple_spaces cs ON cs.id=m.space_id AND cs.state='active'
        WHERE m.account_id=actor;
      PERFORM budget_savings.require_active_pair(linked_space);
    END LOOP;
  END IF;
END $$;
REVOKE ALL ON FUNCTION budget_savings.check_command_result(text,uuid,jsonb,uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.write_budget_savings(h text, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  target uuid;
  r account_platform.resources;
  before_change jsonb;
  after_change jsonb;
  requested text := q->>'scope';
  permission uuid;
  prior app_internal.command_receipts;
  fingerprint text := encode(sha256(convert_to(q::text,'UTF8')),'hex');
  op text := q->>'op';
BEGIN

  IF op IS NOT NULL AND op NOT IN ('expense.trash','expense.restore','export.create','export.permission') THEN
    target:=app_internal.write_budget_savings_0361(h, cmd, q);
    PERFORM budget_savings.check_command_result(h,actor,q,target);
    RETURN target;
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
  -- The command receipt does not authorize a new shared export after disconnect.
  IF op='export.create' AND requested='shared' THEN
    PERFORM 1 FROM account_platform.couple_spaces cs
      JOIN account_platform.couple_memberships m ON m.space_id=cs.id
      JOIN account_platform.couple_memberships peer ON peer.space_id=cs.id AND peer.account_id<>actor
      JOIN account_platform.accounts a ON a.id=peer.account_id
      WHERE m.account_id=actor AND cs.state='active' AND a.state='active'
      FOR SHARE OF cs,a;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  END IF;
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M07' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'different command' USING ERRCODE='40001';
    END IF;
    IF op='export.create' THEN
      PERFORM app_internal.read_budget_savings(h,jsonb_build_object('view','download','id',prior.result_ref));
    ELSIF op<>'expense.trash' AND app_internal.can_read_resource(h,prior.result_ref) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    RETURN prior.result_ref;
  END IF;


  IF op='export.create' THEN
    IF requested IS NULL OR requested NOT IN ('personal','shared') OR q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023';
    END IF;
    target := gen_random_uuid();
    INSERT INTO account_platform.export_jobs(id,account_id,scope,status,result_ref,completed_at)
      VALUES(target,actor,requested,'completed','m07.budget_savings:'||target,clock_timestamp());
    INSERT INTO budget_savings.export_requests(job_id,manifest)
      SELECT target,coalesce(jsonb_agg(x.fingerprint),'[]') FROM budget_savings.export_rows(h,requested) x;
  ELSIF op='expense.restore' THEN
    UPDATE account_platform.trashed_items SET state='restored'
      WHERE owner_id=actor AND source_module='M07' AND source_type='expense'
        AND id=(q->>'id')::uuid AND state='trashed' AND expires_at>clock_timestamp()
      RETURNING source_id INTO target;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  ELSE
    target := (q->>'id')::uuid;
    SELECT * INTO r FROM account_platform.resources WHERE module='M07' AND id=target
      AND owner_id=actor AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR app_internal.can_read_resource(h,target) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    IF r.version IS DISTINCT FROM (q->>'version')::bigint THEN
      RAISE EXCEPTION 'stale version' USING ERRCODE='40001';
    END IF;
    IF op='export.permission' THEN
      SELECT g.id INTO permission FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces cs ON cs.id=g.space_id AND cs.state='active'
        WHERE g.id=(q->>'grant')::uuid AND g.resource_id=target AND g.revoked_at IS NULL FOR SHARE;
      IF NOT FOUND OR jsonb_typeof(q->'allowed') IS DISTINCT FROM 'boolean' THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
      END IF;
      IF (SELECT revision FROM budget_savings.export_permissions WHERE grant_id=permission)
         IS DISTINCT FROM (q->>'revision')::uuid THEN
        RAISE EXCEPTION 'stale version: export permission' USING ERRCODE='40001';
      END IF;
      before_change := jsonb_build_object('allowed',coalesce((
        SELECT allowed FROM budget_savings.export_permissions WHERE grant_id=permission),false));
      INSERT INTO budget_savings.export_permissions(grant_id,allowed) VALUES(permission,(q->>'allowed')::boolean)
        ON CONFLICT(grant_id) DO UPDATE SET allowed=excluded.allowed,revision=gen_random_uuid();
      after_change := jsonb_build_object('allowed',q->'allowed');
    ELSE
      IF r.kind<>'expense' OR nullif(btrim(q->>'reason'),'') IS NULL OR length(q->>'reason')>500 THEN
        RAISE EXCEPTION 'invalid deletion' USING ERRCODE='22023';
      END IF;
      IF EXISTS(SELECT FROM budget_savings.settlements WHERE expense_id=target)
        OR EXISTS(SELECT FROM budget_savings.expense_refunds WHERE expense_id=target)
        OR EXISTS(SELECT FROM budget_savings.expense_adjustments WHERE expense_id=target)
        OR EXISTS(SELECT FROM budget_savings.expenses e WHERE e.id=target AND e.status='confirmed' AND (
          EXISTS(SELECT FROM budget_savings.expense_payments WHERE expense_id=target AND payer_id<>actor)
          OR EXISTS(SELECT FROM budget_savings.expense_allocations WHERE expense_id=target AND account_id<>actor)))
      THEN RAISE EXCEPTION 'conflict: reconciliation required' USING ERRCODE='23505'; END IF;
      INSERT INTO account_platform.trashed_items(owner_id,source_module,source_type,source_id,title_key,expires_at)
        SELECT actor,'M07','expense',target,title,clock_timestamp()+interval '720 hours'
          FROM budget_savings.expenses WHERE id=target;
      IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
      UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp()
        WHERE resource_id=target AND revoked_at IS NULL;
      UPDATE account_platform.resources SET deleted_at=clock_timestamp(),version=version+1 WHERE id=target;
      before_change := jsonb_build_object('version',r.version,'deleted',false);
      after_change := jsonb_build_object('version',r.version+1,'deleted',true);
    END IF;
    INSERT INTO budget_savings.history(command_id,resource_id,actor_id,action,reason,before_value,after_value)
      VALUES(cmd,target,actor,op,coalesce(q->>'reason',op),before_change,after_change);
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
