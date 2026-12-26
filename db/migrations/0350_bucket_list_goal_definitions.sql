-- M06 D06-09, D11, D19. Progress from visits is never cached in the goal.
CREATE TABLE bucket_list.goals (
  id uuid PRIMARY KEY REFERENCES bucket_list.items(id),
  state text NOT NULL DEFAULT 'draft' CHECK(state IN ('draft','active','paused','cancelled','completed')),
  method text NOT NULL CHECK(method IN ('numeric','checklist','outcome','linked')),
  criteria text NOT NULL DEFAULT '',
  definition integer NOT NULL DEFAULT 1 CHECK(definition>0),
  target numeric CHECK(target>0 AND target<=9007199254740991),
  unit text,
  current_value numeric CHECK(abs(current_value)<=9007199254740991),
  deadline_date date,
  metric text CHECK(metric IN ('places','visits')),
  from_date date,
  until_date date,
  participant text NOT NULL DEFAULT 'visible' CHECK(participant IN ('visible','owner')),
  outcome_met boolean NOT NULL DEFAULT false,
  CHECK(from_date IS NULL OR until_date IS NULL OR from_date<=until_date)
);
CREATE TABLE bucket_list.goal_wishes (
  goal_id uuid NOT NULL REFERENCES bucket_list.goals(id),
  wish_id uuid NOT NULL REFERENCES bucket_list.items(id),
  PRIMARY KEY(goal_id,wish_id)
);
CREATE INDEX goal_wishes_by_wish ON bucket_list.goal_wishes(wish_id);

ALTER TABLE bucket_list.goals ENABLE ROW LEVEL SECURITY;
ALTER TABLE bucket_list.goals FORCE ROW LEVEL SECURITY;
ALTER TABLE bucket_list.goal_wishes ENABLE ROW LEVEL SECURITY;
ALTER TABLE bucket_list.goal_wishes FORCE ROW LEVEL SECURITY;
REVOKE ALL ON bucket_list.goals,bucket_list.goal_wishes FROM PUBLIC;

INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES ('M06','goal','editor'),('M06','goal','viewer');

-- M03 owns places and visits. A linked Goal only stores its metric/filter and
-- recomputes the aggregate on every authorized read, never a cached balance.
CREATE FUNCTION food_places.goal_visits(h text,g bucket_list.goals)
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
    AND (g.from_date IS NULL OR v.visited_on>=g.from_date)
    AND (g.until_date IS NULL OR v.visited_on<=g.until_date)
    AND (g.participant='visible' OR EXISTS(
      SELECT FROM food_places.visit_participants vp
      WHERE vp.visit_id=v.id AND vp.account_id=r.owner_id
        AND vp.state='confirmed'))
$$;
REVOKE ALL ON FUNCTION food_places.goal_visits(text,bucket_list.goals) FROM PUBLIC;

CREATE FUNCTION bucket_list.goal_view(h text,g bucket_list.goals)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT to_jsonb(g) || jsonb_build_object('linked',
    CASE WHEN g.method='linked' AND g.metric IS NOT NULL
      THEN food_places.goal_visits(h,g) END)
$$;

CREATE FUNCTION bucket_list.project_item(h text,entry jsonb)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT CASE WHEN entry->>'kind'='goal' AND NOT (entry ? 'deleted')
    THEN entry||jsonb_build_object(
      'goal',bucket_list.goal_view(h,g),
      'sourceIds',coalesce((SELECT jsonb_agg(w.wish_id) FROM bucket_list.goal_wishes w
        WHERE w.goal_id=g.id AND app_internal.can_read_resource(h,w.wish_id)),'[]'))
    ELSE entry END
  FROM (SELECT 1) seed LEFT JOIN bucket_list.goals g ON g.id=(entry->>'id')::uuid
$$;

CREATE OR REPLACE FUNCTION app_internal.read_bucket_list(h text,q jsonb)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT coalesce(jsonb_agg(bucket_list.project_item(h,entry) ORDER BY n),'[]')
  FROM jsonb_array_elements(bucket_list.read_items(h,coalesce(q,'{}'))) WITH ORDINALITY t(entry,n)
$$;

-- Preserve provenance without copying Wish data or broadening its ACL. The
-- option to mark Planned is a separate user choice and requires Wish edit
-- access; a retry is idempotent through the outer command receipt.
CREATE FUNCTION bucket_list.attach_wish(h text,actor uuid,target uuid,q jsonb)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  wish uuid := (q->>'wish')::uuid;
  plan boolean := coalesce((q->>'plan')::boolean,false);
  another boolean := coalesce((q->>'another')::boolean,false);
  r account_platform.resources;
BEGIN
  IF wish IS NULL OR wish=target THEN
    RAISE EXCEPTION 'invalid wish' USING ERRCODE='22023';
  END IF;
  r := bucket_list.require_item_access(h,wish,CASE WHEN plan THEN 'edit' ELSE 'read' END);
  IF r.kind<>'wish' OR NOT EXISTS(
    SELECT FROM bucket_list.items WHERE id=wish AND NOT is_archived)
  THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF r.version IS DISTINCT FROM (q->>'wishVersion')::bigint THEN
    RAISE EXCEPTION 'conflict' USING ERRCODE='40001';
  END IF;
  IF NOT another AND EXISTS(
    SELECT FROM bucket_list.goal_wishes gw
    WHERE gw.wish_id=wish AND app_internal.can_read_resource(h,gw.goal_id))
  THEN RAISE EXCEPTION 'conflict' USING ERRCODE='40001'; END IF;

  INSERT INTO bucket_list.goal_wishes(goal_id,wish_id) VALUES(target,wish);
  IF plan THEN
    UPDATE bucket_list.items SET status='planned',updated_at=clock_timestamp()
      WHERE id=wish AND status IN ('wishlisted','considering','planned');
    IF NOT FOUND THEN
      RAISE EXCEPTION 'invalid transition' USING ERRCODE='22023';
    END IF;
    UPDATE account_platform.resources SET version=version+1 WHERE id=wish;
    INSERT INTO bucket_list.history(item_id,actor_id,action,details)
      VALUES(wish,actor,'planned',jsonb_build_object('status','planned'));
  END IF;
