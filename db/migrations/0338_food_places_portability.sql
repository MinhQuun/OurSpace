-- M10 portability sections for M03. Stored backup sections never leave the database.
CREATE TABLE food_places.portability_sections (
  job_id uuid PRIMARY KEY,
  account_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  purpose text NOT NULL CHECK(purpose IN ('backup','export','restore')),
  scope text NOT NULL CHECK(scope IN ('personal','shared','full_system')),
  payload jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE food_places.portability_sections ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.portability_sections FORCE ROW LEVEL SECURITY;
REVOKE ALL ON food_places.portability_sections FROM PUBLIC;
CREATE TABLE food_places.missing_media_references (
  target_id uuid NOT NULL REFERENCES account_platform.resources(id),
  usage_id uuid NOT NULL,
  PRIMARY KEY(target_id,usage_id)
);
ALTER TABLE food_places.missing_media_references ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.missing_media_references FORCE ROW LEVEL SECURITY;
REVOKE ALL ON food_places.missing_media_references FROM PUBLIC;

CREATE FUNCTION food_places.export_row(h text,t text,row_data jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE field text; result jsonb:=row_data; ref uuid;
BEGIN
  FOREACH field IN ARRAY CASE t
    WHEN 'date_plans' THEN ARRAY['primary_place_id','collection_id']
    WHEN 'visits' THEN ARRAY['place_id','plan_id']
    WHEN 'place_preferences' THEN ARRAY['place_id']
    ELSE ARRAY[]::text[] END LOOP
    ref:=nullif(row_data->>field,'')::uuid;
    IF ref IS NOT NULL AND NOT app_internal.can_read_resource(h,ref) THEN
      result:=jsonb_set(result,ARRAY[field],'null'::jsonb);
    END IF;
  END LOOP;
  IF t='visit_items' AND row_data->>'dish_id' IS NOT NULL AND NOT EXISTS(
    SELECT FROM food_places.dishes d WHERE d.id=(row_data->>'dish_id')::uuid
      AND app_internal.can_read_resource(h,d.place_id)) THEN
    result:=jsonb_set(result,'{dish_id}','null'::jsonb);
  END IF;
  RETURN result;
END $$;

CREATE FUNCTION food_places.portable_section(h text,scope text,for_export boolean)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); ids uuid[]; t text; predicate text;
  rows jsonb; result jsonb:='{}'; refs jsonb;
BEGIN
  IF actor IS NULL OR scope NOT IN ('personal','shared','full_system') THEN
    RAISE EXCEPTION 'invalid section' USING ERRCODE='22023'; END IF;
  SELECT coalesce(array_agg(r.id),'{}'::uuid[]) INTO ids FROM account_platform.resources r
  WHERE r.module='M03' AND (
    (scope IN ('personal','full_system') AND r.owner_id=actor AND
      (r.deleted_at IS NULL OR EXISTS(SELECT FROM account_platform.trashed_items i
        WHERE i.source_id=r.id AND i.source_module='M03' AND i.state='trashed' AND i.expires_at>now())))
    OR (scope IN ('shared','full_system') AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,r.id)
      AND EXISTS(SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
        WHERE g.resource_id=r.id AND g.revoked_at IS NULL AND (r.owner_id=actor OR g.grantee_id=actor)))
  );
  -- Child resources must also be visible through their parent.
  SELECT coalesce(array_agg(x),'{}'::uuid[]) INTO ids FROM unnest(ids) x WHERE
    NOT EXISTS(SELECT FROM food_places.visit_reviews v WHERE v.id=x AND NOT(v.visit_id=ANY(ids))
      AND NOT app_internal.can_read_resource(h,v.visit_id))
    AND NOT EXISTS(SELECT FROM food_places.place_preferences p WHERE p.id=x AND NOT(p.place_id=ANY(ids))
      AND NOT app_internal.can_read_resource(h,p.place_id));
  SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.id),'[]') INTO rows
    FROM account_platform.resources r WHERE r.id=ANY(ids);
  result:=jsonb_build_object('schema_version',1,'section','m03.food_places','scope',scope,'resources',rows);
  SELECT coalesce(jsonb_agg(to_jsonb(g) ORDER BY g.id),'[]') INTO rows
    FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=ANY(ids) AND g.revoked_at IS NULL AND s.state='active'
      AND (g.grantee_id=actor OR g.granted_by=actor);
  result:=result||jsonb_build_object('grants',rows);
  FOR t,predicate IN SELECT * FROM (VALUES
    ('places','x.id=ANY($1)'),('collections','x.id=ANY($1)'),
    ('date_plans','x.id=ANY($1)'),('visits','x.id=ANY($1)'),
    ('visit_reviews','x.id=ANY($1)'),('place_preferences','x.id=ANY($1)'),
    ('date_plan_participants','x.plan_id=ANY($1)'),('visit_participants','x.visit_id=ANY($1)'),
    ('collection_entries','x.collection_id=ANY($1) AND x.place_id=ANY($1)'),
    ('dishes','x.place_id=ANY($1)'),
    ('dish_preferences','x.account_id=$2 AND EXISTS(SELECT FROM food_places.dishes d WHERE d.id=x.dish_id AND d.place_id=ANY($1))'),
    ('visit_items','x.visit_id=ANY($1)'),
    ('dish_reviews','x.reviewer_id=$2 AND EXISTS(SELECT FROM food_places.visit_items i WHERE i.id=x.item_id AND i.visit_id=ANY($1))'),
    ('visit_review_revisions','x.review_id=ANY($1) AND EXISTS(SELECT FROM account_platform.resources r WHERE r.id=x.review_id AND r.owner_id=$2)'),
    ('diary_links','x.visit_id=ANY($1) AND (NOT $4 OR app_internal.can_read_resource($3,x.diary_id))'),
    ('place_covers','x.place_id=ANY($1) AND EXISTS(SELECT FROM media_library.media_usage_links u WHERE u.id=x.usage_id AND u.revoked_at IS NULL AND (NOT $4 OR app_internal.can_read_resource($3,u.media_id)))')
  ) spec(name,condition) LOOP
    EXECUTE format('SELECT coalesce(jsonb_agg(food_places.export_row($3,%L,to_jsonb(x))),''[]'')
      FROM food_places.%I x WHERE %s',t,t,predicate) INTO rows USING ids,actor,h,for_export;
    -- Backup retains unresolved internal references. Downloads redact them.
    IF NOT for_export THEN
      EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(x)),''[]'') FROM food_places.%I x WHERE %s',t,predicate)
        INTO rows USING ids,actor,h,for_export;
    END IF;
    result:=result||jsonb_build_object(t,rows);
  END LOOP;
  SELECT jsonb_build_object(
    'media',coalesce((SELECT jsonb_agg(jsonb_build_object('usage',u.id,'target',u.consumer_resource_id,'media',u.media_id))
      FROM media_library.media_usage_links u WHERE u.consumer_module='M03' AND u.consumer_resource_id=ANY(ids)
        AND u.revoked_at IS NULL AND (NOT for_export OR app_internal.can_read_resource(h,u.media_id))),'[]'),
    'calendar',coalesce((SELECT jsonb_agg(jsonb_build_object('link',l.id,'source',l.source_resource_id,'event',l.event_id))
      FROM couple_calendar.event_source_links l WHERE l.source_resource_id=ANY(ids)
        AND l.state IN ('linked','pending_sync','conflict') AND (NOT for_export OR app_internal.can_read_resource(h,l.event_id))),'[]'),
    'trips',coalesce((SELECT jsonb_agg(jsonb_build_object('stop',s.id,'place',s.place_id,'trip',s.trip_id))
      FROM travel_planner.trip_stops s WHERE s.place_id=ANY(ids) AND (NOT for_export OR app_internal.can_read_resource(h,s.trip_id))),'[]'),
    'expenses',coalesce((SELECT jsonb_agg(jsonb_build_object('source',s.source_id,'expense',s.expense_id))
      FROM budget_savings.expense_sources s WHERE s.source_id=ANY(ids)
        AND (NOT for_export OR app_internal.can_read_resource(h,s.expense_id))),'[]')
  ) INTO refs;
  RETURN result||jsonb_build_object('references',refs);
