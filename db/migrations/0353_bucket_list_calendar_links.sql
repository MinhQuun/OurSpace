-- M06 D17 / M05 D19. Deadlines belong to M06. Events, revisions and
-- notifications belong to M05. No reminder payload is copied to M06.
CREATE TABLE bucket_list.calendar_links (
  goal_id uuid NOT NULL REFERENCES bucket_list.goals(id) ON DELETE CASCADE,
  milestone_id uuid REFERENCES bucket_list.milestones(id) ON DELETE CASCADE,
  slot uuid GENERATED ALWAYS AS (coalesce(milestone_id,goal_id)) STORED,
  event_id uuid NOT NULL UNIQUE,
  event_version bigint NOT NULL,
  pending boolean NOT NULL DEFAULT false,
  PRIMARY KEY(goal_id,slot)
);
ALTER TABLE bucket_list.calendar_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE bucket_list.calendar_links FORCE ROW LEVEL SECURITY;
REVOKE ALL ON bucket_list.calendar_links FROM PUBLIC;

CREATE FUNCTION bucket_list.calendar_date(goal_key uuid,milestone_key uuid)
RETURNS date LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT CASE WHEN milestone_key IS NULL THEN (SELECT deadline_date FROM bucket_list.goals WHERE id=goal_key)
    ELSE (SELECT due_date FROM bucket_list.milestones WHERE id=milestone_key AND goal_id=goal_key) END
$$;

