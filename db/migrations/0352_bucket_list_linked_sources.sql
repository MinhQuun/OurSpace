-- M06 D19. The reference is separate from history and Achievement snapshots.
-- Keep the UUID on deletion so a missing Place never widens to all Places.
ALTER TABLE bucket_list.goals DROP CONSTRAINT goals_metric_check,
  ADD CONSTRAINT goals_metric_check CHECK(metric IN ('places','visits','trip'));
CREATE TABLE bucket_list.goal_sources (
  goal_id uuid PRIMARY KEY REFERENCES bucket_list.goals(id) ON DELETE CASCADE,
  source_id uuid NOT NULL
);
ALTER TABLE bucket_list.goal_sources ENABLE ROW LEVEL SECURITY;
ALTER TABLE bucket_list.goal_sources FORCE ROW LEVEL SECURITY;
REVOKE ALL ON bucket_list.goal_sources FROM PUBLIC;

CREATE OR REPLACE FUNCTION food_places.goal_visits(h text,g bucket_list.goals)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object(
    'value',CASE g.metric
      WHEN 'places' THEN count(DISTINCT v.place_id)
      WHEN 'visits' THEN count(v.id)
    END,
    'checked',statement_timestamp(),'source','M03')
  FROM food_places.visits v
  JOIN food_places.places p ON p.id=v.place_id
  JOIN account_platform.resources r ON r.id=g.id
  WHERE app_internal.can_read_resource(h,g.id)
    AND app_internal.can_read_resource(h,v.id)
    AND app_internal.can_read_resource(h,p.id)
    AND NOT EXISTS(SELECT FROM bucket_list.goal_sources src
      WHERE src.goal_id=g.id AND src.source_id<>p.id)
    AND (g.from_date IS NULL OR v.visited_on>=g.from_date)
    AND (g.until_date IS NULL OR v.visited_on<=g.until_date)
    AND (g.participant='visible' OR EXISTS(
      SELECT FROM food_places.visit_participants vp
      WHERE vp.visit_id=v.id AND vp.account_id=r.owner_id
        AND vp.state='confirmed'))
$$;

CREATE FUNCTION bucket_list.linked_progress(h text,g bucket_list.goals)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  src uuid;
  details jsonb;
  unavailable jsonb := jsonb_build_object('unavailable',true,'checked',statement_timestamp(),
    'source',CASE WHEN g.metric='trip' THEN 'M04' ELSE 'M03' END);
BEGIN
  IF NOT app_internal.can_read_resource(h,g.id) THEN RETURN NULL; END IF;
  SELECT source_id INTO src FROM bucket_list.goal_sources WHERE goal_id=g.id;
  IF src IS NOT NULL AND NOT app_internal.can_read_resource(h,src) THEN RETURN unavailable; END IF;
  IF g.metric='trip' THEN
    SELECT jsonb_build_object('source','M04','id',t.id,'name',t.title,
      'checked',statement_timestamp(),'changed',t.status_changed_at,
      'status',CASE WHEN t.is_archived THEN 'archived' ELSE t.status END,
      'value',CASE WHEN t.status='completed' AND NOT t.is_archived THEN 1 ELSE 0 END)
      INTO details FROM travel_planner.trips t WHERE t.id=src;
    RETURN coalesce(details,unavailable);
  END IF;
  IF src IS NULL THEN RETURN food_places.goal_visits(h,g); END IF;
  SELECT jsonb_build_object('id',p.id,'name',p.name) INTO details
    FROM food_places.places p WHERE p.id=src;
  IF details IS NULL THEN RETURN unavailable; END IF;
  RETURN details||food_places.goal_visits(h,g);
END $$;

