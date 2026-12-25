-- D14–16. Independent versioned checklist rows. Only estimates belong to planning.
CREATE TABLE travel_planner.checklists (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES travel_planner.trips(id),
  kind text NOT NULL CHECK(kind IN ('packing','preparation')),
  title text NOT NULL CHECK(length(btrim(title)) BETWEEN 1 AND 120),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE travel_planner.checklist_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  checklist_id uuid NOT NULL REFERENCES travel_planner.checklists(id),
  title text NOT NULL CHECK(length(btrim(title)) BETWEEN 1 AND 160),
  category text NOT NULL DEFAULT '' CHECK(length(category)<=80),
  quantity integer NOT NULL DEFAULT 1 CHECK(quantity>0),
  assignee_id uuid REFERENCES account_platform.accounts(id),
  due_date date,
  notes text NOT NULL DEFAULT '' CHECK(length(notes)<=2000),
  related_id uuid REFERENCES account_platform.resources(id),
  is_done boolean NOT NULL DEFAULT false,
  is_deleted boolean NOT NULL DEFAULT false,
  version bigint NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX checklist_trip ON travel_planner.checklists(trip_id);
CREATE INDEX items_by_checklist ON travel_planner.checklist_items(checklist_id);
CREATE TABLE travel_planner.budget_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES travel_planner.trips(id),
  category text NOT NULL CHECK(length(btrim(category)) BETWEEN 1 AND 80),
  amount numeric(18,2) NOT NULL CHECK(amount>=0 AND amount<'Infinity'::numeric),
  currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
  version bigint NOT NULL DEFAULT 1,
  UNIQUE(trip_id,category,currency)
);
ALTER TABLE travel_planner.checklists ENABLE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.checklists FORCE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.checklist_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.checklist_items FORCE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.budget_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.budget_lines FORCE ROW LEVEL SECURITY;
REVOKE ALL ON travel_planner.checklists,travel_planner.checklist_items,travel_planner.budget_lines FROM PUBLIC,ourspace_runtime;

-- M07 owns all payments, allocations and expense links. Only personal confirmed
-- spending, never a debt or an implied payment by the other account.
CREATE FUNCTION budget_savings.trip_expense(h text,trip uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid:=app_internal.session_actor(h);
  target uuid:=coalesce((q->>'source')::uuid,trip);
  kind text;
  expense uuid:=(q->>'expense')::uuid;
  amount numeric:=(q->>'amount')::numeric;
BEGIN
  PERFORM travel_planner.require_trip_access(h,trip,'edit');
  IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
    RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023'; END IF;
  SELECT r.kind INTO kind FROM account_platform.resources r
    WHERE r.module='M04' AND r.id=target AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,target)
    AND (r.id=trip OR EXISTS(SELECT FROM travel_planner.activities a WHERE a.id=target AND a.trip_id=trip)
      OR EXISTS(SELECT FROM travel_planner.bookings b WHERE b.id=target AND b.trip_id=trip)) FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF q->>'op'='expense.create' THEN
    IF q->>'payer' IS DISTINCT FROM 'self' OR amount IS NULL OR amount<=0 OR amount>=1e16
      OR amount<>round(amount,2) OR NOT isfinite((q->>'date')::date) THEN
      RAISE EXCEPTION 'invalid amount' USING ERRCODE='22023'; END IF;
    expense:=gen_random_uuid();
    INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES(expense,'M07','expense',actor);
    INSERT INTO budget_savings.expenses(id,title,amount,currency,spent_on,payer_id,status,notes)
      VALUES(expense,q->>'title',amount,q->>'currency',(q->>'date')::date,actor,'confirmed','');
    INSERT INTO budget_savings.expense_payments VALUES(expense,actor,amount);
    INSERT INTO budget_savings.expense_allocations VALUES(expense,actor,amount);
  ELSE
    PERFORM FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id=e.id
      WHERE e.id=expense AND r.owner_id=actor AND e.status='confirmed' AND r.deleted_at IS NULL
        AND app_internal.can_read_resource(h,r.id) FOR UPDATE OF e,r;
    IF NOT FOUND THEN RAISE EXCEPTION 'expense unavailable' USING ERRCODE='42501'; END IF;
  END IF;
  IF q->>'op'='expense.unlink' THEN
    DELETE FROM budget_savings.expense_sources WHERE expense_id=expense AND source_id=target;
  ELSE
    INSERT INTO budget_savings.expense_sources VALUES(expense,target,kind,actor) ON CONFLICT DO NOTHING;
  END IF;
  RETURN expense;