CREATE FUNCTION bucket_list.calendar_projection(h text,goal_key uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT coalesce(jsonb_object_agg(c.slot,CASE
    WHEN e.id IS NULL THEN jsonb_build_object('state','unavailable')
    ELSE jsonb_build_object('id',e.id,'version',e.version,'date',e.start_date,
      'state',CASE
        WHEN e.status IN ('completed','cancelled') OR NOT e.is_all_day OR e.end_date IS NOT NULL
          OR EXISTS(SELECT FROM couple_calendar.event_series WHERE event_id=e.id) THEN 'locked'
        WHEN c.pending THEN 'pending'
        WHEN e.start_date IS DISTINCT FROM bucket_list.calendar_date(goal_key,c.milestone_id)
          THEN 'conflict'
        ELSE 'synced' END) END),'{}'::jsonb)
  FROM bucket_list.calendar_links c
  JOIN account_platform.resources r ON r.id=c.goal_id
  LEFT JOIN couple_calendar.events e ON e.id=c.event_id AND app_internal.can_read_resource(h,e.id)
  WHERE c.goal_id=goal_key AND app_internal.can_read_resource(h,goal_key)
    AND (e.id IS NOT NULL OR r.owner_id=app_internal.session_actor(h))
$$;

-- A failed push preserves the new Goal deadline. Only the owner can
-- explicitly resolve conflicting dates, using the revision shown to them.
CREATE FUNCTION bucket_list.push_calendar_date(h text,goal_key uuid,milestone_key uuid,expected bigint)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  link bucket_list.calendar_links;
  e couple_calendar.events;
  due date := bucket_list.calendar_date(goal_key,milestone_key);
  revision bigint;
BEGIN
  SELECT * INTO link FROM bucket_list.calendar_links
    WHERE goal_id=goal_key AND slot=coalesce(milestone_key,goal_key) FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid link' USING ERRCODE='22023'; END IF;
  UPDATE bucket_list.calendar_links SET pending=true WHERE event_id=link.event_id;
  IF due IS NULL THEN RETURN; END IF;
  BEGIN
    SELECT * INTO e FROM couple_calendar.events WHERE id=link.event_id FOR UPDATE;
    IF NOT FOUND OR e.owner_id<>app_internal.session_actor(h)
      OR NOT app_internal.can_read_resource(h,e.id)
      OR e.version<>coalesce(expected,link.event_version)
      OR (link.pending AND expected IS NULL)
      OR NOT e.is_all_day OR e.end_date IS NOT NULL
      OR e.status NOT IN ('tentative','confirmed')
      OR EXISTS(SELECT FROM couple_calendar.event_series WHERE event_id=e.id)
      OR EXISTS(SELECT FROM account_platform.resource_grants rg
        JOIN account_platform.couple_spaces s ON s.id=rg.space_id
        WHERE rg.resource_id=e.id AND rg.revoked_at IS NULL AND s.state<>'active')
      THEN RETURN; END IF;
    revision := e.version;
    IF e.start_date<>due THEN
      revision := app_internal.edit_calendar_event(h,gen_random_uuid(),e.id,e.version,
        e.title,e.category,e.description,true,due,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{}'::jsonb);
    END IF;
    UPDATE bucket_list.calendar_links SET event_version=revision,pending=false WHERE event_id=e.id;
  EXCEPTION WHEN data_exception OR insufficient_privilege OR lock_not_available OR serialization_failure THEN
    RETURN;
  END;
END $$;

ALTER FUNCTION bucket_list.change_item(text,uuid,jsonb) RENAME TO change_without_calendar;
CREATE FUNCTION bucket_list.change_item(h text,actor uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text:=q->>'op';
  goal_key uuid:=(q->>'id')::uuid;
  milestone_key uuid;
  r account_platform.resources;
  due date;
  event uuid;
BEGIN
  IF op IN ('milestone.edit','calendar.add','calendar.unlink','calendar.retry') THEN
    milestone_key:=(q->>'milestone')::uuid;
  END IF;
  IF op NOT LIKE 'calendar.%' THEN
    IF op IN ('goal.edit','goal.reopen','milestone.edit') THEN
      r:=bucket_list.require_item_access(h,goal_key,'edit',(q->>'version')::bigint);
      due:=bucket_list.calendar_date(goal_key,milestone_key);
    END IF;
    goal_key:=bucket_list.change_without_calendar(h,actor,q);
    IF op IN ('goal.edit','goal.reopen','milestone.edit')
      AND due IS DISTINCT FROM bucket_list.calendar_date(goal_key,milestone_key)
      AND EXISTS(SELECT FROM bucket_list.calendar_links WHERE goal_id=goal_key AND slot=coalesce(milestone_key,goal_key))
    THEN
      PERFORM bucket_list.push_calendar_date(h,goal_key,milestone_key,NULL);
    END IF;
    RETURN goal_key;
  END IF;

  r:=bucket_list.require_item_access(h,goal_key,'owner');
  IF r.kind<>'goal' OR EXISTS(SELECT FROM bucket_list.items WHERE id=goal_key AND is_archived)
    OR (milestone_key IS NOT NULL AND NOT EXISTS(SELECT FROM bucket_list.milestones WHERE id=milestone_key AND goal_id=goal_key))
    THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF r.version IS DISTINCT FROM (q->>'version')::bigint THEN
    RAISE EXCEPTION 'conflict' USING ERRCODE='40001';
  END IF;
  due:=bucket_list.calendar_date(goal_key,milestone_key);
  IF op='calendar.add' AND due IS NOT NULL THEN
    IF EXISTS(SELECT FROM bucket_list.calendar_links WHERE goal_id=goal_key AND slot=coalesce(milestone_key,goal_key))
      THEN RAISE EXCEPTION 'calendar conflict: already linked' USING ERRCODE='40001'; END IF;
    event:=app_internal.register_calendar_event(h,gen_random_uuid(),
      CASE WHEN milestone_key IS NULL THEN 'Hạn mục tiêu' ELSE 'Mốc mục tiêu' END,
      'personal',NULL,'confirmed',true,due,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
    INSERT INTO bucket_list.calendar_links(goal_id,milestone_id,event_id,event_version)
      VALUES(goal_key,milestone_key,event,1);
  ELSIF op='calendar.unlink' THEN
    DELETE FROM bucket_list.calendar_links WHERE goal_id=goal_key AND slot=coalesce(milestone_key,goal_key);
    IF NOT FOUND THEN RAISE EXCEPTION 'invalid link' USING ERRCODE='22023'; END IF;
  ELSIF op='calendar.retry' AND due IS NOT NULL AND q->>'eventVersion' IS NOT NULL THEN
    PERFORM bucket_list.push_calendar_date(h,goal_key,milestone_key,(q->>'eventVersion')::bigint);
    IF EXISTS(SELECT FROM bucket_list.calendar_links WHERE goal_id=goal_key AND slot=coalesce(milestone_key,goal_key) AND pending)
      THEN RAISE EXCEPTION 'calendar conflict' USING ERRCODE='40001'; END IF;
  ELSE RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
  END IF;
  UPDATE account_platform.resources SET version=version+1 WHERE id=goal_key;
  UPDATE bucket_list.items SET updated_at=clock_timestamp() WHERE id=goal_key;
  INSERT INTO bucket_list.history(item_id,actor_id,action,details)
    VALUES(goal_key,actor,op,jsonb_build_object('milestone',milestone_key));
  RETURN goal_key;
END $$;

ALTER FUNCTION bucket_list.project_item(text,jsonb) RENAME TO project_without_calendar;
CREATE FUNCTION bucket_list.project_item(h text,entry jsonb)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT bucket_list.project_without_calendar(h,entry) || CASE
    WHEN entry->>'kind'='goal' AND NOT(entry ? 'deleted')
    THEN jsonb_build_object('calendar',bucket_list.calendar_projection(h,(entry->>'id')::uuid))
    ELSE '{}'::jsonb END
$$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA bucket_list FROM PUBLIC;
