-- M06 09.08. The same transition handles the Bucket API, M10 and expiry sweep.
-- Never let the receipt of a previous restore authorize a later deletion.
CREATE OR REPLACE FUNCTION app_internal.apply_bucket_trash_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  command uuid := gen_random_uuid();
BEGIN
  IF OLD.state = NEW.state THEN RETURN NEW; END IF;
  PERFORM 1 FROM account_platform.resources
    WHERE id = OLD.source_id AND module = 'M06'
      AND owner_id = OLD.owner_id AND deleted_at IS NOT NULL
    FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'bucket recovery unavailable' USING ERRCODE = '23505';
  END IF;
  IF NEW.state = 'restored' THEN
    IF OLD.state <> 'trashed' OR OLD.expires_at <= clock_timestamp() THEN
      RAISE EXCEPTION 'restore expired' USING ERRCODE = '23505';
    END IF;
    -- Restore always comes back Private; previously revoked grants stay revoked.
    UPDATE account_platform.resources SET deleted_at = NULL, version = version + 1
      WHERE id = OLD.source_id AND module = 'M06' AND deleted_at IS NOT NULL;
    UPDATE bucket_list.items SET updated_at = clock_timestamp() WHERE id = OLD.source_id;
    INSERT INTO bucket_list.history(item_id, actor_id, action, details)
      VALUES (OLD.source_id, OLD.owner_id, 'restore',
        jsonb_build_object('note', 'Khôi phục riêng tư; kiểm tra các liên kết hiện có.'));
  ELSIF NEW.state = 'purged' THEN
    IF OLD.state <> 'trashed' OR
        greatest(OLD.expires_at, OLD.trashed_at + interval '720 hours') > clock_timestamp() THEN
      RAISE EXCEPTION 'invalid trash transition' USING ERRCODE = '23505';
    END IF;
    PERFORM bucket_list.purge_item(OLD.source_id, OLD.owner_id);
    DELETE FROM bucket_list.trash_contents WHERE item_id = OLD.id;
  ELSE
    RAISE EXCEPTION 'invalid trash transition' USING ERRCODE = '23505';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES (OLD.owner_id, command, 'M06', 'trash.' || NEW.state,
      encode(sha256(convert_to(jsonb_build_array(OLD.id, NEW.state)::text, 'UTF8')), 'hex'),
      OLD.source_id);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), OLD.owner_id, command, 'M06', 'trash.' || NEW.state, OLD.source_id);
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION bucket_list.project_item(h text, entry jsonb)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT bucket_list.project_without_recovery(h, entry) || CASE
    WHEN entry ? 'deleted' THEN coalesce((
        SELECT jsonb_build_object('trashId', ti.id, 'canPurge',
          greatest(ti.expires_at, ti.trashed_at + interval '720 hours') <= statement_timestamp())
        FROM account_platform.trashed_items ti
        WHERE ti.source_id = (entry ->> 'id')::uuid AND ti.source_module = 'M06'
          AND ti.owner_id = app_internal.session_actor(h) AND ti.state = 'trashed'
        ORDER BY ti.trashed_at DESC LIMIT 1
      ), '{}'::jsonb)
    WHEN entry ->> 'role' = 'owner' THEN jsonb_build_object(
      'missingAfterRestore', bucket_list.has_missing_after_restore(h, (entry ->> 'id')::uuid)
    )
    ELSE '{}'::jsonb
  END
$$;

-- Child records retain their own IDs. Assignee IDs, by contrast, identify accounts.
CREATE FUNCTION bucket_list.strip_export_accounts(payload jsonb, field_name text DEFAULT '')
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  CASE jsonb_typeof(payload)
    WHEN 'object' THEN
      RETURN (SELECT coalesce(jsonb_object_agg(k, bucket_list.strip_export_accounts(v,k)), '{}')
        FROM jsonb_each(payload) e(k,v)
        WHERE k NOT IN ('actorId','ownerId','createdBy','completedBy','completion_actor','recipientId')
          AND NOT (field_name='assignees' AND k='id'));
    WHEN 'array' THEN
      RETURN (SELECT coalesce(jsonb_agg(bucket_list.strip_export_accounts(v,field_name) ORDER BY pos), '[]')
        FROM jsonb_array_elements(payload) WITH ORDINALITY e(v,pos));
    ELSE RETURN payload;
  END CASE;
END $$;