END $$;
REVOKE ALL ON FUNCTION budget_savings.trip_expense(text,uuid,jsonb) FROM PUBLIC;

CREATE FUNCTION travel_planner.expense_targets(h text,trip uuid)
RETURNS SETOF uuid LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT trip WHERE app_internal.can_read_resource(h,trip)
  UNION SELECT a.id FROM travel_planner.activities a WHERE a.trip_id=trip AND app_internal.can_read_resource(h,a.id)
  UNION SELECT b.id FROM travel_planner.bookings b WHERE b.trip_id=trip AND app_internal.can_read_resource(h,b.id)
$$;

CREATE FUNCTION travel_planner.trip_budget(h text,trip uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  WITH actual AS MATERIALIZED (
    SELECT e.id,e.title,e.amount,e.currency,e.spent_on,r.owner_id=app_internal.session_actor(h) AS mine,
      array_agg(s.source_id ORDER BY s.source_id) sources
    FROM budget_savings.expense_sources s JOIN budget_savings.expenses e ON e.id=s.expense_id
    JOIN account_platform.resources r ON r.id=e.id
    WHERE s.source_id IN (SELECT travel_planner.expense_targets(h,trip))
      AND e.status='confirmed' AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,e.id)
    GROUP BY e.id,r.owner_id
  ), planned AS (SELECT * FROM travel_planner.budget_lines WHERE trip_id=trip),
  summary AS (
    SELECT currency,coalesce(sum(plan),0) AS planned,coalesce(sum(spent),0) AS spent
    FROM (SELECT currency,amount AS plan,0 AS spent FROM planned
      UNION ALL SELECT currency,0,amount FROM actual) amounts GROUP BY currency
  )
  SELECT jsonb_build_object(
    'planned',coalesce((SELECT jsonb_agg(to_jsonb(p)||jsonb_build_object('amount',p.amount::text) ORDER BY category) FROM planned p),'[]'),
    'actual',coalesce((SELECT jsonb_agg(to_jsonb(a)||jsonb_build_object('amount',a.amount::text) ORDER BY spent_on,id) FROM actual a),'[]'),
    'totals',coalesce((SELECT jsonb_agg(jsonb_build_object('currency',currency,'planned',planned::text,
      'spent',spent::text,'remaining',(planned-spent)::text) ORDER BY currency) FROM summary),'[]')
  ) WHERE app_internal.can_read_resource(h,trip)
$$;

CREATE FUNCTION travel_planner.read_preparation(h text,trip uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF NOT app_internal.can_read_resource(h,trip) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object(
    'today',(now() AT TIME ZONE (SELECT time_zone FROM travel_planner.trips WHERE id=trip))::date,
    'people',(SELECT jsonb_agg(jsonb_build_object('id',p.id,'name',coalesce(p.display_name,'Người tham gia'))) FROM (
      SELECT r.owner_id id,pr.display_name FROM account_platform.resources r LEFT JOIN account_platform.profiles pr ON pr.user_id=r.owner_id WHERE r.id=trip
      UNION SELECT g.grantee_id,pr.display_name FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON g.space_id=s.id AND s.state='active'
        LEFT JOIN account_platform.profiles pr ON pr.user_id=g.grantee_id WHERE g.resource_id=trip AND g.revoked_at IS NULL
    ) p),
    'lists',coalesce((SELECT jsonb_agg(to_jsonb(c)||jsonb_build_object('items',coalesce((
      SELECT jsonb_agg(to_jsonb(i) ORDER BY i.created_at,i.id) FROM travel_planner.checklist_items i
        WHERE i.checklist_id=c.id),'[]'::jsonb)) ORDER BY c.created_at,c.id)
        FROM travel_planner.checklists c WHERE c.trip_id=trip),'[]'::jsonb),
    'templates',coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.id,'title',t.title||' · '||c.title,
      'items',coalesce((SELECT jsonb_agg(jsonb_build_object('id',i.id,'title',i.title) ORDER BY i.created_at)
      FROM travel_planner.checklist_items i WHERE i.checklist_id=c.id AND NOT i.is_deleted),'[]')))
      FROM travel_planner.checklists c JOIN travel_planner.trips t ON t.id=c.trip_id
      WHERE app_internal.can_read_resource(h,t.id)),'[]'),
    'budget',travel_planner.trip_budget(h,trip),
    'expenses',coalesce((SELECT jsonb_agg(jsonb_build_object('id',e.id,'title',e.title,'amount',e.amount::text,'currency',e.currency))
      FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id=e.id
      WHERE r.owner_id=app_internal.session_actor(h) AND e.status='confirmed' AND app_internal.can_read_resource(h,e.id)),'[]'),
    'targets',coalesce((SELECT jsonb_agg(jsonb_build_object('id',target,'title',coalesce(a.title,b.title,'Chuyến đi')))
      FROM travel_planner.expense_targets(h,trip) target
      LEFT JOIN travel_planner.activities a ON a.id=target LEFT JOIN travel_planner.bookings b ON b.id=target),'[]')
  );
