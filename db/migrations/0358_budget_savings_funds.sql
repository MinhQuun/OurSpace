-- M07 D01–03, D18–22, D26–30. The balance is always derived, never copied into M06.
CREATE TABLE budget_savings.spaces (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 160),
  kind text NOT NULL DEFAULT 'private' CHECK (kind IN ('private','shared')),
  default_currency text NOT NULL DEFAULT 'VND' CHECK (default_currency ~ '^[A-Z]{3}$'),
  state text NOT NULL DEFAULT 'active' CHECK (state IN ('active','archived')),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE budget_savings.funds (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  space_id uuid REFERENCES budget_savings.spaces(id),
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 160),
  currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  opening numeric NOT NULL CHECK (opening >= 0),
  target numeric NOT NULL CHECK (target > 0),
  deadline date,
  state text NOT NULL CHECK (state IN ('draft','active','paused','completed','cancelled','archived')),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE budget_savings.movements (
  id uuid PRIMARY KEY,
  fund_id uuid NOT NULL REFERENCES budget_savings.funds(id),
  requested_by uuid NOT NULL REFERENCES account_platform.accounts(id),
  approver uuid NOT NULL REFERENCES account_platform.accounts(id),
  kind text NOT NULL CHECK (kind IN ('contribution','withdrawal','adjustment','target')),
  amount numeric NOT NULL CHECK (amount <> 0),
  reason text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  decision text NOT NULL DEFAULT 'pending' CHECK (decision IN ('pending','confirmed','rejected','cancelled')),
  decided_at timestamptz,
  grant_id uuid REFERENCES account_platform.resource_grants(id),
  expense_id uuid REFERENCES budget_savings.expenses(id),
  reverses_movement_id uuid REFERENCES budget_savings.movements(id),
  CHECK ((decision = 'pending') = (decided_at IS NULL)),
  CHECK (kind = 'adjustment' OR (amount < 0) = (kind = 'withdrawal'))
);
CREATE INDEX movements_by_fund ON budget_savings.movements(fund_id, created_at);

CREATE TABLE budget_savings.fund_links (
  source_id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  fund_id uuid NOT NULL REFERENCES budget_savings.funds(id),
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id)
);
CREATE TABLE budget_savings.history (
  command_id uuid NOT NULL,
  resource_id uuid NOT NULL REFERENCES account_platform.resources(id),
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  action text NOT NULL,
  reason text NOT NULL,
  before_value jsonb,
  after_value jsonb NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(actor_id,command_id)
);
CREATE INDEX money_history_by_resource ON budget_savings.history(resource_id, recorded_at);

DO $tables$
DECLARE t text; old_check text;
BEGIN
  FOREACH t IN ARRAY ARRAY['spaces','funds','movements','fund_links','history'] LOOP
    EXECUTE format('ALTER TABLE budget_savings.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE budget_savings.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON budget_savings.%I FROM PUBLIC', t);
  END LOOP;
  SELECT pg_get_expr(conbin, conrelid) INTO STRICT old_check FROM pg_constraint
  WHERE conrelid = 'app_internal.pairing_request_policies'::regclass
    AND conname = 'pairing_request_policies_action_check';
  ALTER TABLE app_internal.pairing_request_policies DROP CONSTRAINT pairing_request_policies_action_check;
  EXECUTE format(
    'ALTER TABLE app_internal.pairing_request_policies ADD CONSTRAINT pairing_request_policies_action_check CHECK ((%s) OR action IN (''money_read'',''money_write''))',
    old_check);
END $tables$;
INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('money_read',240,60),('money_write',120,60);
INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES
  ('M07','space','viewer'),('M07','space','editor'),
  ('M07','fund','viewer'),('M07','fund','editor');