CREATE OR REPLACE FUNCTION bucket_list.sanitize_export_item(entry jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT bucket_list.strip_export_accounts((entry - 'partner' - 'grant' - 'ownerId' - 'actorId' - 'history')
    || CASE WHEN entry ? 'pins' THEN jsonb_build_object('pins', coalesce((
      SELECT jsonb_agg(p || CASE WHEN p ? 'source' THEN jsonb_build_object('referenceOnly', true) ELSE '{}'::jsonb END ORDER BY pos)
      FROM jsonb_array_elements(entry -> 'pins') WITH ORDINALITY x(p, pos)
    ), '[]'::jsonb)) ELSE '{}'::jsonb END
    || CASE WHEN (entry -> 'goal' -> 'linked') IS NOT NULL AND jsonb_typeof(entry -> 'goal' -> 'linked') = 'object'
      THEN jsonb_set(
        jsonb_build_object('goal', entry -> 'goal'),
        '{goal,linked,referenceOnly}', 'true'::jsonb
      ) ELSE '{}'::jsonb END
    || CASE WHEN entry ? 'calendar' THEN jsonb_build_object('calendar', coalesce((
      SELECT jsonb_object_agg(k, v || jsonb_build_object('referenceOnly', true))
      FROM jsonb_each(entry -> 'calendar') e(k, v)
    ), '{}'::jsonb)) ELSE '{}'::jsonb END)
$$;

-- Start with the requested domain. Filter permissions before loading titles and metadata.
CREATE OR REPLACE FUNCTION bucket_list.board_options(h text,k text)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  WITH candidates AS (
    SELECT id FROM photobooks.diary_entries WHERE k='diary'
    UNION ALL SELECT id FROM photobooks.photobooks WHERE k='book'
    UNION ALL SELECT id FROM food_places.places WHERE k='place'
    UNION ALL SELECT id FROM food_places.visits WHERE k='visit'
    UNION ALL SELECT id FROM travel_planner.trips WHERE k='trip'
    UNION ALL SELECT id FROM special_moments.secret_surprises WHERE k='surprise' AND state='revealed'
  ), readable AS MATERIALIZED (
    SELECT id FROM candidates WHERE app_internal.can_read_resource(h,id)
    UNION ALL SELECT id FROM app_internal.available_time_capsules(h) WHERE k='capsule' AND opened
  ), choices AS MATERIALIZED (
    SELECT bucket_list.board_source(h,k,id) v FROM readable
  )
  SELECT coalesce(jsonb_agg(v ORDER BY v->>'title',v->>'source') FILTER(WHERE v IS NOT NULL),'[]')
  FROM choices
$$;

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
      -- Omission preserves an opaque reference only for a metadata edit.
      -- A supplied UUID, activation or changed definition still needs read access.
      IF new_source IS NOT NULL AND (
        q ? 'sourceId' OR coalesce((q->>'activate')::boolean,false) OR
        (new_method,new_criteria,new_target,new_unit,new_metric,new_from,new_until,
          new_participant,new_confirmation_mode) IS DISTINCT FROM
        (old_goal.method,old_goal.criteria,old_goal.target,old_goal.unit,old_goal.metric,
          old_goal.from_date,old_goal.until_date,old_goal.participant,old_goal.confirmation_mode)
      ) THEN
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

-- A task edit replaces the entire assignee set. Use the recorded transition
-- to notify only new assignees, in the same transaction as the assignment.
CREATE FUNCTION bucket_list.sync_assignment_notices()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  task_key uuid := (NEW.details->>'taskId')::uuid;
BEGIN
  IF NEW.action <> 'task.create' THEN
    UPDATE account_platform.notifications n SET hidden_at=clock_timestamp(),dedup_key=NULL
      WHERE n.source_module='M06' AND n.source_id=NEW.item_id
        AND n.dedup_key LIKE 'm06:assignment:%'
        AND (NEW.action='trash' OR NOT EXISTS (
          SELECT FROM bucket_list.tasks t
          JOIN bucket_list.task_assignees a ON a.task_id=t.id
          WHERE t.goal_id=NEW.item_id AND a.account_id=n.recipient_id
            AND n.dedup_key='m06:assignment:'||t.id::text));
  END IF;
  IF NEW.action IN ('task.create','task.edit') THEN
    INSERT INTO account_platform.notifications(
      recipient_id,notification_type,source_module,source_id,title_key,link_href,dedup_key)
    SELECT a.account_id,'space','M06',r.id,'Bạn được giao công việc','/bucket-list',
      'm06:assignment:'||a.task_id::text
    FROM bucket_list.task_assignees a
    JOIN account_platform.resources r ON r.id=NEW.item_id AND r.module='M06' AND r.kind='goal'
    LEFT JOIN account_platform.notification_preferences pref ON pref.account_id=a.account_id
    LEFT JOIN account_platform.personal_preferences p ON p.user_id=a.account_id
    WHERE a.task_id=task_key AND a.account_id<>NEW.actor_id
      AND NOT coalesce((NEW.details#>'{old,assignees}') ? a.account_id::text,false)
      AND bucket_list.goal_person_allowed(r.id,r.owner_id,a.account_id)
      AND app_internal.resource_actor_can_read(a.account_id,r.id)
      AND pref.enabled IS NOT FALSE AND pref.type_preferences->'space' IS DISTINCT FROM 'false'::jsonb
      AND NOT (coalesce(pref.quiet_hours_enabled,false) AND app_internal.calendar_is_quiet(
        now(),coalesce(p.timezone,'Asia/Ho_Chi_Minh'),pref.quiet_start_minutes,pref.quiet_end_minutes))
    ON CONFLICT(recipient_id,dedup_key) WHERE dedup_key IS NOT NULL DO NOTHING;
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER bucket_assignment_notices AFTER INSERT ON bucket_list.history
  FOR EACH ROW WHEN (NEW.action IN ('task.create','task.edit','task.delete','milestone.delete','trash'))
  EXECUTE FUNCTION bucket_list.sync_assignment_notices();

-- A later grant must never resurrect a previous assignment notice.
CREATE FUNCTION bucket_list.hide_revoked_assignments()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  UPDATE account_platform.notifications SET hidden_at=clock_timestamp(),dedup_key=NULL
    WHERE source_module='M06' AND source_id=NEW.resource_id AND recipient_id=NEW.grantee_id
      AND dedup_key LIKE 'm06:assignment:%';
  RETURN NEW;
END $$;

CREATE TRIGGER bucket_assignment_revoke AFTER UPDATE OF revoked_at ON account_platform.resource_grants
  FOR EACH ROW WHEN (OLD.revoked_at IS NULL AND NEW.revoked_at IS NOT NULL)
  EXECUTE FUNCTION bucket_list.hide_revoked_assignments();

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA bucket_list FROM PUBLIC;
