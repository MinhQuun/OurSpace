-- D20 / TP-17. Only references live in M04. A visit is always a real M03 row.
CREATE TABLE travel_planner.memory_links (
  trip_id uuid NOT NULL REFERENCES travel_planner.trips(id),
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source_id uuid REFERENCES account_platform.resources(id) ON DELETE SET NULL,
  linked_by uuid NOT NULL REFERENCES account_platform.accounts(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(trip_id,source_id)
);
CREATE INDEX memory_links_source ON travel_planner.memory_links(source_id);
ALTER TABLE travel_planner.memory_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.memory_links FORCE ROW LEVEL SECURITY;
REVOKE ALL ON travel_planner.memory_links FROM PUBLIC,ourspace_runtime;

CREATE FUNCTION travel_planner.recap_media(h text,trip uuid)
RETURNS TABLE(usage_id uuid,media_id uuid,title text,mime text,variant uuid,target uuid,source_kind text)
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  WITH sources AS (
    SELECT trip AS id,'M04' AS module,'trip' AS kind
    UNION SELECT trip,'M04','trip_recap'
    UNION SELECT a.id,'M04','activity' FROM travel_planner.activities a
      WHERE a.trip_id=trip AND app_internal.can_read_resource(h,a.id)
    UNION SELECT visit_id,'M03','visit' FROM travel_planner.visible_visits(h,trip)
  )
  SELECT u.id,m.id,m.title,m.mime_type,u.variant_id,s.id,s.kind
    FROM sources s JOIN media_library.media_usage_links u
      ON u.consumer_resource_id=s.id AND u.consumer_module=s.module AND u.usage_type=s.kind
    JOIN media_library.media m ON m.id=u.media_id
    WHERE app_internal.can_read_resource(h,trip) AND u.revoked_at IS NULL
      AND app_internal.can_read_resource(h,m.id) AND u.placement_id=s.id
      AND (u.variant_id IS NULL OR EXISTS(
        SELECT FROM media_library.media_variants v WHERE v.media_id=m.id AND v.id=u.variant_id AND v.state='ready'))
$$;

CREATE FUNCTION travel_planner.recap_diaries(h text,trip uuid)
RETURNS TABLE(id uuid,title text,event_date date,version bigint,direct boolean)
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  WITH linked AS (
    SELECT m.source_id AS id,true AS direct FROM travel_planner.memory_links m WHERE m.trip_id=trip
    UNION SELECT d.diary_id,false FROM food_places.diary_links d
      JOIN travel_planner.visible_visits(h,trip) v ON v.visit_id=d.visit_id
  )
  SELECT d.id,d.title,d.event_date,d.version,bool_or(l.direct)
    FROM linked l CROSS JOIN LATERAL app_internal.read_diary_entry(h,l.id) d
    WHERE app_internal.can_read_resource(h,trip) AND d.status NOT IN ('trashed','archived')
    GROUP BY d.id,d.title,d.event_date,d.version
$$;

CREATE FUNCTION travel_planner.recap_visits(h text,trip uuid)
RETURNS TABLE(id uuid,place_id uuid,name text,visited_on date,owned boolean)
LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT DISTINCT v.visit_id,p.id,p.name,v.visited_on,r.owner_id=app_internal.session_actor(h)
    FROM travel_planner.visible_visits(h,trip) v
    JOIN travel_planner.activities a ON a.id=v.activity_id
    JOIN food_places.places p ON p.id=a.place_id
    JOIN account_platform.resources r ON r.id=v.visit_id
$$;

CREATE FUNCTION travel_planner.recap(h text,trip uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE t travel_planner.trips%ROWTYPE;
BEGIN
  SELECT * INTO t FROM travel_planner.trips WHERE id=trip AND app_internal.can_read_resource(h,id);
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object(
    'missing',EXISTS(SELECT FROM travel_planner.memory_links l
      WHERE l.trip_id=trip AND l.linked_by=app_internal.session_actor(h)
      AND (l.source_id IS NULL OR NOT app_internal.can_read_resource(h,l.source_id))),
    'days',CASE WHEN t.status='completed' AND t.date_certainty='confirmed'
      AND t.start_date IS NOT NULL AND t.end_date>=t.start_date THEN t.end_date-t.start_date+1 END,
    'activities',coalesce((SELECT jsonb_agg(jsonb_build_object('id',a.id,'title',a.title,
        'status',a.status,'note',a.completion_note,'actualTime',a.actual_time_note) ORDER BY a.start_at,a.id)
      FROM travel_planner.activities a WHERE a.trip_id=trip AND app_internal.can_read_resource(h,a.id)
        AND a.status IN ('completed','skipped','cancelled')),'[]'),
    'visits',coalesce((SELECT jsonb_agg(to_jsonb(v) ORDER BY visited_on,id)
      FROM travel_planner.recap_visits(h,trip) v),'[]'),
    'media',coalesce((SELECT jsonb_agg(to_jsonb(m) ORDER BY m.title,m.usage_id)
      FROM travel_planner.recap_media(h,trip) m),'[]'),
    'diaries',coalesce((SELECT jsonb_agg(to_jsonb(d) ORDER BY d.event_date DESC,d.id)
      FROM travel_planner.recap_diaries(h,trip) d),'[]'),
    'books',coalesce((SELECT jsonb_agg(jsonb_build_object('id',b.id,'title',b.title,'source',b.source)
      ORDER BY l.created_at DESC)
      FROM travel_planner.memory_links l JOIN account_platform.resources r ON r.id=l.source_id
      CROSS JOIN LATERAL app_internal.read_photobook_source(h,l.source_id,'current') b
      WHERE l.trip_id=trip AND r.kind='photobook' AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,r.id)),'[]'),
    'totals',travel_planner.trip_budget(h,trip)->'totals'
  );
END $$;

-- M01 creates and owns every book, page, element and snapshot. The first
-- page is a travel title page. Each selection gets its own editable page.
CREATE FUNCTION travel_planner.create_travel_book(h text,trip uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid:=app_internal.session_actor(h);
  book uuid;
  page uuid;
  item jsonb;
  role_input text:=coalesce(q->>'role','private');
  audience uuid;
  media record;
  diary record;
  visit record;
  source uuid;
  label text:=btrim(q->>'title');
  template jsonb;
BEGIN
  IF label IS NULL OR length(label) NOT BETWEEN 1 AND 150
    OR jsonb_typeof(q->'items') IS DISTINCT FROM 'array' OR jsonb_array_length(q->'items')<1
    OR role_input NOT IN ('private','editor','viewer','commenter')
    OR (role_input<>'private' AND q->'shareConfirmed' IS DISTINCT FROM 'true'::jsonb) THEN
    RAISE EXCEPTION 'invalid book' USING ERRCODE='22023'; END IF;
  IF NOT EXISTS(SELECT FROM travel_planner.trips WHERE id=trip AND status='completed') THEN
    RAISE EXCEPTION 'trip conflict' USING ERRCODE='40001'; END IF;
  template:=jsonb_build_array(jsonb_build_object('type','text','role','canvas','text',label,
    'layout',jsonb_build_object('x',0.12,'y',0.34,'width',0.76,'height',0.32)));
  book:=app_internal.register_photobook_with_presentation(h,gen_random_uuid(),label,NULL,'landscape',
    'warm','travel-memory',role_input,template,NULL::uuid);
  IF role_input<>'private' THEN
    SELECT g.grantee_id INTO audience FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces cs ON cs.id=g.space_id AND cs.state='active'
      WHERE g.resource_id=book AND g.revoked_at IS NULL AND g.role=role_input FOR SHARE OF g;
    IF audience IS NULL OR audience IS DISTINCT FROM (q->>'recipient')::uuid THEN
      RAISE EXCEPTION 'sharing denied' USING ERRCODE='42501'; END IF;
  END IF;
  FOR item IN SELECT value FROM jsonb_array_elements(q->'items') LOOP
    source:=(item->>'id')::uuid;
    page:=app_internal.create_photobook_page(h,gen_random_uuid(),book,
      (SELECT version FROM photobooks.photobooks WHERE id=book),NULL,NULL);
    IF item->>'kind'='media' THEN
      SELECT * INTO media FROM travel_planner.recap_media(h,trip) WHERE usage_id=source AND mime LIKE 'image/%';
      IF NOT FOUND OR (audience IS NOT NULL AND NOT app_internal.media_actor_can_read(audience,media.media_id)) THEN
        RAISE EXCEPTION 'media sharing denied' USING ERRCODE='42501'; END IF;
      PERFORM app_internal.place_photobook_page_media(h,gen_random_uuid(),book,page,1,
        gen_random_uuid(),media.media_id,media.variant,true);
    ELSIF item->>'kind'='diary' THEN
      SELECT * INTO diary FROM travel_planner.recap_diaries(h,trip) WHERE id=source;
      IF NOT FOUND THEN RAISE EXCEPTION 'diary unavailable' USING ERRCODE='42501'; END IF;
      IF diary.version IS DISTINCT FROM (item->>'version')::bigint THEN
        RAISE EXCEPTION 'diary conflict' USING ERRCODE='40001'; END IF;
      PERFORM app_internal.create_diary_photobook_snapshot(h,gen_random_uuid(),source,
        diary.version,book,page,1,ARRAY[]::uuid[],true);
    ELSIF item->>'kind'='visit' THEN
      SELECT * INTO visit FROM travel_planner.recap_visits(h,trip) WHERE id=source;
      IF NOT FOUND OR (audience IS NOT NULL AND (
          NOT app_internal.resource_actor_can_read(audience,visit.place_id) OR
          (NOT visit.owned AND NOT app_internal.resource_actor_can_read(audience,source)))) THEN
        RAISE EXCEPTION 'visit sharing denied' USING ERRCODE='42501'; END IF;
      IF visit.name IS DISTINCT FROM item->>'name' OR visit.visited_on IS DISTINCT FROM (item->>'date')::date THEN
        RAISE EXCEPTION 'visit conflict' USING ERRCODE='40001'; END IF;
      PERFORM app_internal.add_photobook_page_text_element(h,gen_random_uuid(),book,page,1,
        gen_random_uuid(),visit.name||' · '||visit.visited_on::text,true);
    ELSE RAISE EXCEPTION 'invalid selection' USING ERRCODE='22023'; END IF;
  END LOOP;
  RETURN book;
END $$;

CREATE FUNCTION travel_planner.change_memory(h text,actor uuid,trip uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE op text:=q->>'op'; source uuid:=(q->>'source')::uuid; consumer_id uuid:=coalesce((q->>'target')::uuid,trip);
BEGIN
  IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
    RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023'; END IF;
  IF NOT EXISTS(SELECT FROM travel_planner.trips WHERE id=trip AND NOT is_archived AND status<>'cancelled') THEN
    RAISE EXCEPTION 'trip conflict' USING ERRCODE='40001'; END IF;
  IF op IN ('memory.attach','memory.detach') THEN
    IF consumer_id<>trip AND NOT EXISTS(SELECT FROM travel_planner.activities a
        WHERE a.trip_id=trip AND a.id=consumer_id AND app_internal.can_read_resource(h,a.id)) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF op='memory.attach' THEN
      PERFORM app_internal.register_media_usage_link(h,gen_random_uuid(),source,NULL,
        'M04',consumer_id,consumer_id,CASE WHEN consumer_id=trip THEN 'trip' ELSE 'activity' END,true);
    ELSE
      IF NOT EXISTS(SELECT FROM travel_planner.recap_media(h,trip) m WHERE m.usage_id=source AND m.target=consumer_id) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
      PERFORM app_internal.revoke_media_usage_link_by_consumer(h,gen_random_uuid(),source,'M04',consumer_id,consumer_id,true);
    END IF;
    RETURN trip;
  ELSIF op='memory.book' THEN
    source:=travel_planner.create_travel_book(h,trip,q);
  ELSIF op='memory.write' THEN
    source:=app_internal.create_diary_entry_with_metadata(h,gen_random_uuid(),
      (q->>'date')::date,q->>'title',coalesce(q->>'body',''),NULL,'{}'::text[]);
  ELSIF op IN ('memory.diary','memory.unlink') THEN
    IF NOT EXISTS(SELECT FROM app_internal.read_diary_entry(h,source) WHERE status NOT IN ('trashed','archived')) THEN
      RAISE EXCEPTION 'diary unavailable' USING ERRCODE='42501'; END IF;
    IF op='memory.unlink' THEN
      DELETE FROM travel_planner.memory_links WHERE trip_id=trip AND source_id=source AND linked_by=actor;
      RETURN trip;
    END IF;
  ELSE RAISE EXCEPTION 'invalid memory' USING ERRCODE='22023'; END IF;
  INSERT INTO travel_planner.memory_links(trip_id,source_id,linked_by)
    VALUES(trip,source,actor) ON CONFLICT DO NOTHING;
  RETURN source;
END $$;

ALTER FUNCTION app_internal.read_travel_planner(text,jsonb) RENAME TO read_travel_planner_0345;
ALTER FUNCTION app_internal.write_travel_planner(text,uuid,jsonb) RENAME TO write_travel_planner_0345;

CREATE FUNCTION app_internal.read_travel_planner(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF q->>'view'='recap' THEN RETURN travel_planner.recap(h,(q->>'id')::uuid); END IF;
  RETURN app_internal.read_travel_planner_0345(h,q);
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
  IF op NOT LIKE 'memory.%' THEN RETURN app_internal.write_travel_planner_0345(h,cmd,q); END IF;
  IF actor IS NULL OR cmd IS NULL OR trip IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('trips:'||actor::text||cmd::text,0));
  PERFORM travel_planner.require_trip_access(h,trip,'edit');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M04' OR prior.request_hash<>fingerprint THEN RAISE EXCEPTION 'different command' USING ERRCODE='40001'; END IF;
    IF prior.result_ref<>trip AND NOT app_internal.can_read_resource(h,prior.result_ref) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    RETURN prior.result_ref;
  END IF;
  result:=travel_planner.change_memory(h,actor,trip,q);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M04',op,fingerprint,result);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,'M04',op,trip);
  RETURN result;
EXCEPTION WHEN data_exception OR check_violation OR not_null_violation THEN
  RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA travel_planner FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_travel_planner_0345(text,jsonb),app_internal.write_travel_planner_0345(text,uuid,jsonb),
  app_internal.read_travel_planner(text,jsonb),app_internal.write_travel_planner(text,uuid,jsonb) FROM PUBLIC,ourspace_runtime;
GRANT EXECUTE ON FUNCTION app_internal.read_travel_planner(text,jsonb),
  app_internal.write_travel_planner(text,uuid,jsonb) TO ourspace_runtime;
