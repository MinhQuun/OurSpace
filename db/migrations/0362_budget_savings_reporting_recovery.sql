-- M07 D28–30. No file or raw session data is stored. Only the owner can
-- authorize export of an individual shared record for an existing grant.
CREATE TABLE budget_savings.export_permissions (
  grant_id uuid PRIMARY KEY REFERENCES account_platform.resource_grants(id),
  revision uuid NOT NULL DEFAULT gen_random_uuid(),
  allowed boolean NOT NULL
);
CREATE TABLE budget_savings.export_requests (
  job_id uuid PRIMARY KEY REFERENCES account_platform.export_jobs(id),
  manifest jsonb NOT NULL
);
ALTER TABLE budget_savings.export_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE budget_savings.export_permissions FORCE ROW LEVEL SECURITY;
ALTER TABLE budget_savings.export_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE budget_savings.export_requests FORCE ROW LEVEL SECURITY;
REVOKE ALL ON budget_savings.export_permissions, budget_savings.export_requests FROM PUBLIC;

ALTER FUNCTION budget_savings.expense_details(text,budget_savings.expenses) RENAME TO expense_details_0361;
CREATE FUNCTION budget_savings.expense_details(h text, e budget_savings.expenses)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT budget_savings.expense_details_0361(h,e) || jsonb_build_object(
    'unavailableSourceCount',0,
    'spaceId',CASE WHEN app_internal.can_read_resource(h,e.space_id) THEN e.space_id END,
    'categoryId',cat.id,'categoryLabel',cat.label,
    'tripIds',coalesce((
      SELECT jsonb_agg(DISTINCT t.id ORDER BY t.id)
      FROM budget_savings.expense_sources s
      LEFT JOIN travel_planner.activities a ON a.id=s.source_id
      LEFT JOIN travel_planner.bookings b ON b.id=s.source_id
      JOIN travel_planner.trips t ON t.id IN (s.source_id,a.trip_id,b.trip_id)
      WHERE s.expense_id=e.id AND app_internal.can_read_resource(h,s.source_id)
        AND app_internal.can_read_resource(h,t.id)
    ),'[]')
  )
  FROM (SELECT app_internal.session_actor(h) actor) u
  LEFT JOIN budget_savings.categories cat ON cat.id=e.category_id AND (cat.is_builtin OR cat.owner_id=u.actor)
$$;

-- A restored record has the original ID and no inherited sharing. Both the
-- module and M10 Trash pass through this trigger, including the expiry sweep.
CREATE FUNCTION app_internal.apply_money_trash_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  cmd uuid := gen_random_uuid();
  rev bigint;
BEGIN
  IF OLD.state=NEW.state THEN RETURN NEW; END IF;
  IF OLD.state<>'trashed' OR NEW.state NOT IN ('restored','purged')
     OR (NEW.state='restored' AND clock_timestamp()>=OLD.expires_at)
     OR (NEW.state='purged' AND clock_timestamp()<greatest(OLD.expires_at,OLD.trashed_at+interval '720 hours')) THEN
    RAISE EXCEPTION 'invalid trash transition' USING ERRCODE='23505';
  END IF;
  SELECT version INTO rev FROM account_platform.resources
    WHERE id=OLD.source_id AND module='M07' AND kind='expense'
      AND owner_id=OLD.owner_id AND deleted_at IS NOT NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unavailable' USING ERRCODE='23505'; END IF;
  IF NEW.state='restored' THEN
    UPDATE account_platform.resources SET version=version+1,deleted_at=NULL WHERE id=OLD.source_id;
    UPDATE budget_savings.expenses SET updated_at=clock_timestamp() WHERE id=OLD.source_id;
    INSERT INTO budget_savings.expense_approvals(expense_id,beneficiary_id,expense_version,decision,reason,decided_at)
      SELECT expense_id,beneficiary_id,rev+1,decision,reason,decided_at
      FROM budget_savings.expense_approvals WHERE expense_id=OLD.source_id AND expense_version=rev-1;
  END IF;
  INSERT INTO budget_savings.history(command_id,resource_id,actor_id,action,reason,before_value,after_value)
    VALUES(cmd,OLD.source_id,OLD.owner_id,'trash.'||NEW.state,'M10 Trash',
      jsonb_build_object('state',OLD.state,'version',rev),
      jsonb_build_object('state',NEW.state,'version',CASE WHEN NEW.state='restored' THEN rev+1 ELSE rev END));
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(OLD.owner_id,cmd,'M07','trash.'||NEW.state,
      encode(sha256(convert_to(jsonb_build_array(OLD.id,NEW.state)::text,'UTF8')),'hex'),OLD.source_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),OLD.owner_id,cmd,'M07','trash.'||NEW.state,OLD.source_id);
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION app_internal.apply_money_trash_transition() FROM PUBLIC;
CREATE TRIGGER trashed_items_apply_money_transition AFTER UPDATE OF state ON account_platform.trashed_items
  FOR EACH ROW WHEN (OLD.source_module='M07' AND OLD.source_type='expense')
  EXECUTE FUNCTION app_internal.apply_money_trash_transition();

