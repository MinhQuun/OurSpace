-- M03 integration boundaries. Trip owns stops, M07 owns financial records.
CREATE TABLE travel_planner.trips (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  title text NOT NULL CHECK(length(btrim(title)) BETWEEN 1 AND 200)
);
CREATE TABLE travel_planner.trip_stops (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES travel_planner.trips(id),
  place_id uuid NOT NULL REFERENCES food_places.places(id),
  position integer NOT NULL CHECK(position>0),
  notes text NOT NULL DEFAULT '' CHECK(length(notes)<=4000),
  UNIQUE(trip_id,position)
);
CREATE TABLE budget_savings.expenses (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  title text NOT NULL CHECK(length(btrim(title)) BETWEEN 1 AND 200),
  amount numeric(18,2) NOT NULL CHECK(amount>0),
  currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
  spent_on date NOT NULL,
  payer_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  status text NOT NULL CHECK(status IN ('draft','pending','confirmed','void')),
  notes text NOT NULL DEFAULT '' CHECK(length(notes)<=4000)
);
CREATE TABLE budget_savings.expense_payments (
  expense_id uuid NOT NULL REFERENCES budget_savings.expenses(id),
  payer_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  amount numeric(18,2) NOT NULL CHECK(amount>0),
  PRIMARY KEY(expense_id,payer_id)
);
CREATE TABLE budget_savings.expense_allocations (
  expense_id uuid NOT NULL REFERENCES budget_savings.expenses(id),
  account_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  amount numeric(18,2) NOT NULL CHECK(amount>0),
  PRIMARY KEY(expense_id,account_id)
);
CREATE TABLE budget_savings.expense_sources (
  expense_id uuid NOT NULL REFERENCES budget_savings.expenses(id),
  source_id uuid NOT NULL REFERENCES account_platform.resources(id),
  source_kind text NOT NULL CHECK(source_kind IN ('visit','place','trip','event','activity','booking')),
  linked_by uuid NOT NULL REFERENCES account_platform.accounts(id),
  PRIMARY KEY(expense_id,source_id)
);
DO $tables$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['travel_planner.trips','travel_planner.trip_stops',
    'budget_savings.expenses','budget_savings.expense_payments',
    'budget_savings.expense_allocations','budget_savings.expense_sources'] LOOP
    EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
    EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
    EXECUTE format('REVOKE ALL ON %s FROM PUBLIC',t);
  END LOOP;
END $tables$;
INSERT INTO app_internal.resource_role_policies(module,kind,role) VALUES
  ('M04','trip','viewer'),('M04','trip','editor'),('M07','expense','viewer')
  ON CONFLICT DO NOTHING;

CREATE FUNCTION travel_planner.add_place_stop(h text,trip uuid,place uuid,note text)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); result uuid; pos integer;
BEGIN
  PERFORM 1 FROM account_platform.resources r JOIN travel_planner.trips t ON t.id=r.id
    WHERE r.id=trip AND r.module='M04' AND r.kind='trip' AND r.deleted_at IS NULL FOR UPDATE OF r;
  IF NOT FOUND OR NOT app_internal.can_read_resource(h,trip) OR NOT EXISTS(
    SELECT FROM account_platform.resources r WHERE r.id=trip AND
      (r.owner_id=actor OR EXISTS(SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
        WHERE g.resource_id=trip AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL))
  ) OR NOT EXISTS(SELECT FROM account_platform.resources r JOIN food_places.places p ON p.id=r.id
    WHERE r.id=place AND r.module='M03' AND r.kind='place' AND r.deleted_at IS NULL
      AND NOT p.is_archived AND app_internal.can_read_resource(h,r.id)) THEN
    RAISE EXCEPTION 'trip or place unavailable' USING ERRCODE='42501';
  END IF;
  SELECT coalesce(max(position),0)+1 INTO pos FROM travel_planner.trip_stops WHERE trip_id=trip;
  INSERT INTO travel_planner.trip_stops(trip_id,place_id,position,notes)
    VALUES(trip,place,pos,coalesce(note,'')) RETURNING id INTO result;
  UPDATE account_platform.resources SET version=version+1 WHERE id=trip;
  RETURN result;
END $$;

-- The personal, self-paid case needs no partner allocation or approval.
CREATE FUNCTION budget_savings.create_personal_visit_expense(h text,visit uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); result uuid:=gen_random_uuid();
  amount numeric:=(q->>'amount')::numeric; currency text:=q->>'currency';