CREATE OR REPLACE FUNCTION bucket_list.validate_goal(g bucket_list.goals)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  -- Draft may be incomplete; Cancelled keeps whatever valid definition it had.
  IF g.state IN ('draft','cancelled') THEN RETURN; END IF;
  IF g.method='numeric' THEN
    IF g.target IS NULL OR g.target<=0 OR g.target>9007199254740991
      OR g.current_value IS NULL OR abs(g.current_value)>9007199254740991
      OR nullif(btrim(coalesce(g.unit,'')),'') IS NULL
    THEN RAISE EXCEPTION 'invalid definition' USING ERRCODE='22023'; END IF;
  ELSIF g.method='checklist' THEN
    IF g.criteria !~ '[^[:space:]]' THEN
      RAISE EXCEPTION 'invalid definition' USING ERRCODE='22023';
    END IF;
  ELSIF g.method='outcome' THEN
    IF g.criteria !~ '[^[:space:]]' THEN
      RAISE EXCEPTION 'invalid definition' USING ERRCODE='22023';
    END IF;
  ELSIF g.method='linked' THEN
    IF g.metric IS NULL OR g.metric NOT IN ('places','visits','trip')
      OR (g.metric='trip' AND g.target IS DISTINCT FROM 1)
      OR g.target IS NULL OR g.target<=0 OR g.target>9007199254740991
      OR trunc(g.target)<>g.target
      OR g.participant NOT IN ('visible','owner')
      OR (g.from_date IS NOT NULL AND g.until_date IS NOT NULL
        AND g.from_date>g.until_date)
    THEN RAISE EXCEPTION 'invalid definition' USING ERRCODE='22023'; END IF;
  ELSE
    RAISE EXCEPTION 'invalid definition' USING ERRCODE='22023';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION bucket_list.goal_ready(h text,g bucket_list.goals)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT CASE g.method
    WHEN 'numeric' THEN g.current_value IS NOT NULL AND g.target IS NOT NULL
      AND g.target>0 AND g.current_value>=g.target
    WHEN 'outcome' THEN g.outcome_met
    WHEN 'checklist' THEN (bucket_list.goal_checklist(g)->>'eligible')::int>0
      AND (bucket_list.goal_checklist(g)->>'done')::int
        =(bucket_list.goal_checklist(g)->>'eligible')::int
    WHEN 'linked' THEN g.target IS NOT NULL AND g.metric IS NOT NULL
      AND coalesce((bucket_list.linked_progress(h,g)->>'value')::numeric>=g.target,false)
    ELSE false END
$$;

CREATE OR REPLACE FUNCTION bucket_list.goal_view(h text,g bucket_list.goals)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT to_jsonb(g) || jsonb_build_object(
    'linked',CASE WHEN g.method='linked' AND g.metric IS NOT NULL
      THEN bucket_list.linked_progress(h,g) END,
    'checklist',bucket_list.goal_checklist(g),
    'ready',bucket_list.goal_ready(h,g),
    'confirmations',bucket_list.goal_confirmations_json(g),
    'milestones',coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id',m.id,'goalId',m.goal_id,'title',m.title,'criteria',m.criteria,
        'ownerId',m.owner_id,'dueDate',m.due_date,'status',m.status,
        'position',m.position,'completedAt',m.completed_at,'updatedAt',m.updated_at)
        ORDER BY m.position,m.created_at,m.id)
      FROM bucket_list.milestones m WHERE m.goal_id=g.id),'[]'::jsonb),
    'tasks',coalesce((
      SELECT jsonb_agg(bucket_list.task_json(h,t)
        ORDER BY t.milestone_id NULLS FIRST,t.position,t.created_at,t.id)
      FROM bucket_list.tasks t WHERE t.goal_id=g.id),'[]'::jsonb))
$$;