END $$;

CREATE FUNCTION travel_planner.change_preparation(h text,actor uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  trip uuid:=(q->>'tripId')::uuid;
  op text:=q->>'op';
  list_id uuid:=(q->>'listId')::uuid;
  target uuid:=(q->>'id')::uuid;
  assigned uuid:=nullif(q->>'assignee','')::uuid;
  related uuid:=nullif(q->>'related','')::uuid;
  label text:=btrim(q->>'title');
  template travel_planner.checklists%ROWTYPE;
  parent account_platform.resources%ROWTYPE;
BEGIN
  parent:=travel_planner.require_trip_access(h,trip,'edit');
  IF EXISTS (SELECT FROM travel_planner.trips WHERE id=trip AND (status='cancelled' OR is_archived)) THEN
    RAISE EXCEPTION 'trip conflict' USING ERRCODE='40001'; END IF;
  IF op IN ('expense.link','expense.create','expense.unlink') THEN
    RETURN budget_savings.trip_expense(h,trip,q);
  ELSIF op='budget.save' THEN
    IF (q->>'amount')::numeric<>round((q->>'amount')::numeric,2) THEN
      RAISE EXCEPTION 'invalid amount' USING ERRCODE='22023'; END IF;
    IF target IS NULL THEN
      INSERT INTO travel_planner.budget_lines(trip_id,category,amount,currency)
        VALUES(trip,label,(q->>'amount')::numeric,q->>'currency') RETURNING id INTO target;
    ELSE
      UPDATE travel_planner.budget_lines SET amount=(q->>'amount')::numeric,version=version+1
        WHERE id=target AND trip_id=trip AND version=(q->>'version')::bigint;
      IF NOT FOUND THEN RAISE EXCEPTION 'budget conflict' USING ERRCODE='40001'; END IF;
    END IF;
  ELSIF op='list.create' THEN
    INSERT INTO travel_planner.checklists(trip_id,kind,title) VALUES(trip,q->>'kind',label) RETURNING id INTO target;
  ELSIF op='list.copy' THEN
    SELECT * INTO template FROM travel_planner.checklists WHERE id=list_id AND app_internal.can_read_resource(h,trip_id);
    IF NOT FOUND OR q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    INSERT INTO travel_planner.checklists(trip_id,kind,title) VALUES(trip,template.kind,label) RETURNING id INTO target;
    INSERT INTO travel_planner.checklist_items(checklist_id,title,category,quantity)
      SELECT target,i.title,i.category,i.quantity FROM travel_planner.checklist_items i
      WHERE i.checklist_id=list_id AND NOT i.is_deleted AND q->'items' ? i.id::text ORDER BY i.created_at;
    IF NOT FOUND THEN RAISE EXCEPTION 'invalid items' USING ERRCODE='22023'; END IF;
  ELSE
    IF NOT EXISTS (SELECT FROM travel_planner.checklists WHERE id=list_id AND trip_id=trip)
      OR (related IS NOT NULL AND (related=trip OR related NOT IN (SELECT travel_planner.expense_targets(h,trip))))
      OR (assigned IS NOT NULL AND assigned<>parent.owner_id AND NOT EXISTS(
        SELECT FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=trip AND g.grantee_id=assigned AND g.revoked_at IS NULL AND s.state='active'
      )) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF op='item.save' AND target IS NULL THEN
      INSERT INTO travel_planner.checklist_items(checklist_id,title,category,quantity,assignee_id,due_date,notes,related_id)
        VALUES(list_id,label,coalesce(q->>'category',''),coalesce((q->>'quantity')::int,1),assigned,
          nullif(q->>'due','')::date,coalesce(q->>'notes',''),related) RETURNING id INTO target;
    ELSIF op='item.save' THEN
      UPDATE travel_planner.checklist_items SET title=label,category=coalesce(q->>'category',''),
        quantity=coalesce((q->>'quantity')::int,1),assignee_id=assigned,due_date=nullif(q->>'due','')::date,
        notes=coalesce(q->>'notes',''),related_id=related,version=version+1
        WHERE id=target AND checklist_id=list_id AND NOT is_deleted AND version=(q->>'version')::bigint;
      IF NOT FOUND THEN RAISE EXCEPTION 'item conflict' USING ERRCODE='40001'; END IF;
    ELSIF op IN ('item.tick','item.remove','item.restore') THEN
      UPDATE travel_planner.checklist_items SET version=version+1,is_deleted=(op='item.remove'),
        is_done=CASE WHEN op='item.tick' THEN (q->>'done')::boolean ELSE is_done END
        WHERE id=target AND checklist_id=list_id AND is_deleted=(op='item.restore') AND version=(q->>'version')::bigint
        RETURNING title INTO label;
      IF NOT FOUND THEN RAISE EXCEPTION 'item conflict' USING ERRCODE='40001'; END IF;
    ELSE RAISE EXCEPTION 'invalid preparation' USING ERRCODE='22023'; END IF;
  END IF;
  UPDATE travel_planner.trips SET updated_at=clock_timestamp() WHERE id=trip;
  UPDATE account_platform.resources SET version=version+1 WHERE id=trip;
  PERFORM travel_planner.log_history(trip,actor,op,op||' · '||label,jsonb_build_object('id',target,'done',q->'done'));
  RETURN target;
END $$;

ALTER FUNCTION app_internal.read_travel_planner(text,jsonb) RENAME TO read_travel_planner_0343;
ALTER FUNCTION app_internal.write_travel_planner(text,uuid,jsonb) RENAME TO write_travel_planner_0343;

CREATE FUNCTION app_internal.read_travel_planner(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF q->>'view'='preparation' THEN RETURN travel_planner.read_preparation(h,(q->>'id')::uuid); END IF;
  RETURN app_internal.read_travel_planner_0343(h,q);
END $$;

CREATE FUNCTION app_internal.write_travel_planner(h text,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid:=app_internal.session_actor(h);
  fingerprint text:=encode(sha256(convert_to(q::text,'UTF8')),'hex');
  prior app_internal.command_receipts%ROWTYPE;
  trip uuid:=(q->>'tripId')::uuid;
  result uuid;
BEGIN
  IF coalesce(q->>'op','') NOT IN ('list.create','list.copy','item.save','item.tick','item.remove','item.restore',
    'budget.save','expense.link','expense.create','expense.unlink') THEN
    RETURN app_internal.write_travel_planner_0343(h,cmd,q);
  END IF;
  IF actor IS NULL OR cmd IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('trips:'||actor::text||cmd::text,0));
  PERFORM travel_planner.require_trip_access(h,trip,'edit');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M04' OR prior.request_hash<>fingerprint THEN RAISE EXCEPTION 'different command' USING ERRCODE='40001'; END IF;
    IF q->>'op' LIKE 'expense.%' AND NOT app_internal.can_read_resource(h,prior.result_ref) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    RETURN prior.result_ref;
  END IF;
  result:=travel_planner.change_preparation(h,actor,q);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M04',q->>'op',fingerprint,result);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,'M04',q->>'op',trip);
  IF q->>'op' LIKE 'expense.%' THEN
    INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
      VALUES(gen_random_uuid(),actor,cmd,'M07',q->>'op',result);
  END IF;
  RETURN result;
EXCEPTION WHEN data_exception OR check_violation OR not_null_violation THEN
  RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA travel_planner FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_travel_planner_0343(text,jsonb),app_internal.write_travel_planner_0343(text,uuid,jsonb),
  app_internal.read_travel_planner(text,jsonb),app_internal.write_travel_planner(text,uuid,jsonb) FROM PUBLIC,ourspace_runtime;
GRANT EXECUTE ON FUNCTION app_internal.read_travel_planner(text,jsonb),
  app_internal.write_travel_planner(text,uuid,jsonb) TO ourspace_runtime;