END $$;

-- Restore missing owned M03 rows only. Existing rows and current grants remain authoritative.
CREATE FUNCTION food_places.restore_section(h text,payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); ids uuid[]; t text; condition text; rows jsonb;
  skipped integer:=0; missing integer:=0; withheld integer:=0;
BEGIN
  IF actor IS NULL OR payload->>'section'<>'m03.food_places' OR payload->>'schema_version'<>'1' THEN
    RAISE EXCEPTION 'invalid section' USING ERRCODE='22023'; END IF;
  SELECT coalesce(array_agg(s.id),'{}'::uuid[]) INTO ids
  FROM jsonb_populate_recordset(NULL::account_platform.resources,payload->'resources') s
  WHERE s.module='M03' AND s.owner_id=actor AND s.kind IN
    ('place','collection','date_plan','visit','visit_review','place_preference')
    AND (NOT EXISTS(SELECT FROM account_platform.resources live WHERE live.id=s.id)
      OR EXISTS(SELECT FROM account_platform.resources live WHERE live.id=s.id AND live.owner_id=actor AND live.module='M03'))
    AND CASE s.kind
      WHEN 'place' THEN NOT EXISTS(SELECT FROM food_places.places x WHERE x.id=s.id)
      WHEN 'collection' THEN NOT EXISTS(SELECT FROM food_places.collections x WHERE x.id=s.id)
      WHEN 'date_plan' THEN NOT EXISTS(SELECT FROM food_places.date_plans x WHERE x.id=s.id)
      WHEN 'visit' THEN NOT EXISTS(SELECT FROM food_places.visits x WHERE x.id=s.id)
      WHEN 'visit_review' THEN NOT EXISTS(SELECT FROM food_places.visit_reviews x WHERE x.id=s.id)
      WHEN 'place_preference' THEN NOT EXISTS(SELECT FROM food_places.place_preferences x WHERE x.id=s.id)
      ELSE false END;
  INSERT INTO account_platform.resources
    SELECT s.* FROM jsonb_populate_recordset(NULL::account_platform.resources,payload->'resources') s
    WHERE s.id=ANY(ids) ON CONFLICT(id) DO NOTHING;
  FOR t,condition IN SELECT * FROM (VALUES
    ('places','x.id=ANY($1)'),
    ('collections','x.id=ANY($1)'),
    ('date_plans','x.id=ANY($1) AND EXISTS(SELECT FROM food_places.places p WHERE p.id=x.primary_place_id)
      AND (x.collection_id IS NULL OR EXISTS(SELECT FROM food_places.collections c WHERE c.id=x.collection_id))'),
    ('visits','x.id=ANY($1) AND EXISTS(SELECT FROM food_places.places p WHERE p.id=x.place_id)
      AND (x.plan_id IS NULL OR EXISTS(SELECT FROM food_places.date_plans p WHERE p.id=x.plan_id))'),
    ('visit_reviews','x.id=ANY($1) AND EXISTS(SELECT FROM food_places.visits v WHERE v.id=x.visit_id)'),
    ('place_preferences','x.id=ANY($1) AND EXISTS(SELECT FROM food_places.places p WHERE p.id=x.place_id)'),
    ('date_plan_participants','x.plan_id=ANY($1) AND EXISTS(SELECT FROM food_places.date_plans p WHERE p.id=x.plan_id)'),
    ('visit_participants','x.visit_id=ANY($1) AND EXISTS(SELECT FROM food_places.visits v WHERE v.id=x.visit_id)'),
    ('collection_entries','x.collection_id=ANY($1) AND EXISTS(SELECT FROM food_places.collections c WHERE c.id=x.collection_id)
       AND EXISTS(SELECT FROM food_places.places p WHERE p.id=x.place_id AND app_internal.can_read_resource($2,p.id))'),
    ('dishes','x.place_id=ANY($1) AND EXISTS(SELECT FROM food_places.places p WHERE p.id=x.place_id)'),
    ('dish_preferences','x.account_id=app_internal.session_actor($2) AND EXISTS(
       SELECT FROM food_places.dishes d WHERE d.id=x.dish_id AND d.place_id=ANY($1))'),
    ('visit_items','x.visit_id=ANY($1) AND EXISTS(SELECT FROM food_places.visits v WHERE v.id=x.visit_id)
       AND (x.dish_id IS NULL OR EXISTS(SELECT FROM food_places.dishes d WHERE d.id=x.dish_id))'),
    ('dish_reviews','x.reviewer_id=app_internal.session_actor($2) AND EXISTS(
       SELECT FROM food_places.visit_items i WHERE i.id=x.item_id AND i.visit_id=ANY($1))'),
    ('visit_review_revisions','x.review_id=ANY($1) AND EXISTS(SELECT FROM food_places.visit_reviews v WHERE v.id=x.review_id)'),
    ('diary_links','x.visit_id=ANY($1) AND EXISTS(SELECT FROM food_places.visits v WHERE v.id=x.visit_id)
       AND app_internal.can_read_resource($2,x.diary_id)'),
    ('place_covers','x.place_id=ANY($1) AND EXISTS(SELECT FROM food_places.places p WHERE p.id=x.place_id)
       AND EXISTS(SELECT FROM media_library.media_usage_links u WHERE u.id=x.usage_id AND u.revoked_at IS NULL
         AND app_internal.can_read_resource($2,u.media_id))')
  ) spec(name,filter) LOOP
    EXECUTE format('INSERT INTO food_places.%I SELECT x.* FROM jsonb_populate_recordset(NULL::food_places.%I,$3) x
      WHERE %s %s',t,t,condition,CASE WHEN t='collection_entries'
        THEN 'ON CONFLICT(collection_id,place_id) DO NOTHING' ELSE 'ON CONFLICT DO NOTHING' END)
      USING ids,h,coalesce(payload->t,'[]'::jsonb);
  END LOOP;
  INSERT INTO food_places.missing_media_references(target_id,usage_id)
  SELECT (m->>'target')::uuid,(m->>'usage')::uuid FROM jsonb_array_elements(payload->'references'->'media') m
  WHERE (m->>'target')::uuid=ANY(ids) AND NOT EXISTS(
    SELECT FROM media_library.media_usage_links u WHERE u.id=(m->>'usage')::uuid
      AND u.consumer_resource_id=(m->>'target')::uuid AND u.revoked_at IS NULL
      AND app_internal.can_read_resource(h,u.media_id)) ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS missing=ROW_COUNT;
  SELECT count(*) INTO skipped FROM unnest(ids) id WHERE NOT EXISTS(
    SELECT FROM food_places.places p WHERE p.id=id UNION ALL SELECT FROM food_places.collections c WHERE c.id=id
    UNION ALL SELECT FROM food_places.date_plans p WHERE p.id=id UNION ALL SELECT FROM food_places.visits v WHERE v.id=id
    UNION ALL SELECT FROM food_places.visit_reviews v WHERE v.id=id UNION ALL SELECT FROM food_places.place_preferences p WHERE p.id=id);
  SELECT count(*) INTO withheld FROM jsonb_populate_recordset(NULL::account_platform.resource_grants,
    coalesce(payload->'grants','[]')) g WHERE g.resource_id=ANY(ids) AND NOT EXISTS(
      SELECT FROM account_platform.resource_grants live WHERE live.id=g.id AND live.revoked_at IS NULL);
  RETURN jsonb_build_object('restored',cardinality(ids)-skipped,'unavailable',skipped,
    'missingMedia',missing,'withheldGrants',withheld,'permissions','current');
END $$;

ALTER FUNCTION food_places.read_references(text,jsonb) RENAME TO read_references_base;
CREATE FUNCTION food_places.read_references(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE result jsonb:=food_places.read_references_base(h,q); missing jsonb;
BEGIN
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',m.usage_id,'unavailable',true)),'[]') INTO missing
    FROM food_places.missing_media_references m WHERE m.target_id=(q->>'target')::uuid
      AND NOT EXISTS(SELECT FROM media_library.media_usage_links u WHERE u.id=m.usage_id
        AND u.revoked_at IS NULL);
  RETURN jsonb_set(result,'{media}',(result->'media')||missing);
END $$;

-- The shared job tables record explicitly scoped M03 sections. Full-system jobs
-- remain unavailable until their other domain sections are implemented.
CREATE FUNCTION food_places.change_portability(h text,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); job uuid:=gen_random_uuid();
  op text:=q->>'op'; requested_scope text:=q->>'scope'; section jsonb; outcome jsonb;
  source uuid:=nullif(q->>'source','')::uuid; purpose text;
BEGIN
  IF actor IS NULL OR q->'confirmed' IS DISTINCT FROM 'true'::jsonb
    OR requested_scope NOT IN ('personal','shared') OR requested_scope IS NULL THEN
    RAISE EXCEPTION 'invalid section request' USING ERRCODE='22023'; END IF;
  IF op='portability.restore' THEN
    SELECT payload INTO section FROM food_places.portability_sections s
      WHERE s.job_id=source AND s.account_id=actor AND s.purpose='backup' AND s.scope=requested_scope;
    IF NOT FOUND THEN RAISE EXCEPTION 'backup unavailable' USING ERRCODE='42501'; END IF;
    outcome:=food_places.restore_section(h,section);
    INSERT INTO account_platform.restore_jobs(id,account_id,scope,source_job_id,status,result_ref,completed_at)
      VALUES(job,actor,requested_scope,source,'completed','m03.food_places:'||job,clock_timestamp());
    purpose:='restore';
    section:=outcome;
  ELSIF op='portability.backup' THEN
    INSERT INTO account_platform.backup_jobs(id,account_id,scope,status,result_ref,completed_at)
      VALUES(job,actor,requested_scope,'completed','m03.food_places:'||job,clock_timestamp());
    purpose:='backup'; section:=food_places.portable_section(h,requested_scope,false);
  ELSIF op='portability.export' THEN
    INSERT INTO account_platform.export_jobs(id,account_id,scope,status,result_ref,completed_at)
      VALUES(job,actor,requested_scope,'completed','m03.food_places:'||job,clock_timestamp());
    purpose:='export'; section:=food_places.portable_section(h,requested_scope,true);
  ELSE RAISE EXCEPTION 'invalid section request' USING ERRCODE='22023'; END IF;
  INSERT INTO food_places.portability_sections(job_id,account_id,purpose,scope,payload)
    VALUES(job,actor,purpose,requested_scope,section);
  RETURN job;
END $$;
CREATE FUNCTION food_places.portability_jobs(h text)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',job_id,'purpose',purpose,'scope',scope,
    'created',created_at,'outcome',CASE WHEN purpose='restore' THEN payload END)
    ORDER BY created_at DESC),'[]') FROM food_places.portability_sections
  WHERE account_id=app_internal.session_actor(h)
$$;
ALTER FUNCTION app_internal.write_food_places(text,uuid,jsonb) RENAME TO write_food_places_trash;
CREATE FUNCTION app_internal.write_food_places(h text,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); job uuid; prior app_internal.command_receipts%ROWTYPE;
  fingerprint text:=encode(sha256(convert_to(q::text,'UTF8')),'hex'); missing_unlink boolean;
BEGIN
  missing_unlink:=q->>'op'='media.unlink' AND (
    EXISTS(SELECT FROM food_places.missing_media_references m WHERE m.target_id=(q->>'target')::uuid
      AND m.usage_id=(q->>'usage')::uuid)
    OR EXISTS(SELECT FROM app_internal.command_receipts r WHERE r.actor_id=actor AND r.command_id=cmd
      AND r.action='media.missing.unlink'));
  IF coalesce(q->>'op','') NOT IN ('portability.backup','portability.restore','portability.export')
    AND NOT coalesce(missing_unlink,false) THEN
    RETURN app_internal.write_food_places_trash(h,cmd,q);
  END IF;
  IF actor IS NULL OR cmd IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('places:'||actor::text||cmd::text,0));
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M03' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'different command' USING ERRCODE='40001'; END IF;
    IF missing_unlink THEN PERFORM food_places.require_access(h,(q->>'target')::uuid,q->>'kind','edit'); END IF;
    RETURN prior.result_ref;
  END IF;
  IF missing_unlink THEN
    IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb OR q->>'kind' NOT IN ('place','visit') THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023'; END IF;
    PERFORM food_places.require_access(h,(q->>'target')::uuid,q->>'kind','edit');
    job:=(q->>'usage')::uuid;
    DELETE FROM food_places.missing_media_references WHERE target_id=(q->>'target')::uuid AND usage_id=job;
  ELSE
    job:=food_places.change_portability(h,q);
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M03',CASE WHEN missing_unlink THEN 'media.missing.unlink' ELSE q->>'op' END,fingerprint,job);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,CASE WHEN missing_unlink THEN 'M03' ELSE 'M10' END,
      CASE WHEN missing_unlink THEN 'media.missing.unlink' ELSE q->>'op' END,job);
  RETURN job;
EXCEPTION WHEN data_exception OR not_null_violation OR check_violation THEN
  RAISE EXCEPTION 'invalid section request' USING ERRCODE='22023';
END $$;
CREATE FUNCTION food_places.read_export(h text,job uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE scope text;
BEGIN
  SELECT s.scope INTO scope FROM food_places.portability_sections s
    WHERE s.job_id=job AND s.account_id=app_internal.session_actor(h) AND s.purpose='export';
  IF NOT FOUND THEN RAISE EXCEPTION 'export unavailable' USING ERRCODE='42501'; END IF;
  -- Re-evaluate current visibility at delivery.
  RETURN food_places.portable_section(h,scope,true);
END $$;
CREATE OR REPLACE FUNCTION app_internal.read_food_places(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF q->>'view'='export' THEN RETURN food_places.read_export(h,(q->>'job')::uuid); END IF;
  IF q->>'view'='portability' THEN RETURN jsonb_build_object('jobs',food_places.portability_jobs(h)); END IF;
  IF q->>'view'='trash_impact' THEN RETURN food_places.trash_impact(h,(q->>'target')::uuid,q->>'kind'); END IF;
  IF q->>'view' IN ('trip_options','expenses','expense_options') THEN RETURN food_places.read_integrations(h,q); END IF;
  IF q->>'view'='references' THEN RETURN food_places.read_references(h,q); END IF;
  IF q->>'view'='discover' THEN RETURN food_places.discover(h,q); END IF;
  IF q->>'view'='menu' THEN RETURN food_places.read_menu(h,q); END IF;
  RETURN app_internal.read_food_places_reviews(h,q);
END $$;
REVOKE ALL ON FUNCTION food_places.export_row(text,text,jsonb),food_places.portable_section(text,text,boolean),
  food_places.restore_section(text,jsonb),food_places.read_export(text,uuid),
  food_places.change_portability(text,jsonb),food_places.portability_jobs(text),food_places.read_references(text,jsonb),
  app_internal.write_food_places_trash(text,uuid,jsonb),app_internal.write_food_places(text,uuid,jsonb) FROM PUBLIC;
DO $runtime$ BEGIN
  IF EXISTS(SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.write_food_places_trash(text,uuid,jsonb) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.write_food_places(text,uuid,jsonb) TO ourspace_runtime;
  END IF;
END $runtime$;