-- Validate and record source changes as part of the same definition revision.
CREATE OR REPLACE FUNCTION bucket_list.change_goal(h text,actor uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text := q->>'op';
  target_id uuid := (q->>'id')::uuid;
  rev bigint := (q->>'version')::bigint;
  r account_platform.resources;
  old_goal bucket_list.goals;
  g bucket_list.goals;
  new_method text := q->>'method';
  new_criteria text := btrim(coalesce(q->>'criteria',''));
  new_target numeric;
  new_unit text;
  new_metric text;
  new_from date;
  new_until date;
  new_participant text := 'visible';
  new_confirmation_mode text;
  new_deadline date;
  deadline_text text := nullif(btrim(coalesce(q->>'deadline','')),'');
  from_text text := nullif(btrim(coalesce(q->>'from','')),'');
  until_text text := nullif(btrim(coalesce(q->>'until','')),'');
  old_source uuid;
  new_source uuid;
  changed boolean := false;
BEGIN
  IF q ?| ARRAY['actor','actorId','confirmAs','confirmedBy'] THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  IF op='goal.create' THEN
    target_id := gen_random_uuid();
    new_confirmation_mode := coalesce(nullif(btrim(coalesce(q->>'confirmationMode','')),''),'owner');
    IF new_method IS NULL OR new_method NOT IN ('numeric','checklist','outcome','linked') THEN
      RAISE EXCEPTION 'invalid method' USING ERRCODE='22023';
    END IF;
    IF new_confirmation_mode NOT IN ('owner','both') THEN
      RAISE EXCEPTION 'invalid confirmation mode' USING ERRCODE='22023';
    END IF;
    INSERT INTO account_platform.resources(id,module,kind,owner_id)
      VALUES(target_id,'M06','goal',actor);
    INSERT INTO bucket_list.items(id,title) VALUES(target_id,btrim(q->>'title'));
    INSERT INTO bucket_list.goals(id,method,state,confirmation_mode)
      VALUES(target_id,new_method,'draft',new_confirmation_mode) RETURNING * INTO g;
  ELSE
    r := bucket_list.require_item_access(h,target_id,
      CASE WHEN op IN ('goal.pause','goal.resume','goal.cancel','goal.reopen') THEN 'owner' ELSE 'edit' END);
    IF r.kind<>'goal' OR NOT EXISTS(
      SELECT FROM bucket_list.items WHERE id=target_id AND NOT is_archived)
    THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF r.version IS DISTINCT FROM rev THEN
      RAISE EXCEPTION 'conflict' USING ERRCODE='40001';
    END IF;
    SELECT * INTO STRICT g FROM bucket_list.goals WHERE id=target_id;
    old_goal := g;
    IF g.state IN ('completed','cancelled') AND op<>'goal.reopen' THEN
      RAISE EXCEPTION 'inactive' USING ERRCODE='42501';
    END IF;
  END IF;

  IF op IN ('goal.create','goal.edit') THEN
    IF new_method IS NULL OR new_method NOT IN ('numeric','checklist','outcome','linked') THEN
      RAISE EXCEPTION 'invalid method' USING ERRCODE='22023';
    END IF;
    new_confirmation_mode := coalesce(
      nullif(btrim(coalesce(q->>'confirmationMode','')),''),
      CASE WHEN old_goal.id IS NULL THEN 'owner' ELSE old_goal.confirmation_mode END);
    IF new_confirmation_mode NOT IN ('owner','both') THEN
      RAISE EXCEPTION 'invalid confirmation mode' USING ERRCODE='22023';
    END IF;
    IF deadline_text IS NOT NULL AND deadline_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
      RAISE EXCEPTION 'invalid date' USING ERRCODE='22023';
    END IF;
    IF from_text IS NOT NULL AND from_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
      RAISE EXCEPTION 'invalid date' USING ERRCODE='22023';
    END IF;
    IF until_text IS NOT NULL AND until_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
      RAISE EXCEPTION 'invalid date' USING ERRCODE='22023';
    END IF;
    IF new_method IN ('numeric','linked') AND q->>'target' IS NOT NULL
      AND jsonb_typeof(q->'target')<>'number' THEN
      RAISE EXCEPTION 'invalid target' USING ERRCODE='22023';
    END IF;
    IF q->>'current' IS NOT NULL AND jsonb_typeof(q->'current')<>'number' THEN
      RAISE EXCEPTION 'invalid current' USING ERRCODE='22023';
    END IF;
    new_deadline := deadline_text::date;
    new_target := CASE WHEN new_method IN ('numeric','linked')
      THEN (q->>'target')::numeric END;
    new_unit := CASE WHEN new_method='numeric'
      THEN nullif(btrim(q->>'unit'),'') END;
    new_metric := CASE WHEN new_method='linked'
      THEN nullif(btrim(q->>'metric'),'') END;
    new_from := CASE WHEN new_method='linked' THEN from_text::date END;
    new_until := CASE WHEN new_method='linked' THEN until_text::date END;
    new_participant := CASE WHEN new_method='linked'
      THEN coalesce(nullif(q->>'participant',''),'visible') ELSE 'visible' END;
    IF new_metric IS NOT NULL AND new_metric NOT IN ('places','visits','trip') THEN
      RAISE EXCEPTION 'invalid metric' USING ERRCODE='22023';
    END IF;
    IF new_participant NOT IN ('visible','owner') THEN
      RAISE EXCEPTION 'invalid participant' USING ERRCODE='22023';
    END IF;

    SELECT source_id INTO old_source FROM bucket_list.goal_sources WHERE goal_id=target_id;
    IF new_metric IS NOT NULL THEN
      new_source := CASE WHEN q ? 'sourceId' THEN (q->>'sourceId')::uuid
        WHEN new_metric=old_goal.metric THEN old_source END;
      IF new_metric='trip' THEN
        new_target := 1;
        new_from := NULL;
        new_until := NULL;
        new_participant := 'visible';
        IF new_source IS NULL AND (g.state<>'draft' OR coalesce((q->>'activate')::boolean,false)) THEN
          RAISE EXCEPTION 'invalid source' USING ERRCODE='22023';
        END IF;
      END IF;
      IF new_source IS NOT NULL THEN
        PERFORM 1 FROM account_platform.resources src WHERE src.id=new_source AND src.deleted_at IS NULL
          AND ((new_metric='trip' AND src.module='M04' AND src.kind='trip'
              AND EXISTS(SELECT FROM travel_planner.trips WHERE id=src.id))
            OR (new_metric IN ('visits','places') AND src.module='M03' AND src.kind='place'
              AND EXISTS(SELECT FROM food_places.places WHERE id=src.id))) FOR SHARE;
        IF NOT FOUND OR NOT app_internal.can_read_resource(h,new_source) THEN
          RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
        END IF;
      END IF;
    END IF;
    IF new_source IS DISTINCT FROM old_source THEN
      DELETE FROM bucket_list.goal_sources WHERE goal_id=target_id;
      IF new_source IS NOT NULL THEN
        INSERT INTO bucket_list.goal_sources(goal_id,source_id) VALUES(target_id,new_source);
      END IF;
    END IF;

    IF old_goal.id IS NOT NULL AND (
      new_method,new_criteria,new_target,new_unit,new_metric,new_from,new_until,
      new_participant,new_confirmation_mode,new_source
    ) IS DISTINCT FROM (
      old_goal.method,old_goal.criteria,old_goal.target,old_goal.unit,old_goal.metric,
      old_goal.from_date,old_goal.until_date,old_goal.participant,old_goal.confirmation_mode,old_source
    ) THEN
      IF old_goal.state<>'draft'
        AND NOT coalesce((q->>'acceptChange')::boolean,false)
      THEN
        RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023';
      END IF;
      changed := true;
    END IF;

    g.method := new_method;
    g.criteria := new_criteria;
    g.deadline_date := new_deadline;
    g.target := new_target;
    g.unit := new_unit;
    g.metric := new_metric;
    g.from_date := new_from;
    g.until_date := new_until;
    g.participant := new_participant;
    g.confirmation_mode := new_confirmation_mode;
    g.current_value := NULL;
    IF new_method='numeric' THEN
      IF old_goal.id IS NULL OR old_goal.state='draft'
        OR old_goal.method<>'numeric'
        OR old_goal.unit IS DISTINCT FROM new_unit
      THEN
        g.current_value := CASE WHEN q->>'current' IS NOT NULL
          THEN (q->>'current')::numeric END;
      ELSIF q->>'current' IS NOT NULL THEN
        g.current_value := (q->>'current')::numeric;
      ELSE
        g.current_value := old_goal.current_value;
      END IF;
    END IF;
    IF coalesce((q->>'activate')::boolean,false) AND g.state='draft' THEN
      g.state := 'active';
    END IF;
    IF changed THEN
      g.definition := old_goal.definition+1;
      g.outcome_met := false;
    END IF;
  ELSIF op='goal.progress' THEN
    IF g.state<>'active' THEN
      RAISE EXCEPTION 'invalid state' USING ERRCODE='22023';
    ELSIF g.method='numeric' THEN
      IF jsonb_typeof(q->'current')<>'number' THEN
        RAISE EXCEPTION 'invalid current' USING ERRCODE='22023';
      END IF;
      g.current_value := (q->>'current')::numeric;
    ELSIF g.method='outcome' THEN
      IF jsonb_typeof(q->'met') IS DISTINCT FROM 'boolean' THEN
        RAISE EXCEPTION 'invalid outcome' USING ERRCODE='22023';
      END IF;
      g.outcome_met := (q->>'met')::boolean;
    ELSE
      RAISE EXCEPTION 'invalid method' USING ERRCODE='22023';
    END IF;
  ELSIF op='goal.pause' AND g.state='active' THEN
    g.state := 'paused';
  ELSIF op='goal.resume' AND g.state='paused' THEN
    g.state := 'active';
  ELSIF op='goal.cancel' AND g.state IN ('draft','active','paused') THEN
    g.state := 'cancelled';
  ELSIF op='goal.confirm' THEN
    IF g.state<>'active' THEN
      RAISE EXCEPTION 'invalid state' USING ERRCODE='22023';
    END IF;
    IF bucket_list.goal_ready(h,g) IS NOT TRUE THEN
      RAISE EXCEPTION 'invalid progress' USING ERRCODE='22023';
    END IF;
    IF g.confirmation_mode='owner' THEN
      IF actor<>r.owner_id THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
      END IF;
    ELSE
      IF actor<>r.owner_id AND NOT EXISTS(
        SELECT FROM account_platform.resource_grants rg
        JOIN account_platform.couple_spaces s ON s.id=rg.space_id AND s.state='active'
        WHERE rg.resource_id=target_id AND rg.grantee_id=actor
          AND rg.revoked_at IS NULL AND rg.role='editor')
      THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
      END IF;
      IF NOT EXISTS(
        SELECT FROM account_platform.resource_grants rg
        JOIN account_platform.couple_spaces s ON s.id=rg.space_id AND s.state='active'
        WHERE rg.resource_id=target_id AND rg.revoked_at IS NULL AND rg.role='editor')
      THEN
        RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023';
      END IF;
    END IF;
    IF EXISTS(SELECT FROM bucket_list.goal_confirmations c
      WHERE c.goal_id=target_id AND c.actor_id=actor AND c.definition=g.definition)
    THEN
      RETURN target_id;
    END IF;
    INSERT INTO bucket_list.goal_confirmations(goal_id,actor_id,definition)
      VALUES(target_id,actor,g.definition);
    IF g.confirmation_mode='owner' THEN
      g.state := 'completed';
      g.completed_at := clock_timestamp();
      g.completed_definition := g.definition;
      g.completion_actor := actor;
    ELSIF EXISTS(
      SELECT FROM account_platform.resource_grants rg
      JOIN account_platform.couple_spaces s ON s.id=rg.space_id AND s.state='active'
      WHERE rg.resource_id=target_id AND rg.revoked_at IS NULL AND rg.role='editor'
        AND NOT EXISTS(SELECT FROM bucket_list.goal_confirmations c
          WHERE c.goal_id=target_id AND c.actor_id=rg.grantee_id
            AND c.definition=g.definition))
      OR NOT EXISTS(SELECT FROM bucket_list.goal_confirmations c
        WHERE c.goal_id=target_id AND c.actor_id=r.owner_id
          AND c.definition=g.definition)
    THEN
      NULL;
    ELSE
      g.state := 'completed';
      g.completed_at := clock_timestamp();
      g.completed_definition := g.definition;
      g.completion_actor := actor;
    END IF;
  ELSIF op='goal.reopen' THEN
    IF g.state<>'completed' THEN
      RAISE EXCEPTION 'invalid state' USING ERRCODE='22023';
    END IF;
    IF actor<>r.owner_id THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    IF g.method IN ('numeric','linked') THEN
      IF q->>'target' IS NULL OR jsonb_typeof(q->'target')<>'number' THEN
        RAISE EXCEPTION 'invalid target' USING ERRCODE='22023';
      END IF;
      g.target := (q->>'target')::numeric;
    ELSIF nullif(btrim(coalesce(q->>'criteria','')),'') IS NOT NULL THEN
      g.criteria := btrim(q->>'criteria');
    END IF;
    IF q ? 'deadline' THEN
      IF deadline_text IS NOT NULL AND deadline_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
        RAISE EXCEPTION 'invalid date' USING ERRCODE='22023';
      END IF;
      g.deadline_date := deadline_text::date;
    END IF;
    IF q ? 'current' THEN
      IF jsonb_typeof(q->'current')<>'number' THEN
        RAISE EXCEPTION 'invalid current' USING ERRCODE='22023';
      END IF;
      g.current_value := (q->>'current')::numeric;
    END IF;
    g.state := 'active';
    g.definition := old_goal.definition+1;
    g.completed_at := NULL;
    g.completed_definition := NULL;
    g.completion_actor := NULL;
    IF g.method='outcome' THEN g.outcome_met := false; END IF;
  ELSE
    RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
  END IF;

  IF op IN ('goal.progress','goal.edit') AND NOT changed AND
    (old_goal.current_value,old_goal.outcome_met) IS DISTINCT FROM (g.current_value,g.outcome_met)
    AND EXISTS(SELECT FROM bucket_list.goal_confirmations WHERE goal_id=g.id AND definition=g.definition)
  THEN g.definition := g.definition+1; END IF;
  PERFORM bucket_list.validate_goal(g);
  IF op IN ('goal.create','goal.edit') THEN
    UPDATE bucket_list.items SET title=btrim(q->>'title'),
      description=coalesce(q->>'description',''),
      category=CASE WHEN q ? 'category' THEN btrim(coalesce(q->>'category',''))
        ELSE category END,
      priority=CASE WHEN q ? 'priority' THEN coalesce(q->>'priority','')
        ELSE priority END,
      tags=CASE WHEN q ? 'tags' THEN ARRAY(SELECT DISTINCT btrim(value)
        FROM jsonb_array_elements_text(q->'tags') WHERE btrim(value)<>'')
        ELSE tags END
      WHERE id=target_id;
  END IF;
  UPDATE bucket_list.goals SET state=g.state,method=g.method,criteria=g.criteria,
    definition=g.definition,target=g.target,unit=g.unit,current_value=g.current_value,
    deadline_date=g.deadline_date,metric=g.metric,from_date=g.from_date,
    until_date=g.until_date,participant=g.participant,outcome_met=g.outcome_met,
    confirmation_mode=g.confirmation_mode,completed_at=g.completed_at,
    completed_definition=g.completed_definition,completion_actor=g.completion_actor
    WHERE id=target_id;
  IF op<>'goal.create' THEN
    UPDATE account_platform.resources SET version=version+1 WHERE id=target_id;
  END IF;
  UPDATE bucket_list.items SET updated_at=clock_timestamp() WHERE id=target_id;
  INSERT INTO bucket_list.history(item_id,actor_id,action,details)
    VALUES(target_id,actor,op,jsonb_build_object(
      'source','manual',
      'old',CASE WHEN old_goal.id IS NULL THEN NULL ELSE to_jsonb(old_goal) END,
      'new',to_jsonb(g),
      'reason',nullif(btrim(coalesce(q->>'reason','')),'')));
  IF op='goal.create' AND q->>'wish' IS NOT NULL THEN
    PERFORM bucket_list.attach_wish(h,actor,target_id,q);
  END IF;
  RETURN target_id;
END $$;

CREATE OR REPLACE FUNCTION app_internal.read_bucket_list(h text,q jsonb)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT CASE WHEN q->>'view'='sources' THEN (
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'name',title) ORDER BY title,id),'[]')
    FROM (
      SELECT p.id,p.name AS title FROM food_places.places p
        WHERE q->>'kind'='place' AND app_internal.can_read_resource(h,p.id)
      UNION ALL
      SELECT t.id,t.title FROM travel_planner.trips t
        WHERE q->>'kind'='trip' AND app_internal.can_read_resource(h,t.id)
    ) visible
  ) ELSE (
  SELECT coalesce(jsonb_agg(bucket_list.project_item(h,entry) ORDER BY n),'[]')
  FROM jsonb_array_elements(bucket_list.read_items(h,coalesce(q,'{}'))) WITH ORDINALITY t(entry,n)
  ) END
$$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA bucket_list FROM PUBLIC;
