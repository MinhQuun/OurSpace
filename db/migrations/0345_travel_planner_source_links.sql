-- M04 D08, D17, D19. M03 owns Visits. The bookmark itself is per account.
CREATE TABLE travel_planner.activity_visit_links (
  activity_id uuid NOT NULL REFERENCES travel_planner.activities(id),
  visit_id uuid NOT NULL REFERENCES food_places.visits(id),
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(activity_id,actor_id)
);
CREATE INDEX activity_visit_target ON travel_planner.activity_visit_links(visit_id);
ALTER TABLE travel_planner.activity_visit_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.activity_visit_links FORCE ROW LEVEL SECURITY;
REVOKE ALL ON travel_planner.activity_visit_links FROM PUBLIC,ourspace_runtime;

CREATE FUNCTION travel_planner.visible_visits(h text,trip uuid)
RETURNS TABLE(activity_id uuid,visit_id uuid,visited_on date,mine boolean)
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT x.activity_id,x.visit_id,v.visited_on,x.actor_id=app_internal.session_actor(h)
  FROM travel_planner.activity_visit_links x
  JOIN travel_planner.activities a ON a.id=x.activity_id
  JOIN food_places.visits v ON v.id=x.visit_id AND v.place_id=a.place_id
  WHERE a.trip_id=trip AND app_internal.can_read_resource(h,trip)
    AND app_internal.can_read_resource(h,a.id) AND app_internal.can_read_resource(h,a.place_id)
    AND app_internal.can_read_resource(h,v.id)
$$;

ALTER FUNCTION travel_planner.expense_targets(text,uuid) RENAME TO expense_targets_0344;
CREATE FUNCTION travel_planner.expense_targets(h text,trip uuid)
RETURNS SETOF uuid LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT travel_planner.expense_targets_0344(h,trip)
  UNION SELECT visit_id FROM travel_planner.visible_visits(h,trip)
$$;

CREATE OR REPLACE FUNCTION budget_savings.trip_expense(h text,trip uuid,q jsonb)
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
    WHERE r.id=target AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,target)
    AND r.id IN (SELECT travel_planner.expense_targets(h,trip)) FOR SHARE;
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

-- Never expose identity or count of an inaccessible event in the preview.
ALTER FUNCTION travel_planner.trip_reschedule_preview(text,uuid,date,date) RENAME TO trip_reschedule_preview_0341;
CREATE FUNCTION travel_planner.trip_reschedule_preview(h text,p_trip uuid,p_new_start date,p_new_end date)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT travel_planner.trip_reschedule_preview_0341(h,p_trip,p_new_start,p_new_end)
    || jsonb_build_object('calendarLinksCount',(
      SELECT count(*) FROM couple_calendar.event_source_links l
      JOIN travel_planner.activities a ON a.id=l.source_resource_id
      WHERE a.trip_id=p_trip AND l.purpose='calendar' AND l.scope='event'
        AND l.state IN ('linked','pending_sync','conflict')
        AND app_internal.can_read_resource(h,a.id) AND app_internal.can_read_resource(h,l.event_id)))
$$;

-- Reject gaps and folds rather than choosing a second local occurrence silently.
CREATE FUNCTION travel_planner.shift_instant(wall timestamp,zone text)
RETURNS timestamptz LANGUAGE plpgsql STABLE STRICT SET search_path=pg_catalog,pg_temp AS $$
DECLARE instant timestamptz:=wall AT TIME ZONE zone;
BEGIN
  IF instant AT TIME ZONE zone<>wall OR EXISTS(
    SELECT FROM (VALUES (-1),(1)) d(n)
    WHERE (instant+d.n*interval '1 day') AT TIME ZONE zone<>wall+d.n*interval '1 day'
      AND ((instant+(wall+d.n*interval '1 day'-((instant+d.n*interval '1 day') AT TIME ZONE zone))) AT TIME ZONE zone)=wall
  ) THEN RAISE EXCEPTION 'invalid DST shift' USING ERRCODE='22023'; END IF;
  RETURN instant;
END $$;