BEGIN
  IF actor IS NULL OR q->'confirmed' IS DISTINCT FROM 'true'::jsonb
    OR coalesce(q->>'payer','') NOT IN ('self',actor::text) OR amount IS NULL OR amount<=0
    OR amount<>round(amount,2) OR amount>=10000000000000000
    OR currency IS NULL OR currency !~ '^[A-Z]{3}$' THEN
    RAISE EXCEPTION 'invalid expense' USING ERRCODE='22023';
  END IF;
  PERFORM food_places.require_access(h,visit,'visit','edit');
  INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES(result,'M07','expense',actor);
  INSERT INTO budget_savings.expenses(id,title,amount,currency,spent_on,payer_id,status,notes)
    VALUES(result,q->>'title',amount,currency,(q->>'date')::date,actor,'confirmed',coalesce(q->>'notes',''));
  INSERT INTO budget_savings.expense_payments VALUES(result,actor,amount);
  INSERT INTO budget_savings.expense_allocations VALUES(result,actor,amount);
  INSERT INTO budget_savings.expense_sources VALUES(result,visit,'visit',actor);
  RETURN result;
END $$;

CREATE FUNCTION budget_savings.link_visit_expense(h text,visit uuid,expense uuid)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h);
BEGIN
  PERFORM food_places.require_access(h,visit,'visit','edit');
  IF NOT EXISTS(SELECT FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id=e.id
    WHERE e.id=expense AND e.status='confirmed' AND r.module='M07' AND r.kind='expense'
      AND r.owner_id=actor AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,r.id)) THEN
    RAISE EXCEPTION 'expense unavailable' USING ERRCODE='42501';
  END IF;
  INSERT INTO budget_savings.expense_sources VALUES(expense,visit,'visit',actor) ON CONFLICT DO NOTHING;
  RETURN expense;
END $$;

CREATE FUNCTION food_places.read_integrations(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); target uuid:=(q->>'target')::uuid;
BEGIN
  IF actor IS NULL OR NOT app_internal.can_read_resource(h,target) OR NOT EXISTS(
    SELECT FROM account_platform.resources r WHERE r.id=target AND r.module='M03'
      AND r.kind=CASE WHEN q->>'view'='trip_options' THEN 'place' ELSE 'visit' END
      AND r.deleted_at IS NULL) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF q->>'view'='trip_options' THEN
    RETURN jsonb_build_object('trips',coalesce((SELECT jsonb_agg(jsonb_build_object('id',t.id,'title',t.title) ORDER BY t.title)
      FROM travel_planner.trips t JOIN account_platform.resources r ON r.id=t.id
      WHERE r.deleted_at IS NULL AND (r.owner_id=actor OR EXISTS(
        SELECT FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=t.id AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'))),'[]'));
  END IF;
  RETURN jsonb_build_object('expenses',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'id',e.id,'title',e.title,'amount',e.amount::text,'currency',e.currency) ORDER BY e.spent_on DESC,e.id)
    FROM budget_savings.expense_sources l JOIN budget_savings.expenses e ON e.id=l.expense_id
    JOIN account_platform.resources r ON r.id=e.id WHERE l.source_id=target AND l.source_kind='visit'
      AND e.status='confirmed' AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,e.id)),'[]'),
    'totals',coalesce((SELECT jsonb_agg(jsonb_build_object('currency',v.currency,'amount',v.amount::text)
      ORDER BY v.currency) FROM (
        SELECT e.currency,sum(e.amount) amount FROM budget_savings.expenses e
        JOIN account_platform.resources r ON r.id=e.id
        JOIN budget_savings.expense_sources l ON l.expense_id=e.id
        WHERE l.source_id=target AND l.source_kind='visit' AND e.status='confirmed'
          AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,e.id) GROUP BY e.currency
      ) v),'[]'),
    'options',CASE WHEN q->>'view'='expense_options' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id',e.id,'title',e.title,'amount',e.amount::text,'currency',e.currency)
        ORDER BY e.spent_on DESC,e.id) FROM budget_savings.expenses e
      JOIN account_platform.resources r ON r.id=e.id WHERE r.owner_id=actor AND r.deleted_at IS NULL
        AND e.status='confirmed' AND app_internal.can_read_resource(h,e.id)
        AND NOT EXISTS(SELECT FROM budget_savings.expense_sources l WHERE l.expense_id=e.id AND l.source_id=target)
    ),'[]') ELSE '[]'::jsonb END);
END $$;

