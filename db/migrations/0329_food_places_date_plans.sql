-- D07 / FP-07. M03 owns plan intent and status. M05 owns calendar time:
-- a scheduled plan has one active source link to one canonical Event.
CREATE TABLE food_places.date_plans (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  primary_place_id uuid NOT NULL REFERENCES food_places.places(id),
  name text NOT NULL CHECK (length(name) BETWEEN 1 AND 160 AND name ~ '[^[:space:]]'),
  status text NOT NULL DEFAULT 'idea' CHECK (status IN ('idea','scheduled','postponed','completed','cancelled')),
  notes text NOT NULL DEFAULT '',
  estimated_budget numeric(14,2) CHECK (estimated_budget IS NULL OR estimated_budget >= 0),
  collection_id uuid REFERENCES food_places.collections(id),
  created_by uuid NOT NULL REFERENCES account_platform.accounts(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  status_changed_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX date_plans_by_place ON food_places.date_plans(primary_place_id);
CREATE INDEX date_plans_by_update ON food_places.date_plans(updated_at DESC,id);
CREATE TABLE food_places.date_plan_participants (
  plan_id uuid NOT NULL REFERENCES food_places.date_plans(id) ON DELETE CASCADE,
  account_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  role text NOT NULL CHECK (role IN ('creator','partner')),
  state text NOT NULL CHECK (state IN ('confirmed','proposed')),
  PRIMARY KEY (plan_id,account_id)
);
ALTER TABLE food_places.date_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.date_plans FORCE ROW LEVEL SECURITY;
ALTER TABLE food_places.date_plan_participants ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.date_plan_participants FORCE ROW LEVEL SECURITY;
REVOKE ALL ON food_places.date_plans,food_places.date_plan_participants FROM PUBLIC;
INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES ('M03','date_plan','viewer'),('M03','date_plan','editor')
ON CONFLICT(module,kind,role) DO NOTHING;

CREATE FUNCTION food_places.plan_card(h text, p food_places.date_plans)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT food_places.access_info(h,p.id) || jsonb_build_object(
    'name',p.name,'status',p.status,'notes',p.notes,
    'budget',p.estimated_budget,'created',p.created_at,'updated',p.updated_at,
    'statusChangedAt',p.status_changed_at,
    'place',CASE WHEN app_internal.can_read_resource(h,p.primary_place_id) THEN (
      SELECT jsonb_build_object('id',pl.id,'name',pl.name,'branch',pl.details->>'branch',
        'categories',pl.categories,'area',pl.details->>'area','address',pl.details->>'address')
      FROM food_places.places pl WHERE pl.id=p.primary_place_id)
      ELSE jsonb_build_object('unavailable',true) END,
    'collection',CASE WHEN p.collection_id IS NOT NULL
        AND app_internal.can_read_resource(h,p.collection_id) THEN (
      SELECT jsonb_build_object('id',c.id,'name',c.name,'wishlist',c.is_wishlist)
      FROM food_places.collections c WHERE c.id=p.collection_id) END,
    'participants',coalesce((
      SELECT jsonb_agg(jsonb_build_object('account',pa.account_id,
        'name',coalesce(pr.display_name,'Người đồng hành'),'role',pa.role,'state',pa.state)
        ORDER BY CASE pa.role WHEN 'creator' THEN 0 ELSE 1 END,pa.account_id)
      FROM food_places.date_plan_participants pa
      LEFT JOIN account_platform.profiles pr ON pr.user_id=pa.account_id
      WHERE pa.plan_id=p.id),'[]'::jsonb),
    'calendar',(
      SELECT CASE WHEN app_internal.can_read_resource(h,e.id) THEN jsonb_build_object(
          'id',e.id,'version',e.version,'title',e.title,'category',e.category,'status',e.status,
          'isAllDay',e.is_all_day,'startDate',e.start_date,'endDate',e.end_date,
          'timeZone',e.time_zone,'startLocal',e.start_local,'endLocal',e.end_local,
          'startAt',e.start_at,'endAt',e.end_at,
          'link',l.id,'linkVersion',l.version,'linkState',l.state,
          'review',app_internal.calendar_source_review(h,e.id,l.id))
        ELSE jsonb_build_object('unavailable',true) END
      FROM couple_calendar.event_source_links l
      JOIN couple_calendar.events e ON e.id=l.event_id
      WHERE l.source_resource_id=p.id AND l.purpose='calendar' AND l.scope='event'
        AND l.state IN ('linked','pending_sync','conflict')
      ORDER BY l.created_at DESC LIMIT 1))
$$;

CREATE FUNCTION food_places.read_plans(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE target uuid:=(q->>'plan')::uuid; result jsonb;
BEGIN
  IF target IS NOT NULL THEN
    SELECT food_places.plan_card(h,p) INTO result FROM food_places.date_plans p
      WHERE p.id=target AND app_internal.can_read_resource(h,p.id);
    IF result IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    RETURN result;
  END IF;
  SELECT jsonb_build_object('plans',coalesce(jsonb_agg(food_places.plan_card(h,p)
      ORDER BY p.updated_at DESC,p.id),'[]'::jsonb)) INTO result
    FROM food_places.date_plans p
    WHERE app_internal.can_read_resource(h,p.id)
      AND (nullif(q->>'place','') IS NULL OR p.primary_place_id=(q->>'place')::uuid)
      AND (nullif(q->>'status','') IS NULL OR p.status=q->>'status');
  RETURN result;
EXCEPTION WHEN data_exception THEN RAISE EXCEPTION 'invalid filter' USING ERRCODE='22023';
END $$;

CREATE FUNCTION food_places.save_plan(h text, actor uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE target uuid:=(q->>'id')::uuid; title text:=btrim(q->>'name');
  place_id uuid:=(q->>'place')::uuid; selected_collection uuid:=(q->>'collection')::uuid;
  existing food_places.date_plans%ROWTYPE;
  notes_text text; budget_val numeric; opt record; visibility text:=coalesce(q->>'visibility','private');
BEGIN
  IF jsonb_typeof(q->'name') IS DISTINCT FROM 'string' OR coalesce(title,'')=''
    OR length(title)>160 OR title !~ '[^[:space:]]'
    OR jsonb_typeof(q->'place') IS DISTINCT FROM 'string' OR place_id IS NULL THEN
    RAISE EXCEPTION 'invalid plan' USING ERRCODE='22023';
  END IF;
  IF (q ? 'notes') AND jsonb_typeof(q->'notes') NOT IN ('string','null') THEN
    RAISE EXCEPTION 'invalid notes' USING ERRCODE='22023';
  END IF;
  IF coalesce(length(q->>'notes'),0)>4000 THEN
    RAISE EXCEPTION 'invalid notes' USING ERRCODE='22023';
  END IF;
  IF (q ? 'budget') AND q->'budget' IS NOT NULL AND q->'budget'<>'null'::jsonb THEN
    IF jsonb_typeof(q->'budget')<>'number' THEN
      RAISE EXCEPTION 'invalid budget' USING ERRCODE='22023';
    END IF;
    budget_val:=(q->>'budget')::numeric;
    IF budget_val<0 OR budget_val>999999999999.99 THEN
      RAISE EXCEPTION 'invalid budget' USING ERRCODE='22023';
    END IF;
  END IF;
  IF selected_collection IS NOT NULL AND NOT EXISTS(
      SELECT FROM food_places.collections c WHERE c.id=selected_collection AND NOT c.is_archived
        AND app_internal.can_read_resource(h,c.id)) THEN
    RAISE EXCEPTION 'collection unavailable' USING ERRCODE='42501';
  END IF;
  IF target IS NULL THEN
    IF NOT EXISTS(SELECT FROM food_places.places p WHERE p.id=place_id AND NOT p.is_archived)
      OR NOT app_internal.can_read_resource(h,place_id) THEN
      RAISE EXCEPTION 'place unavailable' USING ERRCODE='42501';
    END IF;
    IF visibility NOT IN ('private','shared') THEN
      RAISE EXCEPTION 'invalid visibility' USING ERRCODE='22023';
    END IF;
    IF visibility='shared' AND q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023';
    END IF;
    target:=gen_random_uuid();
    INSERT INTO account_platform.resources(id,module,kind,owner_id)
      VALUES(target,'M03','date_plan',actor);
    INSERT INTO food_places.date_plans(id,primary_place_id,name,notes,estimated_budget,collection_id,created_by)
      VALUES(target,place_id,title,coalesce(q->>'notes',''),budget_val,selected_collection,actor);
    INSERT INTO food_places.date_plan_participants(plan_id,account_id,role,state)
      VALUES(target,actor,'creator','confirmed');
    IF coalesce((q->>'proposePartner')::boolean,false) THEN
      SELECT * INTO opt FROM app_internal.resource_sharing_options(h,target) LIMIT 1;
      IF FOUND THEN
        INSERT INTO food_places.date_plan_participants(plan_id,account_id,role,state)
          VALUES(target,opt.recipient_id,'partner','proposed')
          ON CONFLICT(plan_id,account_id) DO NOTHING;
      END IF;
    END IF;
    IF visibility='shared' THEN
      SELECT * INTO opt FROM app_internal.resource_sharing_options(h,target)
        WHERE role=coalesce(nullif(q->>'role',''),'editor') LIMIT 1;
      IF NOT FOUND THEN RAISE EXCEPTION 'sharing denied' USING ERRCODE='42501'; END IF;
      PERFORM app_internal.issue_resource_grant(h,gen_random_uuid(),target,
        opt.space_id,opt.recipient_id,opt.role,1,true);
    END IF;
    RETURN target;
  END IF;
  PERFORM food_places.require_access(h,target,'date_plan','edit',coalesce((q->>'version')::bigint,0));
  SELECT * INTO existing FROM food_places.date_plans WHERE id=target;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF NOT EXISTS(SELECT FROM food_places.places p WHERE p.id=place_id AND NOT p.is_archived)
    OR NOT app_internal.can_read_resource(h,place_id) THEN
    RAISE EXCEPTION 'place unavailable' USING ERRCODE='42501';
  END IF;
  notes_text:=CASE WHEN q ? 'notes' THEN coalesce(q->>'notes','') ELSE existing.notes END;
  budget_val:=CASE WHEN q ? 'budget' THEN budget_val ELSE existing.estimated_budget END;
  selected_collection:=CASE WHEN q ? 'collection' THEN selected_collection ELSE existing.collection_id END;
  UPDATE food_places.date_plans SET primary_place_id=place_id,name=title,notes=notes_text,
    estimated_budget=budget_val,collection_id=selected_collection,updated_at=clock_timestamp()
    WHERE id=target;
  IF coalesce((q->>'proposePartner')::boolean,false) THEN
    SELECT * INTO opt FROM app_internal.resource_sharing_options(h,target) LIMIT 1;
    IF FOUND THEN
      INSERT INTO food_places.date_plan_participants(plan_id,account_id,role,state)
        VALUES(target,opt.recipient_id,'partner','proposed')
        ON CONFLICT(plan_id,account_id) DO NOTHING;
    END IF;
  END IF;
  UPDATE account_platform.resources SET version=version+1 WHERE id=target;
  RETURN target;
END $$;

CREATE FUNCTION food_places.schedule_plan(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE target uuid:=(q->>'id')::uuid;
  rev bigint:=coalesce((q->>'version')::bigint,0);
  schedule jsonb:=q->'schedule';
  plan_row food_places.date_plans%ROWTYPE;
  res account_platform.resources%ROWTYPE;
  next_version bigint; link_id uuid; event_id uuid;
  l_version bigint; e_version bigint; outcome jsonb; inner_cmd uuid;
BEGIN
  IF app_internal.valid_calendar_schedule(schedule) IS NOT TRUE THEN
    RAISE EXCEPTION 'invalid schedule' USING ERRCODE='22023';
  END IF;
  PERFORM food_places.require_access(h,target,'date_plan','edit',rev);
  SELECT * INTO plan_row FROM food_places.date_plans WHERE id=target FOR UPDATE;
  IF NOT FOUND OR plan_row.status IN ('completed','cancelled') THEN
    RAISE EXCEPTION 'plan unavailable' USING ERRCODE='42501';
  END IF;
  SELECT * INTO res FROM account_platform.resources WHERE id=target;
  SELECT l.id,l.event_id,l.version,e.version INTO link_id,event_id,l_version,e_version
    FROM couple_calendar.event_source_links l
    JOIN couple_calendar.events e ON e.id=l.event_id
    WHERE l.source_resource_id=target AND l.purpose='calendar' AND l.scope='event'
      AND l.state IN ('linked','pending_sync','conflict')
    ORDER BY l.created_at DESC LIMIT 1;
  IF link_id IS NULL THEN
    UPDATE food_places.date_plans SET status='scheduled',
      status_changed_at=CASE WHEN status<>'scheduled' THEN clock_timestamp() ELSE status_changed_at END,
      updated_at=clock_timestamp() WHERE id=target;
    IF plan_row.status<>'scheduled' THEN
      UPDATE account_platform.resources SET version=version+1 WHERE id=target
        RETURNING version INTO next_version;
    ELSE
      next_version:=res.version;
    END IF;
    inner_cmd:=md5(cmd::text||':plan-event')::uuid;
    event_id:=app_internal.add_calendar_source_event(h,inner_cmd,target,next_version,
      left(plan_row.name,160),'couple_date'::text,nullif(plan_row.notes,''),
      'confirmed'::text,schedule,NULL::text);
    RETURN target;
  END IF;
  IF plan_row.status<>'scheduled' THEN
    UPDATE food_places.date_plans SET status='scheduled',
      status_changed_at=clock_timestamp(),updated_at=clock_timestamp() WHERE id=target;
    UPDATE account_platform.resources SET version=version+1 WHERE id=target
      RETURNING version INTO next_version;
  ELSE
    next_version:=res.version;
    UPDATE food_places.date_plans SET updated_at=clock_timestamp() WHERE id=target;
  END IF;
  inner_cmd:=md5(cmd::text||':plan-sync')::uuid;
  outcome:=app_internal.sync_calendar_source_time(h,inner_cmd,event_id,link_id,
    e_version,l_version,next_version,'propose'::text,schedule);
  UPDATE food_places.date_plans SET updated_at=clock_timestamp() WHERE id=target;
  RETURN target;
END $$;

CREATE FUNCTION food_places.sync_plan_event(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE target uuid:=(q->>'id')::uuid;
  rev bigint:=coalesce((q->>'version')::bigint,0);
  link_id uuid:=(q->>'link')::uuid; linked_event uuid:=(q->>'event')::uuid;
  action text:=q->>'action'; inner_cmd uuid; outcome jsonb;
BEGIN
  IF action NOT IN ('apply','keep','confirm') OR link_id IS NULL OR linked_event IS NULL
    OR coalesce((q->>'eventVersion')::bigint,0)<1
    OR coalesce((q->>'linkVersion')::bigint,0)<1
    OR coalesce((q->>'sourceVersion')::bigint,0)<1 THEN
    RAISE EXCEPTION 'invalid event sync' USING ERRCODE='22023';
  END IF;
  PERFORM food_places.require_access(h,target,'date_plan','edit',rev);
  IF NOT EXISTS(SELECT FROM couple_calendar.event_source_links l
      WHERE l.id=link_id AND l.event_id=linked_event AND l.source_resource_id=target
        AND l.purpose='calendar' AND l.scope='event'
        AND l.state IN ('linked','pending_sync','conflict')) THEN
    RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501';
  END IF;
  inner_cmd:=md5(cmd::text||':plan-event')::uuid;
  outcome:=app_internal.sync_calendar_source_time(h,inner_cmd,linked_event,link_id,
    (q->>'eventVersion')::bigint,(q->>'linkVersion')::bigint,(q->>'sourceVersion')::bigint,
    action,NULL::jsonb);
  UPDATE food_places.date_plans SET updated_at=clock_timestamp() WHERE id=target;
  RETURN target;
END $$;

CREATE FUNCTION food_places.change_plan(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE op text:=q->>'op'; target uuid:=(q->>'id')::uuid;
  rev bigint:=coalesce((q->>'version')::bigint,0); opt record;
BEGIN
  IF op='plan' THEN RETURN food_places.save_plan(h,actor,q); END IF;
  IF op IN ('plan.grant','plan.revoke') THEN
    IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023';
    END IF;
    PERFORM food_places.require_access(h,target,'date_plan',
      CASE WHEN op='plan.grant' THEN 'owner' ELSE 'revoke' END,rev);
    IF op='plan.grant' THEN
      SELECT * INTO opt FROM app_internal.resource_sharing_options(h,target)
        WHERE role=q->>'role' AND space_id=(q->>'space')::uuid
          AND recipient_id=(q->>'recipient')::uuid;
      IF NOT FOUND THEN RAISE EXCEPTION 'sharing denied' USING ERRCODE='42501'; END IF;
      PERFORM app_internal.issue_resource_grant(h,gen_random_uuid(),target,
        opt.space_id,opt.recipient_id,opt.role,rev,true);
    ELSE
      PERFORM app_internal.revoke_resource_grant(h,gen_random_uuid(),target,
        (q->>'grant')::uuid,rev,true);
    END IF;
    RETURN target;
  END IF;
  IF op='plan.schedule' THEN
    RETURN food_places.schedule_plan(h,actor,cmd,q);
  END IF;
  IF op='plan.event' THEN
    RETURN food_places.sync_plan_event(h,actor,cmd,q);
  END IF;
  RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
END $$;

CREATE OR REPLACE FUNCTION app_internal.read_food_places(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); page_size int:=24;
  wanted uuid:=(q->>'id')::uuid; result jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF q->>'view'='collections' THEN RETURN food_places.read_collections(h,q); END IF;
  IF q->>'view'='plans' THEN RETURN food_places.read_plans(h,q); END IF;
  IF wanted IS NOT NULL THEN
    SELECT food_places.place_card(h,p) INTO result FROM food_places.places p
      WHERE p.id=wanted AND app_internal.can_read_resource(h,p.id);
    IF result IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    RETURN result;
  END IF;
  WITH visible AS MATERIALIZED (
    SELECT p.*,r.owner_id,r.created_at FROM food_places.places p
      JOIN account_platform.resources r ON r.id=p.id
      WHERE app_internal.can_read_resource(h,p.id)
  ), matches AS MATERIALIZED (
    SELECT v.id,row_number() OVER (ORDER BY
      CASE WHEN q->>'sort'='name' THEN lower(v.name) END,
      CASE WHEN q->>'sort'='created' THEN v.created_at END DESC,
      v.updated_at DESC,v.id) AS pos
    FROM visible v WHERE
      (nullif(q->>'list','') IS NULL OR EXISTS (
        SELECT FROM food_places.collection_entries e
        WHERE e.place_id=v.id AND e.collection_id=(q->>'list')::uuid
          AND app_internal.can_read_resource(h,e.collection_id)))
      AND v.is_archived=coalesce((q->>'archived')::boolean,false)
      AND strpos(lower(concat_ws(' ',v.name,v.details->>'branch',v.details->>'brand',
        v.details->>'note',array_to_string(v.tags,' '))),lower(coalesce(q->>'text','')))>0
      AND strpos(lower(concat_ws(' ',v.details->>'area',v.details->>'address')),lower(coalesce(q->>'area','')))>0
      AND (coalesce(q->>'category','')='' OR q->>'category'=ANY(v.categories))
      AND (coalesce(q->>'by','')='' OR (q->>'by'='me')=(actor=v.owner_id))
      AND (coalesce(q->>'tag','')='' OR lower(q->>'tag') IN (SELECT lower(t) FROM unnest(v.tags) t))
      AND (coalesce(q->>'price','')='' OR q->>'price'=v.details->>'price')
  ), page AS (SELECT * FROM matches ORDER BY pos LIMIT page_size OFFSET greatest(0,(q->>'offset')::int))
  SELECT jsonb_build_object('count',(SELECT count(*) FROM matches),'size',page_size,
    'places',coalesce(jsonb_agg(food_places.place_card(h,p) ORDER BY page.pos),'[]'))
    INTO result FROM page JOIN food_places.places p USING(id);
  RETURN result;
EXCEPTION WHEN data_exception THEN RAISE EXCEPTION 'invalid filter' USING ERRCODE='22023';
END $$;

CREATE OR REPLACE FUNCTION app_internal.write_food_places(h text, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); target uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text:=encode(sha256(convert_to(q::text,'UTF8')),'hex');
  is_plan boolean:=q->>'op'='plan' OR q->>'op' LIKE 'plan.%';
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF cmd IS NULL OR q IS NULL OR octet_length(q::text)>32768 THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('places:'||actor::text||cmd::text,0));
  PERFORM 1 FROM account_platform.accounts WHERE id=actor AND state='active' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM account_platform.sessions WHERE token_hash=h AND account_id=actor
    AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M03' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'different command' USING ERRCODE='40001';
    END IF;
    IF q->>'op'='list.trash' THEN
      PERFORM 1 FROM account_platform.resources WHERE id=prior.result_ref AND owner_id=actor
        AND deleted_at IS NOT NULL FOR UPDATE;
      IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    ELSIF q->>'op' LIKE 'list.%' THEN
      PERFORM food_places.require_access(h,prior.result_ref,'collection',
        CASE WHEN q->>'op' IN ('list.add','list.remove','list.note','list.move','list.edit')
          THEN 'edit' ELSE 'owner' END);
      IF EXISTS(SELECT FROM jsonb_array_elements_text(coalesce(q->'places','[]') ||
          jsonb_build_array(q->>'place',q->>'peer')) x
          WHERE x.value IS NOT NULL AND NOT app_internal.can_read_resource(h,x.value::uuid)) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
      END IF;
    ELSIF is_plan THEN
      PERFORM food_places.require_access(h,prior.result_ref,'date_plan',
        CASE WHEN q->>'op'='plan.grant' THEN 'owner'
          WHEN q->>'op'='plan.revoke' THEN 'revoke'
          WHEN q->>'op' IN ('plan.cancel','plan.complete','plan.postpone') THEN 'edit'
          ELSE 'edit' END);
      IF nullif(q->>'place','') IS NOT NULL
        AND NOT app_internal.can_read_resource(h,(q->>'place')::uuid) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
      END IF;
    ELSE
      PERFORM food_places.require_access(h,prior.result_ref,'place',
        CASE WHEN q->>'op'='place' THEN 'edit' ELSE 'owner' END);
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF q->>'op' LIKE 'list.%' THEN
    target:=food_places.change_collection(h,actor,q);
  ELSIF is_plan THEN
    target:=food_places.change_plan(h,actor,cmd,q);
  ELSE
    target:=food_places.change_place(h,actor,q);
  END IF;
  IF NOT EXISTS(SELECT FROM account_platform.sessions WHERE account_id=actor AND token_hash=h
      AND expires_at>clock_timestamp() AND revoked_at IS NULL) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M03',q->>'op',fingerprint,target);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,'M03',q->>'op',target);
  RETURN target;
EXCEPTION WHEN data_exception OR check_violation OR not_null_violation THEN
  RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA food_places FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_food_places(text,jsonb),
  app_internal.write_food_places(text,uuid,jsonb) FROM PUBLIC;
DO $runtime$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.read_food_places(text,jsonb),
      app_internal.write_food_places(text,uuid,jsonb) TO ourspace_runtime;
  END IF;
END $runtime$;
