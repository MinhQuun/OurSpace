-- D22. A job stores the requested scope, never a stale copy of data or ACLs.
CREATE TABLE travel_planner.export_requests (
  job_id uuid PRIMARY KEY REFERENCES account_platform.export_jobs(id),
  trip_id uuid NOT NULL REFERENCES travel_planner.trips(id)
);
CREATE INDEX export_requests_trip ON travel_planner.export_requests(trip_id);
CREATE TABLE travel_planner.trash_contents (
  item_id uuid PRIMARY KEY REFERENCES account_platform.trashed_items(id),
  active_ids uuid[] NOT NULL,
  visible_refs uuid[] NOT NULL
);
CREATE TABLE travel_planner.document_cleanup (
  object_key uuid PRIMARY KEY,
  queued_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE travel_planner.export_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.export_requests FORCE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.trash_contents ENABLE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.trash_contents FORCE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.document_cleanup ENABLE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.document_cleanup FORCE ROW LEVEL SECURITY;
REVOKE ALL ON travel_planner.export_requests,travel_planner.trash_contents,travel_planner.document_cleanup
  FROM PUBLIC,ourspace_runtime;

CREATE FUNCTION travel_planner.trip_refs(h text,trip uuid)
RETURNS uuid[] LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  WITH activities AS (
    SELECT a.id,a.place_id FROM travel_planner.activities a
    WHERE a.trip_id=trip AND app_internal.can_read_resource(h,a.id)
  )
  SELECT ARRAY(
    SELECT id FROM (
      SELECT place_id AS id FROM activities
      UNION SELECT place_id FROM travel_planner.trip_destinations WHERE trip_id=trip
      UNION SELECT source_id FROM travel_planner.memory_links WHERE trip_id=trip
      UNION SELECT media_id FROM travel_planner.recap_media(h,trip)
      UNION SELECT visit_id FROM travel_planner.visible_visits(h,trip)
      UNION SELECT l.event_id FROM couple_calendar.event_source_links l
        JOIN activities a ON a.id=l.source_resource_id WHERE l.state<>'unlinked'
      UNION SELECT expense_id FROM budget_savings.expense_sources
        WHERE source_id IN (SELECT travel_planner.expense_targets(h,trip))
    ) refs WHERE id IS NOT NULL AND app_internal.can_read_resource(h,id)
  )
$$;

CREATE FUNCTION travel_planner.export_trip(h text,job uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE t travel_planner.trips%ROWTYPE; itinerary jsonb;
BEGIN
  SELECT p.* INTO t FROM travel_planner.export_requests x
    JOIN account_platform.export_jobs j ON j.id=x.job_id
    JOIN travel_planner.trips p ON p.id=x.trip_id
    WHERE x.job_id=job AND j.account_id=app_internal.session_actor(h)
      AND j.status='completed' AND app_internal.can_read_resource(h,p.id);
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  itinerary:=travel_planner.read_itinerary(h,t.id);
  RETURN jsonb_build_object(
    'format','ourspace.trip.v1','generatedAt',statement_timestamp(),
    'scope','Dữ liệu và liên kết theo quyền hiện tại. Không gồm tệp gốc, tài liệu và mã đặt chỗ.',
    'trip',travel_planner.trip_card(h,t)-'partner'-'grant'-'ownerId',
    'days',itinerary->'days',
    'activities',coalesce((SELECT jsonb_agg((a-'participants') #- '{calendarLink,event,review}' ORDER BY pos)
      FROM jsonb_array_elements(itinerary->'activities') WITH ORDINALITY r(a,pos)),'[]'),
    'services',coalesce((SELECT jsonb_agg(s-'private_reference' ORDER BY pos)
      FROM jsonb_array_elements(travel_planner.read_services(h,t.id)->'services') WITH ORDINALITY r(s,pos)),'[]'),
    'checklists',coalesce((SELECT jsonb_agg(to_jsonb(c)||jsonb_build_object('items',coalesce((
      SELECT jsonb_agg((to_jsonb(i)-'assignee_id'-'related_id')||jsonb_build_object(
        'related_id',CASE WHEN app_internal.can_read_resource(h,i.related_id) THEN i.related_id END)
        ORDER BY i.created_at,i.id)
      FROM travel_planner.checklist_items i WHERE i.checklist_id=c.id AND NOT i.is_deleted),'[]'))
      ORDER BY c.created_at,c.id) FROM travel_planner.checklists c WHERE c.trip_id=t.id),'[]'),
    'budget',travel_planner.trip_budget(h,t.id),
    'recap',travel_planner.recap(h,t.id)
  );
END $$;

CREATE FUNCTION travel_planner.trash_trip(h text,actor uuid,trip uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE item uuid; ids uuid[]; refs uuid[];
BEGIN
  IF q->>'version' IS NULL THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
  PERFORM travel_planner.require_trip_access(h,trip,'owner',(q->>'version')::bigint);
  INSERT INTO account_platform.trashed_items(owner_id,source_module,source_type,source_id,title_key)
    SELECT actor,'M04','trip',id,title FROM travel_planner.trips WHERE id=trip RETURNING id INTO item;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  DELETE FROM travel_planner.trash_contents WHERE item_id IN
    (SELECT id FROM account_platform.trashed_items WHERE source_id=trip AND state='restored');
  refs:=travel_planner.trip_refs(h,trip);
  -- Snapshot only currently live children. Never revive a previously deleted activity.
  WITH removed AS (
    UPDATE account_platform.resources SET deleted_at=clock_timestamp(),version=version+1
    WHERE module='M04' AND deleted_at IS NULL AND (id=trip
      OR id IN (SELECT id FROM travel_planner.activities WHERE trip_id=trip)
      OR id IN (SELECT id FROM travel_planner.services WHERE trip_id=trip)) RETURNING id
  ) SELECT array_agg(id) INTO ids FROM removed;
  INSERT INTO travel_planner.trash_contents VALUES(item,ids,refs);
  UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp()
    WHERE revoked_at IS NULL AND resource_id=ANY(ids);
  UPDATE travel_planner.documents SET shared_grant_id=NULL,can_download=false,version=version+1
    WHERE trip_id=trip AND shared_grant_id IS NOT NULL;
  DELETE FROM travel_planner.export_requests WHERE trip_id=trip;
  RETURN item;
END $$;

CREATE FUNCTION travel_planner.purge_trip(trip uuid,actor uuid)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE ids uuid[]; link record; command uuid;
BEGIN
  ids:=ARRAY(SELECT trip UNION SELECT id FROM travel_planner.activities WHERE trip_id=trip
    UNION SELECT id FROM travel_planner.services WHERE trip_id=trip);
  FOR link IN UPDATE couple_calendar.event_source_links SET state='unlinked',version=version+1,
    updated_at=clock_timestamp(),updated_by=actor WHERE source_resource_id=ANY(ids) AND state<>'unlinked'
    RETURNING id,version,event_id
  LOOP
    command:=gen_random_uuid();
    INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
      VALUES(actor,command,'M05','calendar.source.unlink',encode(sha256(convert_to(link.id::text,'UTF8')),'hex'),link.id);
    INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
      VALUES(gen_random_uuid(),actor,command,'M05','calendar.source.unlink',link.event_id);
    INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
      VALUES(gen_random_uuid(),actor,command,'M05',link.id,link.version,'calendar.source.unlinked');
  END LOOP;
  UPDATE media_library.media_usage_links SET revoked_at=clock_timestamp(),revoked_by=actor
    WHERE consumer_module='M04' AND consumer_resource_id=ANY(ids) AND revoked_at IS NULL;
  DELETE FROM budget_savings.expense_sources WHERE source_id=ANY(ids);
  DELETE FROM travel_planner.memory_links WHERE trip_id=trip;
  DELETE FROM travel_planner.activity_visit_links WHERE activity_id=ANY(ids);
  DELETE FROM travel_planner.checklist_items WHERE checklist_id IN
    (SELECT id FROM travel_planner.checklists WHERE trip_id=trip);
  DELETE FROM travel_planner.checklists WHERE trip_id=trip;
  DELETE FROM travel_planner.budget_lines WHERE trip_id=trip;
  INSERT INTO travel_planner.document_cleanup(object_key)
    SELECT object_key FROM travel_planner.documents WHERE trip_id=trip;
  DELETE FROM travel_planner.documents WHERE trip_id=trip;
  DELETE FROM travel_planner.service_activities WHERE service_id=ANY(ids) OR activity_id=ANY(ids);
  DELETE FROM travel_planner.services WHERE trip_id=trip;
  DELETE FROM travel_planner.trip_stops WHERE trip_id=trip;
  -- Internal itinerary, days, destinations and history cascade. Identity tombstones remain.
  DELETE FROM travel_planner.trips WHERE id=trip;
END $$;

CREATE FUNCTION app_internal.apply_trip_trash_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE ids uuid[]; command uuid:=gen_random_uuid();
BEGIN
  IF OLD.state=NEW.state THEN RETURN NEW; END IF;
  SELECT active_ids INTO ids FROM travel_planner.trash_contents WHERE item_id=OLD.id;
  IF NOT FOUND THEN RETURN NEW; END IF;
  PERFORM 1 FROM account_platform.resources WHERE id=OLD.source_id AND module='M04'
    AND kind='trip' AND owner_id=OLD.owner_id AND deleted_at IS NOT NULL FOR UPDATE;
  IF NOT FOUND OR OLD.state<>'trashed' THEN
    RAISE EXCEPTION 'trip recovery unavailable' USING ERRCODE='23505'; END IF;
  IF NEW.state='restored' THEN
    IF OLD.expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'restore expired' USING ERRCODE='23505'; END IF;
    UPDATE account_platform.resources SET deleted_at=NULL,version=version+1
      WHERE id=ANY(ids) AND module='M04' AND deleted_at IS NOT NULL;
    PERFORM travel_planner.log_history(OLD.source_id,OLD.owner_id,'trip.restore',
      'Đã khôi phục riêng tư. Các liên kết được kiểm tra theo quyền hiện tại.');
  ELSIF NEW.state='purged' THEN
    PERFORM travel_planner.purge_trip(OLD.source_id,OLD.owner_id);
    DELETE FROM travel_planner.trash_contents WHERE item_id=OLD.id;
    UPDATE account_platform.trashed_items SET title_key='Đã xóa' WHERE source_id=OLD.source_id AND source_module='M04';
  ELSE RAISE EXCEPTION 'invalid trash transition' USING ERRCODE='23505'; END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(OLD.owner_id,command,'M04','trash.'||NEW.state,
      encode(sha256(convert_to(jsonb_build_array(OLD.id,NEW.state)::text,'UTF8')),'hex'),OLD.source_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),OLD.owner_id,command,'M04','trash.'||NEW.state,OLD.source_id);
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION app_internal.apply_trip_trash_transition() FROM PUBLIC,ourspace_runtime;
CREATE TRIGGER trashed_items_apply_trip_transition AFTER UPDATE OF state ON account_platform.trashed_items
  FOR EACH ROW WHEN (OLD.source_module='M04' AND OLD.source_type='trip')
  EXECUTE FUNCTION app_internal.apply_trip_trash_transition();

CREATE FUNCTION travel_planner.trip_library(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  result jsonb;
  year_filter integer := nullif(q->>'year', '')::integer;
  archived_filter boolean := coalesce((q->>'archived')::boolean, false);
  search_text text := lower(btrim(coalesce(q->>'text', '')));
  status_filter text := nullif(q->>'status', '');
  kind_filter text := nullif(q->>'kind', '');
  sort_mode text := coalesce(nullif(q->>'sort', ''), 'updated');
  by_filter text := coalesce(q->>'by', '');
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;

  -- Library / Search view (strictly ACL-filtered before search/count; never searches restricted docs)
  WITH visible AS MATERIALIZED (
    SELECT t.*, r.owner_id, r.created_at AS res_created_at
    FROM travel_planner.trips t
    JOIN account_platform.resources r ON r.id = t.id
    WHERE r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
      AND app_internal.can_read_resource(h, t.id)
      AND t.is_archived = archived_filter
      AND (status_filter IS NULL OR
        (status_filter = 'upcoming' AND t.start_date IS NOT NULL AND t.start_date >= current_date
          AND t.status IN ('planning','ready'))
        OR (status_filter <> 'upcoming' AND t.status = status_filter))
      AND (kind_filter IS NULL OR t.trip_kind = kind_filter)
      AND (year_filter IS NULL OR (t.start_date IS NOT NULL AND extract(year FROM t.start_date)::int = year_filter))
      AND (by_filter = '' OR (by_filter = 'me') = (r.owner_id = actor))
      AND (nullif(q->>'participant','') IS NULL OR
        (q->>'participant'='both')=EXISTS(
          SELECT FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=t.id AND g.revoked_at IS NULL AND s.state='active'))
      AND (q->>'goal' IS DISTINCT FROM 'true' OR
        (t.related_goal_id IS NOT NULL AND app_internal.can_read_resource(h,t.related_goal_id)))
      AND (q->>'memories' IS DISTINCT FROM 'true' OR (
        EXISTS(SELECT FROM travel_planner.recap_media(h,t.id))
        OR EXISTS(SELECT FROM travel_planner.recap_diaries(h,t.id))
        OR EXISTS(SELECT FROM travel_planner.visible_visits(h,t.id))
        OR EXISTS(SELECT FROM travel_planner.memory_links l WHERE l.trip_id=t.id
          AND app_internal.can_read_resource(h,l.source_id))))
      AND (search_text = '' OR strpos(lower(concat_ws(' ',
        t.title,
        t.description,
        t.tentative_period,
        (SELECT string_agg(d.name || ' ' || d.country || ' ' || d.region, ' ')
         FROM travel_planner.trip_destinations d WHERE d.trip_id = t.id)
      )), search_text) > 0)
  ), ordered AS (
    SELECT v.*, row_number() OVER (
      ORDER BY
        CASE WHEN sort_mode = 'start' THEN v.start_date END ASC NULLS LAST,
        CASE WHEN sort_mode = 'created' THEN v.res_created_at END DESC,
        CASE WHEN sort_mode = 'title' THEN lower(v.title) END ASC,
        v.updated_at DESC,
        v.id
    ) AS pos
    FROM visible v
  ), page AS (
    SELECT * FROM ordered ORDER BY pos
    LIMIT 24 OFFSET greatest(0, coalesce((q->>'offset')::int, 0))
  )
  SELECT jsonb_build_object(
    'count', (SELECT count(*)::int FROM visible),
    'size', 24,
    'trips', coalesce((
      SELECT jsonb_agg(travel_planner.trip_card(h, t) ORDER BY page.pos)
      FROM page JOIN travel_planner.trips t USING (id)
    ), '[]'::jsonb)
  ) INTO result;
  RETURN result;
EXCEPTION WHEN data_exception THEN
  RAISE EXCEPTION 'invalid filter' USING ERRCODE = '22023';
END $$;

ALTER FUNCTION app_internal.read_travel_planner(text,jsonb) RENAME TO read_travel_planner_0346;
ALTER FUNCTION app_internal.write_travel_planner(text,uuid,jsonb) RENAME TO write_travel_planner_0346;

CREATE FUNCTION app_internal.read_travel_planner(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF q->>'view'='library' THEN RETURN travel_planner.trip_library(h,q); END IF;
  IF q->>'view'='export_read' THEN RETURN travel_planner.export_trip(h,(q->>'job')::uuid); END IF;
  IF q->>'view'='detail' THEN
    RETURN app_internal.read_travel_planner_0346(h,q)||jsonb_build_object('missingAfterRestore',EXISTS(
      SELECT FROM account_platform.trashed_items i JOIN travel_planner.trash_contents c ON c.item_id=i.id
      WHERE i.source_id=(q->>'id')::uuid AND i.owner_id=app_internal.session_actor(h)
        AND i.state='restored' AND NOT c.visible_refs <@ travel_planner.trip_refs(h,i.source_id)
    ));
  END IF;
  RETURN app_internal.read_travel_planner_0346(h,q);
END $$;

CREATE FUNCTION app_internal.write_travel_planner(h text,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid:=app_internal.session_actor(h);
  fingerprint text:=encode(sha256(convert_to(q::text,'UTF8')),'hex');
  prior app_internal.command_receipts%ROWTYPE;
  trip uuid:=(q->>'tripId')::uuid;
  result uuid;
  op text:=coalesce(q->>'op','');
BEGIN
  IF op NOT IN ('trip.trash','trip.export') THEN RETURN app_internal.write_travel_planner_0346(h,cmd,q); END IF;
  IF actor IS NULL OR cmd IS NULL OR trip IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('trips:'||actor::text||cmd::text,0));
  IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
    RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023'; END IF;
  IF op='trip.export' THEN PERFORM travel_planner.require_trip_access(h,trip,'read'); END IF;
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M04' OR prior.request_hash<>fingerprint THEN RAISE EXCEPTION 'different command' USING ERRCODE='40001'; END IF;
    IF op='trip.trash' AND NOT EXISTS(SELECT FROM account_platform.trashed_items
      WHERE id=prior.result_ref AND owner_id=actor AND state='trashed') THEN
      RAISE EXCEPTION 'stale version' USING ERRCODE='40001'; END IF;
    RETURN prior.result_ref;
  END IF;
  IF op='trip.trash' THEN
    result:=travel_planner.trash_trip(h,actor,trip,q);
  ELSE
    result:=gen_random_uuid();
    INSERT INTO account_platform.export_jobs(id,account_id,scope,status,result_ref,completed_at)
      VALUES(result,actor,CASE WHEN (travel_planner.trip_access_info(h,trip)->>'isShared')::boolean
        THEN 'shared' ELSE 'personal' END,'completed','m04.trip:'||result,clock_timestamp());
    INSERT INTO travel_planner.export_requests VALUES(result,trip);
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M04',op,fingerprint,result);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,'M04',op,trip);
  RETURN result;
EXCEPTION WHEN data_exception OR check_violation OR not_null_violation THEN
  RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA travel_planner FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_travel_planner_0346(text,jsonb),app_internal.write_travel_planner_0346(text,uuid,jsonb),
  app_internal.read_travel_planner(text,jsonb),app_internal.write_travel_planner(text,uuid,jsonb) FROM PUBLIC,ourspace_runtime;
GRANT EXECUTE ON FUNCTION app_internal.read_travel_planner(text,jsonb),
  app_internal.write_travel_planner(text,uuid,jsonb) TO ourspace_runtime;