-- Exact strings only. No rounding, implied FX or implicit assignment of residual amounts.
CREATE FUNCTION budget_savings.amount(raw jsonb, currency text)
RETURNS numeric LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF currency IS NULL OR currency !~ '^[A-Z]{3}$' OR
      jsonb_typeof(raw) IS DISTINCT FROM 'string' OR
      (raw #>> '{}') !~ '^-?[0-9]{1,16}([.][0-9]{1,2})?$' OR
      (currency IN ('VND','JPY') AND (raw #>> '{}')::numeric <> trunc((raw #>> '{}')::numeric)) THEN
    RAISE EXCEPTION 'invalid amount' USING ERRCODE='22023';
  END IF;
  RETURN (raw #>> '{}')::numeric;
END $$;

CREATE FUNCTION budget_savings.summary(f budget_savings.funds)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object(
    'fundId', f.id,
    'target', f.target::text,
    'currency', f.currency,
    'balance', b.total::text,
    'updatedAt', f.updated_at,
    'state', CASE WHEN f.state='active' AND b.total>=f.target THEN 'reached' ELSE f.state END
  )
  FROM (
    SELECT f.opening + coalesce(sum(amount),0) AS total
    FROM budget_savings.movements
    WHERE fund_id=f.id AND decision='confirmed' AND kind<>'target'
  ) b
$$;

CREATE FUNCTION budget_savings.space_details(h text, s budget_savings.spaces)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object(
    'id', s.id,
    'title', s.title,
    'kind', s.kind,
    'defaultCurrency', s.default_currency,
    'state', s.state,
    'version', r.version,
    'updatedAt', s.updated_at,
    'owner', r.owner_id=a.actor,
    'shared', g.id IS NOT NULL,
    'grantId', CASE WHEN r.owner_id=a.actor THEN g.id END,
    'partner', CASE WHEN r.owner_id=a.actor AND g.id IS NULL THEN (
      SELECT jsonb_build_object('recipient',recipient_id,'space',space_id,'name',recipient_name)
      FROM app_internal.resource_sharing_options(h,s.id) WHERE role='viewer' LIMIT 1) END
  )
  FROM account_platform.resources r
  CROSS JOIN (SELECT app_internal.session_actor(h) actor) a
  LEFT JOIN account_platform.resource_grants g ON g.resource_id=r.id AND g.revoked_at IS NULL
  WHERE r.id=s.id AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,r.id)
$$;

CREATE FUNCTION budget_savings.fund_details(h text, f budget_savings.funds)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT budget_savings.summary(f) || jsonb_build_object(
    'id',f.id,'title',f.title,'spaceId',f.space_id,'opening',f.opening::text,'deadline',f.deadline,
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

CREATE FUNCTION app_internal.read_budget_savings(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h);
  source uuid:=(q->>'source')::uuid; result jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF q->>'view'='spaces' THEN
    RETURN coalesce((
      SELECT jsonb_agg(budget_savings.space_details(h,s) ORDER BY s.updated_at DESC, s.title)
      FROM budget_savings.spaces s JOIN account_platform.resources r ON r.id=s.id
      WHERE r.deleted_at IS NULL AND app_internal.can_read_resource(h,s.id)
    ),'[]');
  END IF;
  IF q->>'view'='progress' THEN
    IF NOT EXISTS(SELECT FROM account_platform.resources r WHERE r.id=source
      AND ((r.module='M06' AND r.kind='goal') OR (r.module='M04' AND r.kind='trip'))
      AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,r.id)) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    SELECT budget_savings.summary(f) INTO result FROM budget_savings.fund_links l
      JOIN budget_savings.funds f ON f.id=l.fund_id
      JOIN account_platform.resources r ON r.id=f.id AND r.deleted_at IS NULL
      WHERE l.source_id=source AND app_internal.can_read_resource(h,f.id);
    RETURN coalesce(result,'null'::jsonb);
  END IF;
  IF q->>'view'='choices' THEN
    RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('id',f.id,'title',f.title,'version',r.version) ORDER BY f.title),'[]')
      FROM budget_savings.funds f JOIN account_platform.resources r ON r.id=f.id
      WHERE r.owner_id=actor AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,r.id));
  END IF;
  SELECT coalesce(jsonb_agg(budget_savings.fund_details(h,f) ORDER BY f.updated_at DESC, f.id DESC),'[]')
    INTO result FROM budget_savings.funds f JOIN account_platform.resources r ON r.id=f.id
    WHERE (q->>'id' IS NULL OR f.id=(q->>'id')::uuid)
      AND (q->>'spaceId' IS NULL OR f.space_id=(q->>'spaceId')::uuid)
      AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,f.id);
  IF q->>'id' IS NOT NULL AND result='[]'::jsonb THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  RETURN result;