ALTER FUNCTION app_internal.write_food_places(text,uuid,jsonb) RENAME TO write_food_places_references;
CREATE OR REPLACE FUNCTION app_internal.read_food_places(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF q->>'view' IN ('trip_options','expenses','expense_options') THEN
    RETURN food_places.read_integrations(h,q);
  END IF;
  IF q->>'view'='references' THEN RETURN food_places.read_references(h,q); END IF;
  IF q->>'view'='discover' THEN RETURN food_places.discover(h,q); END IF;
  IF q->>'view'='menu' THEN RETURN food_places.read_menu(h,q); END IF;
  RETURN app_internal.read_food_places_reviews(h,q);
END $$;
CREATE FUNCTION app_internal.write_food_places(h text,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); target uuid; result uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text:=encode(sha256(convert_to(q::text,'UTF8')),'hex');
BEGIN
  IF coalesce(q->>'op','') NOT IN ('trip.add','expense.create','expense.link','expense.unlink') THEN
    RETURN app_internal.write_food_places_references(h,cmd,q);
  END IF;
  IF actor IS NULL OR cmd IS NULL OR q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
    RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023'; END IF;
  target:=(q->>'target')::uuid;
  PERFORM food_places.require_access(h,target,CASE WHEN q->>'op'='trip.add' THEN 'place' ELSE 'visit' END,
    CASE WHEN q->>'op'='trip.add' THEN 'read' ELSE 'edit' END);
  PERFORM pg_advisory_xact_lock(hashtextextended('places:'||actor::text||cmd::text,0));
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M03' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'different command' USING ERRCODE='40001'; END IF;
    IF q->>'op'='trip.add' AND NOT EXISTS(
      SELECT FROM account_platform.resources r WHERE r.id=(q->>'trip')::uuid
        AND r.module='M04' AND r.kind='trip' AND r.deleted_at IS NULL AND
        (r.owner_id=actor OR EXISTS(SELECT FROM account_platform.resource_grants g
          JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
          WHERE g.resource_id=r.id AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL))
    ) THEN RAISE EXCEPTION 'trip unavailable' USING ERRCODE='42501'; END IF;
    IF q->>'op' LIKE 'expense.%' AND NOT EXISTS(
      SELECT FROM account_platform.resources r WHERE r.id=prior.result_ref
        AND r.module='M07' AND r.kind='expense' AND r.owner_id=actor AND r.deleted_at IS NULL
    ) THEN RAISE EXCEPTION 'expense unavailable' USING ERRCODE='42501'; END IF;
    RETURN prior.result_ref;
  END IF;
  CASE q->>'op'
    WHEN 'trip.add' THEN result:=travel_planner.add_place_stop(h,(q->>'trip')::uuid,target,q->>'notes');
    WHEN 'expense.create' THEN result:=budget_savings.create_personal_visit_expense(h,target,q);
    WHEN 'expense.link' THEN result:=budget_savings.link_visit_expense(h,target,(q->>'expense')::uuid);
    WHEN 'expense.unlink' THEN
      result:=(q->>'expense')::uuid;
      IF NOT EXISTS(SELECT FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id=e.id
        WHERE e.id=result AND r.owner_id=actor AND r.deleted_at IS NULL) THEN
        RAISE EXCEPTION 'expense unavailable' USING ERRCODE='42501'; END IF;
      DELETE FROM budget_savings.expense_sources WHERE expense_id=result AND source_id=target AND source_kind='visit';
  END CASE;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M03',q->>'op',fingerprint,result);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,'M03',q->>'op',target);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,CASE WHEN q->>'op'='trip.add' THEN 'M04' ELSE 'M07' END,
      q->>'op',CASE WHEN q->>'op'='trip.add' THEN (q->>'trip')::uuid ELSE result END);
  RETURN result;
EXCEPTION WHEN data_exception OR check_violation OR not_null_violation THEN
  RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;
REVOKE ALL ON FUNCTION travel_planner.add_place_stop(text,uuid,uuid,text),
  budget_savings.create_personal_visit_expense(text,uuid,jsonb),
  budget_savings.link_visit_expense(text,uuid,uuid),food_places.read_integrations(text,jsonb),
  app_internal.write_food_places(text,uuid,jsonb),app_internal.write_food_places_references(text,uuid,jsonb) FROM PUBLIC;
DO $runtime$ BEGIN
  IF EXISTS(SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.write_food_places_references(text,uuid,jsonb) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.write_food_places(text,uuid,jsonb) TO ourspace_runtime;
  END IF;
END $runtime$;