ALTER FUNCTION app_internal.read_budget_savings(text,jsonb) RENAME TO read_budget_savings_0361;
-- Each row is built from the actor's current projection. Never export account
-- IDs, receipt URLs, hidden sources, partner profiles or derived totals that
-- may include non-exportable expenses.
CREATE FUNCTION budget_savings.export_rows(h text, requested text)
RETURNS TABLE(item jsonb, fingerprint text)
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  WITH context AS MATERIALIZED (
    SELECT app_internal.read_budget_savings_0361(h,'{"view":"workspace"}') w,
           app_internal.session_actor(h) actor
  ), entries AS (
    SELECT group_name, entry, actor,
      CASE WHEN group_name IN ('refunds','adjustments','settlements')
        THEN (entry->>'expenseId')::uuid ELSE (entry->>'id')::uuid END parent
    FROM context CROSS JOIN unnest(ARRAY['expenses','funds','budgets','recurring','fxSnapshots',
      'refunds','adjustments','settlements']) group_name
    CROSS JOIN LATERAL jsonb_array_elements(w->group_name) entry
  ), eligible AS (
    SELECT group_name,entry,g.id grant_id,p.revision,
      CASE group_name
        WHEN 'expenses' THEN jsonb_build_object(
          'payments',(SELECT coalesce(jsonb_agg(x-'accountId'),'[]') FROM jsonb_array_elements(entry->'payments') x),
          'allocations',(SELECT coalesce(jsonb_agg(x-'accountId'),'[]') FROM jsonb_array_elements(entry->'allocations') x))
        WHEN 'funds' THEN jsonb_build_object('movements',(
          SELECT coalesce(jsonb_agg(x-'expense'-'canConfirm'),'[]') FROM jsonb_array_elements(entry->'movements') x))
        WHEN 'recurring' THEN jsonb_build_object('candidates',(
          SELECT coalesce(jsonb_agg(x-'expenseId'-'expenseStatus'),'[]') FROM jsonb_array_elements(entry->'candidates') x))
        ELSE '{}'::jsonb END children
    FROM entries
    LEFT JOIN account_platform.resources r ON r.id=parent AND r.deleted_at IS NULL AND r.module='M07'
    LEFT JOIN account_platform.resource_grants g ON g.resource_id=r.id AND g.revoked_at IS NULL
    LEFT JOIN budget_savings.export_permissions p ON p.grant_id=g.id
    LEFT JOIN account_platform.couple_spaces cs ON cs.id=g.space_id
    LEFT JOIN budget_savings.settlements st ON group_name='settlements' AND st.id=(entry->>'id')::uuid
    WHERE (group_name<>'settlements' OR EXISTS(
        SELECT FROM account_platform.couple_spaces s WHERE s.id=st.space_id AND s.state='active'))
      AND ((requested='personal' AND group_name='fxSnapshots')
      OR (requested='shared' AND group_name='settlements' AND st.expense_id IS NULL)
      OR (app_internal.can_read_resource(h,r.id) AND (
        (requested='personal' AND r.owner_id=actor AND g.id IS NULL AND group_name<>'settlements')
        OR (requested='shared' AND cs.state='active'
           AND (r.owner_id=actor OR (g.grantee_id=actor AND p.allowed)))) ))
  ), projected AS (
    SELECT jsonb_build_object('kind',group_name) || children ||
      (SELECT jsonb_object_agg(k,v) FROM jsonb_each(entry) f(k,v)
       WHERE k=ANY(ARRAY['id','title','status','state','amount','netAmount','currency','spentOn','categoryLabel',
         'version','refundStatus','splitMethod','confirmedAt','history','target','balance','opening','deadline',
         'limitAmount','periodStart','periodEnd','scope','timezone','cadence','anchorDate','rate','effectiveDate',
         'baseCurrency','quoteCurrency','sourceLabel','method','expenseId','refundedOn','adjustedOn','deltaAmount',
         'settledOn','senderMine','receivedAmount','receivedCurrency','fxRate','fxFee','fxRemainder','fxSource',
         'fxEffectiveDate','reason','createdAt','decidedAt','refundedToMine'])) payload,grant_id,revision
    FROM eligible
  )
  SELECT payload,encode(sha256(convert_to(jsonb_build_array(payload,grant_id,revision)::text,'UTF8')),'hex')
    FROM projected
$$;


CREATE FUNCTION app_internal.read_budget_savings(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  v text := q->>'view';
  requested text;
  original jsonb;
  rows_json jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF v='download' THEN
    SELECT j.scope,x.manifest INTO requested,original
      FROM account_platform.export_jobs j JOIN budget_savings.export_requests x ON x.job_id=j.id
      WHERE j.id=(q->>'id')::uuid AND j.account_id=actor AND j.status='completed';
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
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
        WHERE j.account_id=actor AND j.status='completed'),'[]'),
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

ALTER FUNCTION app_internal.write_budget_savings(text, uuid, jsonb) RENAME TO write_budget_savings_0361;
CREATE FUNCTION app_internal.write_budget_savings(h text, cmd uuid, q jsonb)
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
    RETURN app_internal.write_budget_savings_0361(h, cmd, q);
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

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA budget_savings FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_budget_savings(text,jsonb),
  app_internal.write_budget_savings(text,uuid,jsonb),
  app_internal.read_budget_savings_0361(text,jsonb),
  app_internal.write_budget_savings_0361(text,uuid,jsonb) FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.read_budget_savings_0361(text,jsonb),
      app_internal.write_budget_savings_0361(text,uuid,jsonb) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.read_budget_savings(text,jsonb),
      app_internal.write_budget_savings(text,uuid,jsonb) TO ourspace_runtime;
  END IF;
END $$;