END $$;

CREATE FUNCTION bucket_list.validate_goal(g bucket_list.goals)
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
    IF g.metric IS NULL OR g.metric NOT IN ('places','visits')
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

CREATE FUNCTION bucket_list.change_goal(h text,actor uuid,q jsonb)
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
  new_deadline date;
  deadline_text text := nullif(btrim(coalesce(q->>'deadline','')),'');
  from_text text := nullif(btrim(coalesce(q->>'from','')),'');
  until_text text := nullif(btrim(coalesce(q->>'until','')),'');
  changed boolean := false;
BEGIN
  IF op='goal.create' THEN
    target_id := gen_random_uuid();
    IF new_method IS NULL OR new_method NOT IN ('numeric','checklist','outcome','linked') THEN
      RAISE EXCEPTION 'invalid method' USING ERRCODE='22023';
    END IF;
    INSERT INTO account_platform.resources(id,module,kind,owner_id)
      VALUES(target_id,'M06','goal',actor);
    INSERT INTO bucket_list.items(id,title) VALUES(target_id,btrim(q->>'title'));
    INSERT INTO bucket_list.goals(id,method,state)
      VALUES(target_id,new_method,'draft') RETURNING * INTO g;
  ELSE
    r := bucket_list.require_item_access(h,target_id,'edit');
    IF r.kind<>'goal' OR NOT EXISTS(
      SELECT FROM bucket_list.items WHERE id=target_id AND NOT is_archived)
    THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF r.version IS DISTINCT FROM rev THEN
      RAISE EXCEPTION 'conflict' USING ERRCODE='40001';
    END IF;
    SELECT * INTO STRICT g FROM bucket_list.goals WHERE id=target_id;
    old_goal := g;
    IF g.state IN ('completed','cancelled') THEN
      RAISE EXCEPTION 'inactive' USING ERRCODE='42501';
    END IF;
  END IF;

  IF op IN ('goal.create','goal.edit') THEN
    IF new_method IS NULL OR new_method NOT IN ('numeric','checklist','outcome','linked') THEN
      RAISE EXCEPTION 'invalid method' USING ERRCODE='22023';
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
    IF new_metric IS NOT NULL AND new_metric NOT IN ('places','visits') THEN
      RAISE EXCEPTION 'invalid metric' USING ERRCODE='22023';
    END IF;
    IF new_participant NOT IN ('visible','owner') THEN
      RAISE EXCEPTION 'invalid participant' USING ERRCODE='22023';
    END IF;

    -- Meaningful progress-definition changes retain a new version. Once a Goal
    -- has left Draft, acceptance is required before changing its meaning.
    IF old_goal.id IS NOT NULL AND (
      new_method,new_criteria,new_target,new_unit,new_metric,new_from,new_until,new_participant
    ) IS DISTINCT FROM (
      old_goal.method,old_goal.criteria,old_goal.target,old_goal.unit,old_goal.metric,
      old_goal.from_date,old_goal.until_date,old_goal.participant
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
      IF jsonb_typeof(q->'met')<>'boolean' THEN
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
  ELSE
    RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
  END IF;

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
    until_date=g.until_date,participant=g.participant,outcome_met=g.outcome_met
    WHERE id=target_id;
  IF op<>'goal.create' THEN
    UPDATE account_platform.resources SET version=version+1 WHERE id=target_id;
  END IF;
  UPDATE bucket_list.items SET updated_at=clock_timestamp() WHERE id=target_id;
  INSERT INTO bucket_list.history(item_id,actor_id,action,details)
    VALUES(target_id,actor,op,jsonb_build_object(
      'source',CASE WHEN op='goal.create' THEN 'manual' ELSE
        CASE WHEN op='goal.progress' THEN 'manual' ELSE 'manual' END END,
      'old',CASE WHEN old_goal.id IS NULL THEN NULL ELSE to_jsonb(old_goal) END,
      'new',to_jsonb(g),
      'reason',nullif(btrim(coalesce(q->>'reason','')),'')));
  IF op='goal.create' AND q->>'wish' IS NOT NULL THEN
    PERFORM bucket_list.attach_wish(h,actor,target_id,q);
  END IF;
  RETURN target_id;
END $$;

ALTER FUNCTION bucket_list.change_item(text,uuid,jsonb)
  RENAME TO change_wish_or_collection;
CREATE FUNCTION bucket_list.change_item(h text,actor uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF q->>'op' LIKE 'goal.%' THEN
    RETURN bucket_list.change_goal(h,actor,q);
  END IF;
  IF q->>'op'='edit' AND EXISTS(
    SELECT FROM bucket_list.goals WHERE id=(q->>'id')::uuid)
  THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  RETURN bucket_list.change_wish_or_collection(h,actor,q);
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA bucket_list FROM PUBLIC;