END $$;

CREATE FUNCTION budget_savings.change_space(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text:=q->>'op';
  space_key uuid:=(q->>'id')::uuid;
  s budget_savings.spaces;
  r account_platform.resources;
  g account_platform.resource_grants;
  prior jsonb;
  opt record;
BEGIN
  IF op='space.create' THEN
    IF nullif(btrim(coalesce(q->>'title','')),'') IS NULL THEN
      RAISE EXCEPTION 'invalid title' USING ERRCODE='22023';
    END IF;
    space_key:=gen_random_uuid();
    INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES(space_key,'M07','space',actor);
    INSERT INTO budget_savings.spaces(id,title,kind,default_currency,state)
      VALUES(space_key,btrim(q->>'title'),'private',coalesce(nullif(q->>'defaultCurrency',''),'VND'),'active');
  ELSE
    SELECT * INTO r FROM account_platform.resources WHERE id=space_key AND module='M07'
      AND kind='space' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR r.owner_id<>actor THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    SELECT * INTO STRICT s FROM budget_savings.spaces WHERE id=space_key FOR UPDATE;
    IF r.version IS DISTINCT FROM (q->>'version')::bigint THEN
      RAISE EXCEPTION 'stale version' USING ERRCODE='40001';
    END IF;
    SELECT * INTO g FROM account_platform.resource_grants WHERE resource_id=space_key
      AND revoked_at IS NULL FOR SHARE;
    prior:=jsonb_build_object('title',s.title,'kind',s.kind,'state',s.state,'grant',g.id,'version',r.version);
    IF op='space.grant' AND g.id IS NULL THEN
      SELECT * INTO opt FROM app_internal.resource_sharing_options(h,space_key)
        WHERE role=q->>'role' AND space_id=(q->>'space')::uuid AND recipient_id=(q->>'recipient')::uuid;
      IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
      PERFORM app_internal.issue_resource_grant(h,gen_random_uuid(),space_key,opt.space_id,opt.recipient_id,opt.role,r.version,true);
      UPDATE budget_savings.spaces SET kind='shared', updated_at=clock_timestamp() WHERE id=space_key;
    ELSIF op='space.revoke' AND g.id IS NOT NULL AND g.id=(q->>'grant')::uuid THEN
      PERFORM app_internal.revoke_resource_grant(h,gen_random_uuid(),space_key,g.id,r.version,true);
      UPDATE budget_savings.spaces SET kind='private', updated_at=clock_timestamp() WHERE id=space_key;
    ELSIF op='space.archive' AND s.state='active' THEN
      UPDATE budget_savings.spaces SET state='archived', updated_at=clock_timestamp() WHERE id=space_key;
      UPDATE account_platform.resources SET version=version+1 WHERE id=space_key;
    ELSE
      RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
    END IF;
  END IF;
  INSERT INTO budget_savings.history(command_id,resource_id,actor_id,action,reason,before_value,after_value)
    SELECT cmd,space_key,actor,op,coalesce(nullif(btrim(coalesce(q->>'reason','')),''),op),prior,
      jsonb_build_object('title',sp.title,'kind',sp.kind,'state',sp.state,'version',res.version,
        'grant',(SELECT id FROM account_platform.resource_grants WHERE resource_id=space_key AND revoked_at IS NULL))
      FROM budget_savings.spaces sp JOIN account_platform.resources res ON res.id=sp.id WHERE sp.id=space_key;
  RETURN space_key;
END $$;

CREATE FUNCTION budget_savings.change_fund(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text:=q->>'op';
  fund_key uuid:=(q->>'id')::uuid;
  space_ref uuid:=nullif(q->>'spaceId','')::uuid;
  source uuid:=(q->>'source')::uuid;
  reason text:=btrim(coalesce(q->>'reason',''));
  f budget_savings.funds;
  r account_platform.resources;
  g account_platform.resource_grants;
  m budget_savings.movements;
  orig budget_savings.movements;
  prior jsonb;
  amt numeric;
  opt record;
BEGIN
  IF op='fund.create' THEN
    IF space_ref IS NOT NULL AND NOT EXISTS(
      SELECT FROM budget_savings.spaces sp JOIN account_platform.resources sr ON sr.id=sp.id
      WHERE sp.id=space_ref AND sr.deleted_at IS NULL AND sp.state='active'
        AND sr.owner_id=actor
    ) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    fund_key:=gen_random_uuid();
    INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES(fund_key,'M07','fund',actor);
    INSERT INTO budget_savings.funds(id,space_id,title,currency,opening,target,deadline,state)
      VALUES(fund_key,space_ref,btrim(q->>'title'),q->>'currency',
        budget_savings.amount(coalesce(q->'opening','"0"'),q->>'currency'),
        budget_savings.amount(q->'target',q->>'currency'),nullif(q->>'deadline','')::date,
        CASE WHEN q->>'state'='draft' THEN 'draft' ELSE 'active' END);
  ELSE
    SELECT * INTO r FROM account_platform.resources WHERE id=fund_key AND module='M07'
      AND kind='fund' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR app_internal.can_read_resource(h,fund_key) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    SELECT * INTO STRICT f FROM budget_savings.funds WHERE id=fund_key FOR UPDATE;
    SELECT * INTO g FROM account_platform.resource_grants WHERE resource_id=fund_key
      AND revoked_at IS NULL FOR SHARE;
    IF g.id IS NOT NULL AND op<>'fund.revoke' THEN
      PERFORM 1 FROM account_platform.couple_spaces WHERE id=g.space_id AND state='active' FOR SHARE;
      IF NOT FOUND THEN RAISE EXCEPTION 'space frozen' USING ERRCODE='42501'; END IF;
    END IF;
    IF actor<>r.owner_id AND (g.grantee_id IS DISTINCT FROM actor OR g.role IS DISTINCT FROM 'editor'
        OR op NOT IN ('fund.propose','fund.correct_movement','fund.confirm','fund.reject','fund.cancel')) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    IF r.version IS DISTINCT FROM (q->>'version')::bigint THEN
      RAISE EXCEPTION 'stale version' USING ERRCODE='40001';
    END IF;
    prior:=budget_savings.summary(f) || jsonb_build_object('grant',g.id,'version',r.version);
    IF op='fund.grant' AND g.id IS NULL THEN
      SELECT * INTO opt FROM app_internal.resource_sharing_options(h,fund_key)
        WHERE role=q->>'role' AND space_id=(q->>'space')::uuid AND recipient_id=(q->>'recipient')::uuid;
      IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
      PERFORM app_internal.issue_resource_grant(h,gen_random_uuid(),fund_key,opt.space_id,opt.recipient_id,opt.role,r.version,true);
    ELSIF op='fund.revoke' AND g.id IS NOT NULL AND g.id=(q->>'grant')::uuid THEN
      PERFORM app_internal.revoke_resource_grant(h,gen_random_uuid(),fund_key,g.id,r.version,true);
    ELSIF op IN ('fund.link','fund.unlink') THEN
      PERFORM 1 FROM account_platform.resources s WHERE s.id=source AND s.owner_id=actor
        AND ((s.module='M06' AND s.kind='goal') OR (s.module='M04' AND s.kind='trip'))
        AND s.deleted_at IS NULL AND app_internal.can_read_resource(h,source) FOR UPDATE;
      IF NOT FOUND OR EXISTS(SELECT FROM account_platform.resource_grants rg
        JOIN account_platform.couple_spaces cs ON cs.id=rg.space_id
        WHERE rg.resource_id=source AND rg.revoked_at IS NULL AND cs.state<>'active') THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
      END IF;
      IF op='fund.link' THEN
        INSERT INTO budget_savings.fund_links VALUES(source,fund_key,actor)
          ON CONFLICT (source_id) DO UPDATE SET fund_id=EXCLUDED.fund_id, actor_id=EXCLUDED.actor_id
          WHERE budget_savings.fund_links.fund_id=EXCLUDED.fund_id;
        IF NOT FOUND THEN RAISE EXCEPTION 'already linked' USING ERRCODE='40001'; END IF;
      ELSE
        DELETE FROM budget_savings.fund_links WHERE source_id=source AND fund_id=fund_key;
        IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
      END IF;
    ELSIF op='fund.state' AND (
      (q->>'state'='active' AND f.state IN ('paused','draft')) OR
      (q->>'state'='paused' AND f.state='active') OR
      (q->>'state'='completed' AND f.state='active' AND (prior->>'balance')::numeric>=f.target) OR
      (q->>'state'='cancelled' AND f.state IN ('draft','active','paused')) OR
      (q->>'state'='archived' AND f.state<>'archived')) THEN
      UPDATE budget_savings.funds SET state=q->>'state' WHERE id=fund_key;
    ELSIF op='fund.propose' AND f.state='active' THEN
      amt:=budget_savings.amount(q->'amount',f.currency);
      IF q->>'currency' IS DISTINCT FROM f.currency OR
         (q->>'kind'<>'adjustment' AND amt<=0) OR
         (q->>'kind' IN ('adjustment','target') AND reason='') OR
         (q->>'kind'='withdrawal' AND amt>(prior->>'balance')::numeric) THEN
        RAISE EXCEPTION 'invalid amount' USING ERRCODE='22023';
      END IF;
      IF q->>'expense' IS NOT NULL THEN
        PERFORM 1 FROM budget_savings.expenses e JOIN account_platform.resources er ON er.id=e.id
          WHERE e.id=(q->>'expense')::uuid AND er.deleted_at IS NULL AND e.currency=f.currency
            AND e.status='confirmed' AND q->>'kind'='withdrawal' AND app_internal.can_read_resource(h,e.id)
          FOR SHARE OF er,e;
        IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
      END IF;
      INSERT INTO budget_savings.movements(id,fund_id,requested_by,approver,kind,amount,reason,grant_id,expense_id)
      VALUES(gen_random_uuid(),fund_key,actor,CASE WHEN g.role='editor' AND actor=r.owner_id
        THEN g.grantee_id ELSE r.owner_id END,q->>'kind',
        CASE WHEN q->>'kind'='withdrawal' THEN -amt ELSE amt END,reason,g.id,(q->>'expense')::uuid)
      RETURNING * INTO m;
    ELSIF op='fund.correct_movement' AND f.state='active' THEN
      IF reason='' THEN RAISE EXCEPTION 'reason required' USING ERRCODE='22023'; END IF;
      SELECT * INTO orig FROM budget_savings.movements
        WHERE id=(q->>'movement')::uuid AND fund_id=fund_key AND decision='confirmed' AND kind<>'target' FOR SHARE;
      IF NOT FOUND THEN RAISE EXCEPTION 'movement unavailable' USING ERRCODE='22023'; END IF;
      IF (prior->>'balance')::numeric - orig.amount < 0 THEN
        RAISE EXCEPTION 'invalid balance' USING ERRCODE='22023';
      END IF;
      INSERT INTO budget_savings.movements(id,fund_id,requested_by,approver,kind,amount,reason,grant_id,reverses_movement_id)
      VALUES(gen_random_uuid(),fund_key,actor,CASE WHEN g.role='editor' AND actor=r.owner_id
        THEN g.grantee_id ELSE r.owner_id END,'adjustment',-orig.amount,reason,g.id,orig.id)
      RETURNING * INTO m;
    ELSIF op IN ('fund.confirm','fund.reject','fund.cancel') THEN
      SELECT * INTO m FROM budget_savings.movements WHERE fund_id=fund_key AND id=(q->>'movement')::uuid
        AND decision='pending' FOR UPDATE;
      IF NOT FOUND OR (op='fund.cancel' AND m.requested_by<>actor) OR
        (op<>'fund.cancel' AND (actor<>m.approver OR m.grant_id IS DISTINCT FROM g.id)) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
      END IF;
      IF op='fund.confirm' THEN
        IF f.state<>'active' OR (m.kind<>'target' AND (prior->>'balance')::numeric + m.amount < 0) THEN
          RAISE EXCEPTION 'invalid balance' USING ERRCODE='22023';
        END IF;
        IF m.kind='target' THEN
          IF m.amount<=0 THEN RAISE EXCEPTION 'invalid amount' USING ERRCODE='22023'; END IF;
          UPDATE budget_savings.funds SET target=m.amount WHERE id=fund_key;
        END IF;
      END IF;
      UPDATE budget_savings.movements SET decision=CASE op WHEN 'fund.confirm' THEN 'confirmed'
        WHEN 'fund.reject' THEN 'rejected' ELSE 'cancelled' END,decided_at=clock_timestamp()
        WHERE id=m.id RETURNING * INTO m;
    ELSE
      RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
    END IF;
    IF op NOT IN ('fund.grant','fund.revoke') THEN
      UPDATE account_platform.resources SET version=version+1 WHERE id=fund_key;
    END IF;
    UPDATE budget_savings.funds SET updated_at=clock_timestamp() WHERE id=fund_key;
  END IF;
  INSERT INTO budget_savings.history(command_id,resource_id,actor_id,action,reason,before_value,after_value)
    SELECT cmd,fund_key,actor,op,coalesce(nullif(reason,''),nullif(m.reason,''),op),prior,
      budget_savings.summary(s) || jsonb_build_object('version',res.version,'movement',m.id,
        'source',source,'decision',m.decision,'grant',(SELECT id FROM account_platform.resource_grants
          WHERE resource_id=fund_key AND revoked_at IS NULL))
      FROM budget_savings.funds s JOIN account_platform.resources res ON res.id=s.id WHERE s.id=fund_key;
  RETURN fund_key;
END $$;

CREATE FUNCTION app_internal.write_budget_savings(h text, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); target uuid;
  prior app_internal.command_receipts;
  fingerprint text:=encode(sha256(convert_to(q::text,'UTF8')),'hex');
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF cmd IS NULL OR q IS NULL OR q->>'op' IS NULL OR octet_length(q::text)>64000 THEN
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
    IF app_internal.can_read_resource(h,prior.result_ref) IS NOT TRUE THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF q->>'op' LIKE 'space.%' THEN
    target:=budget_savings.change_space(h,actor,cmd,q);
  ELSE
    target:=budget_savings.change_fund(h,actor,cmd,q);
  END IF;
  IF app_internal.session_actor(h) IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M07',q->>'op',fingerprint,target);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,'M07',q->>'op',target);
  RETURN target;
EXCEPTION
  WHEN data_exception OR check_violation OR not_null_violation THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA budget_savings FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_budget_savings(text,jsonb),
  app_internal.write_budget_savings(text,uuid,jsonb) FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS(SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.read_budget_savings(text,jsonb),
      app_internal.write_budget_savings(text,uuid,jsonb) TO ourspace_runtime;
  END IF;
END $$;