CREATE FUNCTION travel_planner.shift_day()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE a travel_planner.activities%ROWTYPE; start_utc timestamptz; end_utc timestamptz;
  delta interval:=(NEW.calendar_date-OLD.calendar_date)*interval '1 day';
BEGIN
  IF delta IS NULL OR delta=interval '0' THEN RETURN NEW; END IF;
  FOR a IN SELECT * FROM travel_planner.activities WHERE day_id=NEW.id AND start_local IS NOT NULL
      AND status NOT IN ('completed','cancelled','skipped') FOR UPDATE LOOP
    a.start_local:=a.start_local+delta;
    a.end_local:=a.end_local+delta;
    start_utc:=travel_planner.shift_instant(a.start_local,a.time_zone);
    end_utc:=travel_planner.shift_instant(a.end_local,a.time_zone);
    UPDATE travel_planner.activities SET start_local=a.start_local,end_local=a.end_local,
      start_at=start_utc,end_at=end_utc,
      start_offset_minutes=extract(epoch FROM (a.start_local-(start_utc AT TIME ZONE 'UTC')))/60,
      end_offset_minutes=extract(epoch FROM (a.end_local-(end_utc AT TIME ZONE 'UTC')))/60,
      updated_at=clock_timestamp() WHERE id=a.id;
    UPDATE account_platform.resources SET version=version+1 WHERE id=a.id;
  END LOOP;
  RETURN NEW;
END $$;
CREATE TRIGGER shift_activity_times AFTER UPDATE OF calendar_date ON travel_planner.trip_days
  FOR EACH ROW EXECUTE FUNCTION travel_planner.shift_day();

CREATE FUNCTION travel_planner.event_schedule(a travel_planner.activities)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT CASE WHEN a.start_at IS NOT NULL THEN jsonb_build_array(false,a.start_local::date,NULL,
    a.time_zone,a.start_local,a.start_at,a.start_offset_minutes,a.end_local,a.end_at,a.end_offset_minutes) END
$$;

ALTER TABLE travel_planner.activities ADD COLUMN failed_sync_link uuid;
ALTER FUNCTION travel_planner.activity_card(text,travel_planner.activities) RENAME TO activity_card_0342;
CREATE FUNCTION travel_planner.activity_card(h text,a travel_planner.activities)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT travel_planner.activity_card_0342(h,a)||jsonb_build_object(
    'visits',coalesce((SELECT jsonb_agg(jsonb_build_object('id',visit_id,'date',visited_on,'mine',mine))
        FROM travel_planner.visible_visits(h,a.trip_id) WHERE activity_id=a.id),'[]'),
    'syncFailed',EXISTS(SELECT FROM couple_calendar.event_source_links l WHERE l.id=a.failed_sync_link
      AND l.source_resource_id=a.id AND l.state='linked' AND app_internal.can_read_resource(h,l.event_id)),
    'needsSync',EXISTS(SELECT FROM couple_calendar.event_source_links l JOIN couple_calendar.events e ON e.id=l.event_id
      WHERE l.source_resource_id=a.id AND l.purpose='calendar' AND l.scope='event'
        AND l.state IN ('linked','pending_sync','conflict') AND app_internal.can_read_resource(h,e.id)
        AND (l.state<>'linked' OR (e.start_at,e.end_at,e.time_zone) IS DISTINCT FROM (a.start_at,a.end_at,a.time_zone))))
$$;

