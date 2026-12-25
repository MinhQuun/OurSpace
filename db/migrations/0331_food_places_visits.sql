-- D08, FP-08..10. Each actual visit is an independent M03 resource with its
-- own ACL. Participants confirm only for themselves; Place/Plan never cascade.
CREATE TABLE food_places.visits (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  place_id uuid NOT NULL REFERENCES food_places.places(id),
  plan_id uuid REFERENCES food_places.date_plans(id),
  visited_on date NOT NULL CHECK (visited_on BETWEEN DATE '1900-01-01' AND DATE '2100-12-31'),
  visited_time time without time zone,
  notes text NOT NULL DEFAULT '' CHECK (length(notes)<=4000),
  activity text NOT NULL DEFAULT '' CHECK (length(activity)<=4000),
  created_by uuid NOT NULL REFERENCES account_platform.accounts(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX visits_by_place_date ON food_places.visits(place_id,visited_on DESC,
  visited_time DESC NULLS LAST,created_at DESC,id DESC);
CREATE INDEX visits_by_date ON food_places.visits(visited_on DESC,
  visited_time DESC NULLS LAST,created_at DESC,id DESC);
CREATE INDEX visits_by_plan ON food_places.visits(plan_id) WHERE plan_id IS NOT NULL;
CREATE TABLE food_places.visit_participants (
  visit_id uuid NOT NULL REFERENCES food_places.visits(id) ON DELETE CASCADE,
  account_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  state text NOT NULL CHECK (state IN ('proposed','confirmed','declined')),
  responded_at timestamptz,
  PRIMARY KEY(visit_id,account_id)
);
CREATE INDEX visit_participants_by_account ON food_places.visit_participants(account_id,state,visit_id);
ALTER TABLE food_places.visits ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.visits FORCE ROW LEVEL SECURITY;
ALTER TABLE food_places.visit_participants ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.visit_participants FORCE ROW LEVEL SECURITY;
REVOKE ALL ON food_places.visits,food_places.visit_participants FROM PUBLIC;
INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES ('M03','visit','viewer'),('M03','visit','editor')
ON CONFLICT(module,kind,role) DO NOTHING;

CREATE FUNCTION food_places.visit_card(h text, v food_places.visits)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT food_places.access_info(h,v.id) || jsonb_build_object(
    'date',to_char(v.visited_on,'YYYY-MM-DD'),
    'time',to_char(v.visited_time,'HH24:MI'),
    'notes',v.notes,'activity',v.activity,
    'created',v.created_at,'updated',v.updated_at,
    'place',CASE WHEN app_internal.can_read_resource(h,v.place_id) THEN (
      SELECT jsonb_build_object('id',pl.id,'name',pl.name,'branch',pl.details->>'branch',
        'categories',pl.categories,'area',pl.details->>'area','address',pl.details->>'address')
      FROM food_places.places pl WHERE pl.id=v.place_id)
      ELSE jsonb_build_object('unavailable',true) END,
    'plan',CASE WHEN v.plan_id IS NULL THEN NULL
      WHEN app_internal.can_read_resource(h,v.plan_id) THEN (
        SELECT jsonb_build_object('id',dp.id,'name',dp.name,'status',dp.status)
        FROM food_places.date_plans dp WHERE dp.id=v.plan_id)
      ELSE jsonb_build_object('unavailable',true) END,
    'participants',coalesce((
      SELECT jsonb_agg(jsonb_build_object('account',pa.account_id,
        'name',coalesce(pr.display_name,'Người đồng hành'),
        'role',CASE WHEN pa.account_id=v.created_by THEN 'creator' ELSE 'partner' END,
        'state',pa.state,'me',pa.account_id=app_internal.session_actor(h))
        ORDER BY CASE WHEN pa.account_id=v.created_by THEN 0 ELSE 1 END,pa.account_id)
      FROM food_places.visit_participants pa
      LEFT JOIN account_platform.profiles pr ON pr.user_id=pa.account_id
      WHERE pa.visit_id=v.id),'[]'::jsonb))
$$;

CREATE FUNCTION food_places.read_visits(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h);
  target uuid; place_filter uuid; from_date date; to_date date;
  participant_filter uuid; participant_input text; year_filter int;
  category_filter text:=coalesce(q->>'category','');
  page_size int:=24; result jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  target:=nullif(q->>'visit','')::uuid;
  IF target IS NOT NULL THEN
    SELECT food_places.visit_card(h,v) INTO result FROM food_places.visits v
      WHERE v.id=target AND app_internal.can_read_resource(h,v.id);
    IF result IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    RETURN result;
  END IF;
  place_filter:=nullif(q->>'place','')::uuid;
  from_date:=nullif(q->>'from','')::date;
  to_date:=nullif(q->>'to','')::date;
  year_filter:=nullif(q->>'year','')::int;
  IF from_date IS NOT NULL AND to_date IS NOT NULL AND from_date>to_date THEN
    RAISE EXCEPTION 'invalid filter' USING ERRCODE='22023';
  END IF;
  IF year_filter IS NOT NULL AND (year_filter<1900 OR year_filter>2100) THEN
    RAISE EXCEPTION 'invalid filter' USING ERRCODE='22023';
  END IF;
  IF place_filter IS NOT NULL AND NOT EXISTS(
      SELECT FROM food_places.places p WHERE p.id=place_filter
        AND app_internal.can_read_resource(h,p.id)) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  participant_input:=nullif(q->>'participant','');
  IF participant_input='me' THEN
    participant_filter:=actor;
  ELSE
    participant_filter:=participant_input::uuid;
  END IF;
  IF participant_filter IS NOT NULL AND participant_filter<>actor THEN
    IF NOT EXISTS(
      SELECT FROM account_platform.couple_memberships mine
      JOIN account_platform.couple_spaces s ON s.id=mine.space_id AND s.state='active'
      JOIN account_platform.couple_memberships peer ON peer.space_id=s.id
      WHERE mine.account_id=actor AND peer.account_id=participant_filter) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
  END IF;
  -- Only Visits whose own ACL allows the caller enter matches; private Visit
  -- rows never contribute to another viewer's history or count.
  WITH visible AS MATERIALIZED (
    SELECT v.* FROM food_places.visits v
    WHERE app_internal.can_read_resource(h,v.id)
      AND (place_filter IS NULL OR v.place_id=place_filter)
      AND (from_date IS NULL OR v.visited_on>=from_date)
      AND (to_date IS NULL OR v.visited_on<=to_date)
      AND (year_filter IS NULL OR extract(year FROM v.visited_on)::int=year_filter)
      AND (category_filter='' OR EXISTS(
        SELECT FROM food_places.places p WHERE p.id=v.place_id
          AND app_internal.can_read_resource(h,p.id)
          AND category_filter=ANY(p.categories)))
      AND (participant_filter IS NULL OR EXISTS (
        SELECT FROM food_places.visit_participants vp
        WHERE vp.visit_id=v.id AND vp.account_id=participant_filter
          AND vp.state='confirmed'))
  ), matches AS MATERIALIZED (
    SELECT v.id,row_number() OVER (ORDER BY v.visited_on DESC,
      v.visited_time DESC NULLS LAST,v.created_at DESC,v.id DESC) AS pos
    FROM visible v
  ), page AS (
    SELECT * FROM matches ORDER BY pos
    LIMIT page_size OFFSET greatest(0,coalesce((q->>'offset')::int,0))
  )
  SELECT jsonb_build_object('count',(SELECT count(*) FROM matches),
    'distinctPlaces',(SELECT count(DISTINCT v.place_id) FROM visible v),
    'size',page_size,
    'visits',coalesce(jsonb_agg(food_places.visit_card(h,v) ORDER BY page.pos),'[]'))
    INTO result FROM page JOIN food_places.visits v USING(id);
  RETURN result;
EXCEPTION WHEN data_exception THEN
  RAISE EXCEPTION 'invalid filter' USING ERRCODE='22023';
END $$;

CREATE FUNCTION food_places.save_visit(h text, actor uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
<<visit_values>>
DECLARE target uuid; place_id uuid; date_text text:=q->>'date';
  date_val date; time_val time:=NULL; notes_text text; activity_text text;
  existing food_places.visits%ROWTYPE; plan_id uuid;
  opt record; partner uuid; visibility text:=coalesce(q->>'visibility','private');
  role_input text:=coalesce(nullif(q->>'role',''),'editor');
  owner_actor boolean; new_notes text; new_activity text;
BEGIN
  target:=nullif(q->>'id','')::uuid;
  IF jsonb_typeof(q->'place') IS DISTINCT FROM 'string'
    OR coalesce(q->>'place','')=''
    OR jsonb_typeof(q->'date') IS DISTINCT FROM 'string'
    OR coalesce(date_text,'') !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION 'invalid visit' USING ERRCODE='22023';
  END IF;
  place_id:=q->>'place';
  date_val:=date_text::date;
  IF date_val < DATE '1900-01-01' OR date_val > DATE '2100-12-31' THEN
    RAISE EXCEPTION 'invalid visit' USING ERRCODE='22023';
  END IF;
  IF (q ? 'time') AND q->'time' IS NOT NULL AND q->'time'<>'null'::jsonb THEN
    IF jsonb_typeof(q->'time')<>'string' THEN
      RAISE EXCEPTION 'invalid visit' USING ERRCODE='22023';
    END IF;
    IF btrim(q->>'time')<>'' THEN
      IF btrim(q->>'time') !~ '^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$' THEN
        RAISE EXCEPTION 'invalid visit' USING ERRCODE='22023';
      END IF;
      time_val:=btrim(q->>'time')::time;
    END IF;
  END IF;
  IF (q ? 'notes') AND jsonb_typeof(q->'notes') NOT IN ('string','null') THEN
    RAISE EXCEPTION 'invalid visit' USING ERRCODE='22023';
  END IF;
  IF (q ? 'activity') AND jsonb_typeof(q->'activity') NOT IN ('string','null') THEN
    RAISE EXCEPTION 'invalid visit' USING ERRCODE='22023';
  END IF;
  IF coalesce(length(q->>'notes'),0)>4000 OR coalesce(length(q->>'activity'),0)>4000 THEN
    RAISE EXCEPTION 'invalid visit' USING ERRCODE='22023';
  END IF;
  IF (q ? 'proposePartner') AND q->'proposePartner' IS NOT NULL
    AND jsonb_typeof(q->'proposePartner')<>'boolean' THEN
    RAISE EXCEPTION 'invalid visit' USING ERRCODE='22023';
  END IF;
  IF (q ? 'plan') AND q->'plan' IS NOT NULL AND q->'plan'<>'null'::jsonb
    AND jsonb_typeof(q->'plan')<>'string' THEN
    RAISE EXCEPTION 'invalid visit' USING ERRCODE='22023';
  END IF;
  plan_id:=CASE WHEN q ? 'plan' THEN nullif(q->>'plan','')::uuid ELSE NULL END;
  IF plan_id IS NOT NULL AND NOT EXISTS(
      SELECT FROM food_places.date_plans dp WHERE dp.id=plan_id
        AND app_internal.can_read_resource(h,dp.id)) THEN
    RAISE EXCEPTION 'plan unavailable' USING ERRCODE='42501';
  END IF;

  IF target IS NULL THEN
    IF visibility NOT IN ('private','shared') OR role_input NOT IN ('editor','viewer') THEN
      RAISE EXCEPTION 'invalid visit' USING ERRCODE='22023';
    END IF;
    IF NOT EXISTS(SELECT FROM food_places.places p WHERE p.id=place_id AND NOT p.is_archived)
      OR NOT app_internal.can_read_resource(h,place_id) THEN
      RAISE EXCEPTION 'place unavailable' USING ERRCODE='42501';
    END IF;
    IF visibility='shared' AND q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023';
    END IF;
    target:=gen_random_uuid();
    INSERT INTO account_platform.resources(id,module,kind,owner_id)
      VALUES(target,'M03','visit',actor);
    INSERT INTO food_places.visits(id,place_id,plan_id,visited_on,visited_time,
      notes,activity,created_by)
      VALUES(target,place_id,plan_id,date_val,time_val,coalesce(q->>'notes',''),
        coalesce(q->>'activity',''),actor);
    INSERT INTO food_places.visit_participants(visit_id,account_id,state,responded_at)
      VALUES(target,actor,'confirmed',clock_timestamp());
    IF coalesce((q->>'proposePartner')::boolean,false) THEN
      SELECT * INTO opt FROM app_internal.resource_sharing_options(h,target) LIMIT 1;
      IF FOUND THEN
        INSERT INTO food_places.visit_participants(visit_id,account_id,state)
          VALUES(target,opt.recipient_id,'proposed')
          ON CONFLICT(visit_id,account_id) DO NOTHING;
      END IF;
    END IF;
    IF visibility='shared' THEN
      SELECT * INTO opt FROM app_internal.resource_sharing_options(h,target)
        WHERE role=role_input LIMIT 1;
      IF NOT FOUND THEN RAISE EXCEPTION 'sharing denied' USING ERRCODE='42501'; END IF;
      PERFORM app_internal.issue_resource_grant(h,gen_random_uuid(),target,
        opt.space_id,opt.recipient_id,opt.role,1,true);
    END IF;
    RETURN target;
  END IF;

  PERFORM food_places.require_access(h,target,'visit','edit',coalesce((q->>'version')::bigint,0));
  SELECT * INTO existing FROM food_places.visits WHERE id=target FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF existing.place_id IS DISTINCT FROM place_id THEN
    IF NOT EXISTS(SELECT FROM food_places.places p WHERE p.id=place_id AND NOT p.is_archived)
      OR NOT app_internal.can_read_resource(h,place_id) THEN
      RAISE EXCEPTION 'place unavailable' USING ERRCODE='42501';
    END IF;
  ELSIF NOT app_internal.can_read_resource(h,existing.place_id) THEN
    RAISE EXCEPTION 'place unavailable' USING ERRCODE='42501';
  END IF;
  new_notes:=CASE WHEN q ? 'notes' THEN coalesce(q->>'notes','') ELSE existing.notes END;
  new_activity:=CASE WHEN q ? 'activity' THEN coalesce(q->>'activity','') ELSE existing.activity END;
  notes_text:=new_notes;
  activity_text:=new_activity;
  plan_id:=CASE WHEN q ? 'plan' THEN plan_id ELSE existing.plan_id END;
  UPDATE food_places.visits SET place_id=visit_values.place_id,plan_id=visit_values.plan_id,visited_on=date_val,
    visited_time=CASE WHEN q ? 'time' THEN time_val ELSE existing.visited_time END,
    notes=notes_text,activity=activity_text,updated_at=clock_timestamp() WHERE id=target;
  IF coalesce((q->>'proposePartner')::boolean,false) THEN
    SELECT EXISTS(SELECT FROM account_platform.resources
      WHERE id=target AND owner_id=actor) INTO owner_actor;
    IF owner_actor THEN
      SELECT recipient_id INTO partner FROM app_internal.resource_sharing_options(h,target) LIMIT 1;
      IF partner IS NULL THEN
        SELECT g.grantee_id INTO partner FROM account_platform.resource_grants g
          JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
          WHERE g.resource_id=target AND g.revoked_at IS NULL AND g.grantee_id<>actor
          ORDER BY g.granted_at DESC LIMIT 1;
      END IF;
      IF partner IS NOT NULL THEN
        INSERT INTO food_places.visit_participants(visit_id,account_id,state)
          VALUES(target,partner,'proposed')
          ON CONFLICT(visit_id,account_id) DO NOTHING;
      END IF;
    END IF;
  END IF;
  UPDATE account_platform.resources SET version=version+1 WHERE id=target;
  RETURN target;
END $$;

CREATE FUNCTION food_places.change_visit(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE op text:=q->>'op'; target uuid:=nullif(q->>'id','')::uuid;
  rev bigint:=coalesce((q->>'version')::bigint,0); opt record;
  new_state text:=q->>'state'; r account_platform.resources%ROWTYPE;
  v food_places.visits%ROWTYPE; updated int;
BEGIN
  IF op='visit' THEN RETURN food_places.save_visit(h,actor,q); END IF;
  IF op IN ('visit.grant','visit.revoke') THEN
    IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023';
    END IF;
    PERFORM food_places.require_access(h,target,'visit',
      CASE WHEN op='visit.grant' THEN 'owner' ELSE 'revoke' END,rev);
    IF op='visit.grant' THEN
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
  IF op='visit.delete' THEN
    IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023';
    END IF;
    PERFORM food_places.require_access(h,target,'visit','owner',rev);
    -- Soft-delete only the Visit resource. Revoking grants removes access;
    -- Place, media, diary and expense sources are never touched here.
    UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp()
      WHERE resource_id=target AND revoked_at IS NULL;
    UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=target;
    UPDATE food_places.visits SET updated_at=clock_timestamp() WHERE id=target;
    RETURN target;
  END IF;
  IF op='visit.respond' THEN
    IF new_state NOT IN ('confirmed','declined') OR rev<1 THEN
      RAISE EXCEPTION 'invalid response' USING ERRCODE='22023';
    END IF;
    SELECT * INTO r FROM account_platform.resources
      WHERE id=target AND module='M03' AND kind='visit' AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(h,target) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    IF rev<>r.version THEN
      RAISE EXCEPTION 'stale version' USING ERRCODE='40001';
    END IF;
    IF actor<>r.owner_id THEN
      PERFORM 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
        WHERE g.resource_id=target AND g.grantee_id=actor AND g.revoked_at IS NULL
        FOR SHARE OF s,g;
      IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    END IF;
    SELECT * INTO v FROM food_places.visits WHERE id=target;
    IF NOT FOUND OR v.created_by=actor THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    UPDATE food_places.visit_participants SET state=new_state,responded_at=clock_timestamp()
      WHERE visit_id=target AND account_id=actor AND state<>new_state;
    GET DIAGNOSTICS updated = ROW_COUNT;
    IF updated=0 THEN
      IF NOT EXISTS(SELECT FROM food_places.visit_participants
          WHERE visit_id=target AND account_id=actor) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
      END IF;
      RETURN target;
    END IF;
    UPDATE food_places.visits SET updated_at=clock_timestamp() WHERE id=target;
    UPDATE account_platform.resources SET version=version+1 WHERE id=target;
    RETURN target;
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
  IF q->>'view'='visits' THEN RETURN food_places.read_visits(h,q); END IF;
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
  is_visit boolean:=q->>'op'='visit' OR q->>'op' LIKE 'visit.%';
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
    IF q->>'op'='list.trash' OR q->>'op'='visit.delete' THEN
      PERFORM 1 FROM account_platform.resources WHERE id=prior.result_ref AND owner_id=actor
        AND module='M03'
        AND kind=CASE WHEN q->>'op'='visit.delete' THEN 'visit' ELSE 'collection' END
        AND deleted_at IS NOT NULL FOR UPDATE;
      IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    ELSIF q->>'op'='visit.respond' THEN
      PERFORM 1 FROM food_places.visit_participants vp
        JOIN account_platform.resources r ON r.id=vp.visit_id
        WHERE vp.visit_id=prior.result_ref AND vp.account_id=actor
          AND r.module='M03' AND r.kind='visit' AND r.deleted_at IS NULL
          AND app_internal.can_read_resource(h,prior.result_ref);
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
    ELSIF is_visit THEN
      PERFORM food_places.require_access(h,prior.result_ref,'visit',
        CASE WHEN q->>'op'='visit.grant' THEN 'owner'
          WHEN q->>'op'='visit.revoke' THEN 'revoke' ELSE 'edit' END);
      IF q->>'op'='visit' AND nullif(q->>'place','') IS NOT NULL
        AND NOT app_internal.can_read_resource(h,(q->>'place')::uuid) THEN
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
  ELSIF is_visit THEN
    target:=food_places.change_visit(h,actor,cmd,q);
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