CREATE FUNCTION travel_planner.link_options(h text,target uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE a travel_planner.activities%ROWTYPE;
BEGIN
  SELECT * INTO a FROM travel_planner.activities WHERE id=target AND app_internal.can_read_resource(h,id)
    AND app_internal.can_read_resource(h,trip_id);
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object(
    'visits',coalesce((SELECT jsonb_agg(jsonb_build_object('id',v.id,'date',v.visited_on,'time',v.visited_time)
      ORDER BY v.visited_on DESC) FROM food_places.visits v WHERE v.place_id=a.place_id AND a.status='completed'
        AND app_internal.can_read_resource(h,a.place_id) AND app_internal.can_read_resource(h,v.id)),'[]'),
    'events',coalesce((SELECT jsonb_agg(jsonb_build_object('id',e.id,'version',e.version,'title',e.title,'start',e.start_local)
      ORDER BY e.start_at) FROM couple_calendar.events e
      WHERE e.status IN ('tentative','confirmed') AND NOT e.is_all_day AND app_internal.can_read_resource(h,e.id)
      AND app_internal.can_manage_calendar_event(h,e.id)
      AND NOT EXISTS(SELECT FROM couple_calendar.event_series WHERE event_id=e.id)),'[]'));
END $$;
CREATE FUNCTION travel_planner.change_source(h text,actor uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  trip uuid:=(q->>'tripId')::uuid;
  target uuid:=(q->>'id')::uuid;
  op text:=q->>'op';
  rev bigint:=(q->>'version')::bigint;
  event_rev bigint:=(q->>'eventVersion')::bigint;
  binding_rev bigint:=(q->>'linkVersion')::bigint;
  a travel_planner.activities%ROWTYPE;
  l couple_calendar.event_source_links%ROWTYPE;
  e couple_calendar.events%ROWTYPE;
  visit uuid:=(q->>'visit')::uuid;
  event_id_val uuid:=(q->>'eventId')::uuid;
  schedule jsonb;
BEGIN
  IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
    RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023'; END IF;
  PERFORM travel_planner.require_trip_access(h,trip,'edit');
  IF EXISTS(SELECT FROM travel_planner.trips WHERE id=trip AND (is_archived OR status='cancelled')) THEN
    RAISE EXCEPTION 'trip conflict' USING ERRCODE='40001'; END IF;
  SELECT * INTO a FROM travel_planner.activities WHERE id=target AND trip_id=trip
    AND app_internal.can_read_resource(h,id) FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM FROM account_platform.resources WHERE id=target AND version=rev AND deleted_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'activity conflict' USING ERRCODE='40001'; END IF;

  IF op IN ('source.visit','source.unvisit') THEN
    IF op='source.unvisit' THEN
      DELETE FROM travel_planner.activity_visit_links WHERE activity_id=a.id AND actor_id=actor;
      RETURN target;
    END IF;
    IF a.status<>'completed' OR a.place_id IS NULL OR NOT app_internal.can_read_resource(h,a.place_id) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF EXISTS(SELECT FROM travel_planner.activity_visit_links WHERE activity_id=a.id AND actor_id=actor) THEN
      RAISE EXCEPTION 'visit conflict' USING ERRCODE='40001'; END IF;
    IF visit IS NULL THEN
      visit:=app_internal.write_food_places(h,gen_random_uuid(),jsonb_build_object('op','visit',
        'place',a.place_id,'date',q->>'date','time',q->>'time','visibility','private'));
    END IF;
    PERFORM FROM food_places.visits v WHERE v.id=visit AND v.place_id=a.place_id
      AND app_internal.can_read_resource(h,v.id) FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    INSERT INTO travel_planner.activity_visit_links(activity_id,visit_id,actor_id) VALUES(a.id,visit,actor);
    RETURN target;
  END IF;

  schedule:=travel_planner.event_schedule(a);
  SELECT * INTO l FROM couple_calendar.event_source_links WHERE source_resource_id=target
    AND purpose='calendar' AND scope='event' AND state IN ('linked','pending_sync','conflict') FOR UPDATE;
  IF op IN ('source.create','source.link') THEN
    IF l.id IS NOT NULL OR a.status IN ('cancelled','skipped') THEN
      RAISE EXCEPTION 'calendar conflict' USING ERRCODE='40001'; END IF;
    IF op='source.create' THEN
      PERFORM app_internal.add_calendar_source_event(h,gen_random_uuid(),a.id,rev,
        left(a.title,160),'trip',NULL,'confirmed',schedule,NULL);
    ELSE
      IF event_rev IS NULL OR NOT EXISTS(SELECT FROM couple_calendar.events ce
        WHERE ce.id=event_id_val AND ce.status IN ('tentative','confirmed') AND NOT ce.is_all_day
          AND app_internal.can_read_resource(h,ce.id) AND app_internal.can_manage_calendar_event(h,ce.id)
          AND NOT EXISTS(SELECT FROM couple_calendar.event_series WHERE event_id=ce.id)) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
      PERFORM app_internal.link_calendar_source(h,gen_random_uuid(),event_id_val,a.id,'calendar','event',NULL,event_rev,rev);
    END IF;
    RETURN target;
  END IF;
  IF l.id IS NULL OR l.event_id IS DISTINCT FROM event_id_val OR l.id IS DISTINCT FROM (q->>'linkId')::uuid
    OR NOT app_internal.can_read_resource(h,l.event_id) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  SELECT * INTO e FROM couple_calendar.events WHERE id=l.event_id FOR UPDATE;
  IF l.version IS DISTINCT FROM binding_rev OR e.version IS DISTINCT FROM event_rev THEN
    RAISE EXCEPTION 'calendar conflict' USING ERRCODE='40001'; END IF;
  IF op IN ('source.unlink','source.cancel') THEN
    IF op='source.cancel' THEN
      IF coalesce(q->>'choice','') NOT IN ('activity','event','both') THEN
        RAISE EXCEPTION 'invalid choice' USING ERRCODE='22023'; END IF;
      IF q->>'choice' IN ('event','both') THEN
        PERFORM app_internal.cancel_calendar_event(h,gen_random_uuid(),e.id,e.version,'event',true);
      END IF;
      IF q->>'choice' IN ('activity','both') THEN
        PERFORM travel_planner.change_itinerary(h,actor,gen_random_uuid(),
          q||jsonb_build_object('op','activity.status','status','cancelled'));
      END IF;
    END IF;
    PERFORM app_internal.unlink_calendar_source(h,gen_random_uuid(),e.id,l.id,l.version);
  ELSIF op='source.pull' THEN
    IF e.is_all_day OR e.status NOT IN ('tentative','confirmed')
      OR NOT app_internal.can_propose_calendar_source(h,e.id,l.id) THEN
      RAISE EXCEPTION 'calendar unavailable' USING ERRCODE='42501'; END IF;
    UPDATE travel_planner.activities SET start_local=e.start_local,start_at=e.start_at,
      start_offset_minutes=e.start_offset_minutes,end_local=e.end_local,end_at=e.end_at,
      end_offset_minutes=e.end_offset_minutes,time_zone=e.time_zone,
      day_id=(SELECT d.id FROM travel_planner.trip_days d WHERE d.trip_id=trip
        AND d.calendar_date=e.start_date ORDER BY d.day_index LIMIT 1),updated_at=clock_timestamp()
      WHERE id=a.id;
    UPDATE account_platform.resources SET version=version+1 WHERE id=a.id;
    IF l.state<>'linked' THEN
      PERFORM app_internal.sync_calendar_source_time(h,gen_random_uuid(),e.id,l.id,e.version,l.version,rev+1,
        CASE WHEN l.state='conflict' THEN 'keep' ELSE 'confirm' END,NULL);
    END IF;
  ELSIF op IN ('source.push','source.apply') THEN
    IF op='source.apply' AND (l.pending_schedule IS DISTINCT FROM schedule OR schedule IS NULL) THEN
      RAISE EXCEPTION 'calendar conflict' USING ERRCODE='40001'; END IF;
    PERFORM app_internal.sync_calendar_source_time(h,gen_random_uuid(),e.id,l.id,e.version,l.version,rev,
      CASE WHEN op='source.apply' THEN 'apply' ELSE 'propose' END,
      CASE WHEN op='source.push' THEN schedule END);
  ELSE RAISE EXCEPTION 'invalid source op' USING ERRCODE='22023'; END IF;
  UPDATE travel_planner.activities SET failed_sync_link=NULL WHERE id=a.id AND failed_sync_link IS NOT NULL;
  RETURN target;
END $$;

-- Compare only the affected schedules. Each M05 operation has its own savepoint.
-- On failure the mismatch remains visible and retry reads exact current versions.
CREATE FUNCTION travel_planner.sync_changes(h text,actor uuid,trip uuid,previous jsonb)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE item record;
BEGIN
  FOR item IN SELECT a.id,r.version,l.id AS link,l.version AS binding,e.id AS event,e.version AS revision
    FROM travel_planner.activities a JOIN account_platform.resources r ON r.id=a.id
    JOIN couple_calendar.event_source_links l ON l.source_resource_id=a.id
    JOIN couple_calendar.events e ON e.id=l.event_id
    WHERE a.trip_id=trip AND l.purpose='calendar' AND l.scope='event' AND l.state='linked'
      AND previous ? a.id::text AND a.start_at IS NOT NULL
      AND previous->(a.id::text) IS DISTINCT FROM travel_planner.event_schedule(a)
      AND app_internal.can_read_resource(h,a.id) AND app_internal.can_read_resource(h,e.id)
      AND app_internal.can_manage_calendar_event(h,e.id)
    ORDER BY a.id LOOP
    BEGIN
      PERFORM travel_planner.change_source(h,actor,jsonb_build_object('op','source.push','tripId',trip,
        'id',item.id,'version',item.version,'linkId',item.link,'linkVersion',item.binding,
        'eventId',item.event,'eventVersion',item.revision,'confirmed',true));
    EXCEPTION WHEN SQLSTATE '42501' OR SQLSTATE '40001' OR SQLSTATE '22023' OR undefined_function
      OR check_violation OR raise_exception OR connection_exception THEN
      UPDATE travel_planner.activities SET failed_sync_link=item.link WHERE id=item.id;
    END;
  END LOOP;
END $$;
ALTER FUNCTION app_internal.read_travel_planner(text,jsonb) RENAME TO read_travel_planner_0344;
ALTER FUNCTION app_internal.write_travel_planner(text,uuid,jsonb) RENAME TO write_travel_planner_0344;

CREATE FUNCTION app_internal.read_travel_planner(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE data jsonb; trip uuid:=(q->>'id')::uuid;
BEGIN
  IF q->>'view'='sourceOptions' THEN RETURN travel_planner.link_options(h,(q->>'id')::uuid); END IF;
  data:=app_internal.read_travel_planner_0344(h,q);
  IF data ? 'history' THEN
    -- Event counts, private booking state and proposed dates are snapshots.
    -- Keep the change summary, never replay historical ACL decisions.
    RETURN data||jsonb_build_object('history',coalesce((
      SELECT jsonb_agg(CASE WHEN x->>'action'='trip.reschedule'
        THEN x||jsonb_build_object('details',(x->'details')-'calendarLinksCount'-'confirmedBookings')
        ELSE x END ORDER BY pos) FROM jsonb_array_elements(data->'history') WITH ORDINALITY hitem(x,pos)
    ),'[]'));
  ELSIF q->>'view'='preparation' THEN
    RETURN data||jsonb_build_object('targets',coalesce((
      SELECT jsonb_agg(CASE WHEN v.visit_id IS NULL THEN t
        ELSE t||jsonb_build_object('title','Lượt ghé · '||v.visited_on::text,'visit',true) END)
      FROM jsonb_array_elements(data->'targets') t
      LEFT JOIN (SELECT DISTINCT visit_id,visited_on FROM travel_planner.visible_visits(h,trip)) v ON v.visit_id=(t->>'id')::uuid
    ),'[]'));
  END IF;
  RETURN data;
END $$;

CREATE FUNCTION app_internal.write_travel_planner(h text,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid:=app_internal.session_actor(h);
  fingerprint text:=encode(sha256(convert_to(q::text,'UTF8')),'hex');
  prior app_internal.command_receipts%ROWTYPE;
  trip uuid:=(q->>'tripId')::uuid;
  result uuid;
  op text:=q->>'op';
  previous jsonb;
  d integer;
BEGIN
  IF actor IS NULL OR cmd IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('trips:'||actor::text||cmd::text,0));
  IF op='trip.reschedule' OR (op='activity.save' AND q->>'id' IS NOT NULL) THEN
    IF op='trip.reschedule' THEN trip:=(q->>'id')::uuid; END IF;
    PERFORM travel_planner.require_trip_access(h,trip,'edit');
    IF EXISTS(SELECT FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd) THEN
      RETURN app_internal.write_travel_planner_0344(h,cmd,q);
    END IF;
    SELECT jsonb_object_agg(a.id,travel_planner.event_schedule(a)) INTO previous
      FROM travel_planner.activities a WHERE a.trip_id=trip AND app_internal.can_read_resource(h,a.id);
    result:=app_internal.write_travel_planner_0344(h,cmd,q);
    IF op='trip.reschedule' AND q->>'mode'='shift_by_offset' THEN
      SELECT least(60,end_date-start_date+1) INTO d FROM travel_planner.trips WHERE id=trip;
      UPDATE account_platform.resources SET version=version+1 WHERE id IN (
        SELECT a.id FROM travel_planner.activities a WHERE a.trip_id=trip AND a.day_id IS NULL
        AND previous->a.id::text IS DISTINCT FROM 'null'::jsonb AND a.start_at IS NULL);
      UPDATE account_platform.resources SET version=version+1 WHERE id IN (
        SELECT a.id FROM travel_planner.activities a JOIN travel_planner.trip_days td ON td.id=a.day_id
          WHERE a.trip_id=trip AND td.day_index>d);
      UPDATE travel_planner.activities SET day_id=NULL,updated_at=clock_timestamp()
        WHERE trip_id=trip AND day_id IN (SELECT id FROM travel_planner.trip_days WHERE trip_id=trip AND day_index>d);
      UPDATE travel_planner.trip_days SET calendar_date=NULL WHERE trip_id=trip AND day_index>d;
      INSERT INTO travel_planner.trip_days(trip_id,day_index,calendar_date,time_zone)
        SELECT trip,i,t.start_date+i-1,t.time_zone FROM travel_planner.trips t CROSS JOIN generate_series(1,d) i
        WHERE t.id=trip ON CONFLICT(trip_id,day_index) DO UPDATE SET calendar_date=excluded.calendar_date
          WHERE travel_planner.trip_days.calendar_date IS NULL;
    END IF;
    IF op='activity.save' OR q->'syncCalendar'='true'::jsonb THEN
      PERFORM travel_planner.sync_changes(h,actor,trip,previous);
    END IF;
    RETURN result;
  ELSIF op NOT LIKE 'source.%' THEN
    IF op='item.save' AND nullif(q->>'related','') IS NOT NULL AND NOT EXISTS(
      SELECT FROM travel_planner.expense_targets_0344(h,trip) t WHERE t=nullif(q->>'related','')::uuid
    ) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF op='activity.status' AND q->>'status'='cancelled' AND EXISTS(
      SELECT FROM couple_calendar.event_source_links WHERE source_resource_id=(q->>'id')::uuid
       AND state IN ('linked','pending_sync','conflict') AND app_internal.can_read_resource(h,event_id)
    ) THEN RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023'; END IF;
    RETURN app_internal.write_travel_planner_0344(h,cmd,q);
  END IF;
  PERFORM travel_planner.require_trip_access(h,trip,'edit');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M04' OR prior.request_hash<>fingerprint THEN RAISE EXCEPTION 'different command' USING ERRCODE='40001'; END IF;
    IF NOT app_internal.can_read_resource(h,prior.result_ref) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    RETURN prior.result_ref;
  END IF;
  result:=travel_planner.change_source(h,actor,q);
  IF op NOT IN ('source.visit','source.unvisit') THEN
    UPDATE account_platform.resources SET version=version+1 WHERE id=trip;
    UPDATE travel_planner.trips SET updated_at=clock_timestamp() WHERE id=trip;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M04',q->>'op',fingerprint,result);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,'M04',q->>'op',trip);
  RETURN result;
EXCEPTION WHEN data_exception OR check_violation OR not_null_violation THEN
  RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA travel_planner FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_travel_planner_0344(text,jsonb),app_internal.write_travel_planner_0344(text,uuid,jsonb),
  app_internal.read_travel_planner(text,jsonb),app_internal.write_travel_planner(text,uuid,jsonb) FROM PUBLIC,ourspace_runtime;
GRANT EXECUTE ON FUNCTION app_internal.read_travel_planner(text,jsonb),
  app_internal.write_travel_planner(text,uuid,jsonb) TO ourspace_runtime;
