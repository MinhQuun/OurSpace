-- D07 / FP-07 lifecycle and DEC-05. M03 owns plan status and explicit cancel
-- intent; M05 keeps Event content, cancellation and source-link state.
ALTER TABLE food_places.date_plans
  ADD COLUMN last_transition jsonb NOT NULL DEFAULT '{}'::jsonb
  CHECK (jsonb_typeof(last_transition)='object');

CREATE FUNCTION food_places.detach_plan_link(h text, actor uuid, cmd uuid, p_link uuid)
RETURNS text LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE l couple_calendar.event_source_links%ROWTYPE;
  inner_cmd uuid;
BEGIN
  SELECT * INTO l FROM couple_calendar.event_source_links WHERE id=p_link FOR UPDATE;
  IF NOT FOUND OR l.state NOT IN ('linked','pending_sync','conflict') THEN
    RETURN 'none';
  END IF;
  IF app_internal.can_unlink_event_source(h,l.event_id,l.id) THEN
    inner_cmd:=md5(cmd::text||':unlink:'||l.id::text)::uuid;
    PERFORM app_internal.unlink_calendar_source(h,inner_cmd,l.event_id,l.id,l.version);
    RETURN 'unlinked';
  END IF;
  -- The actor may edit the source without access to the linked Event. Keep
  -- the Event untouched and detach only at the source.
  UPDATE couple_calendar.event_source_links
    SET state='unavailable',pending_schedule=NULL,proposed_source_version=NULL,
      version=version+1,updated_at=clock_timestamp(),updated_by=actor
    WHERE id=l.id;
  RETURN 'unavailable';
END $$;

CREATE FUNCTION food_places.cancel_linked_event(h text, cmd uuid, p_event uuid)
RETURNS text LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE e couple_calendar.events%ROWTYPE;
  er account_platform.resources%ROWTYPE;
  inner_cmd uuid;
BEGIN
  SELECT * INTO e FROM couple_calendar.events WHERE id=p_event FOR UPDATE;
  SELECT * INTO er FROM account_platform.resources WHERE id=p_event FOR UPDATE;
  IF e.id IS NULL OR er.id IS NULL OR er.deleted_at IS NOT NULL THEN
    RETURN 'unavailable';
  END IF;
  IF NOT app_internal.can_read_resource(h,p_event) THEN
    RETURN 'unavailable';
  END IF;
  IF e.status='cancelled' THEN
    RETURN 'already_cancelled';
  END IF;
  IF e.status='completed' THEN
    RETURN 'not_active';
  END IF;
  IF NOT app_internal.can_manage_calendar_event(h,p_event) THEN
    RETURN 'denied';
  END IF;
  inner_cmd:=md5(cmd::text||':cancel-event')::uuid;
  BEGIN
    PERFORM app_internal.cancel_calendar_event(h,inner_cmd,p_event,e.version,'event',true);
    RETURN 'cancelled';
  EXCEPTION WHEN others THEN
    IF SQLSTATE NOT IN ('42501','40001','22023') THEN RAISE; END IF;
    RETURN CASE SQLSTATE WHEN '42501' THEN 'denied'
      WHEN '40001' THEN 'conflict' ELSE 'unavailable' END;
  END;
END $$;

CREATE FUNCTION food_places.lifecycle_plan(h text, actor uuid, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE op text:=q->>'op'; target uuid:=(q->>'id')::uuid;
  rev bigint:=coalesce((q->>'version')::bigint,0);
  plan_row food_places.date_plans%ROWTYPE;
  l couple_calendar.event_source_links%ROWTYPE;
  choice text:=q->>'choice';
  event_outcome text:='none'; link_outcome text:='none';
  transition jsonb;
BEGIN
  PERFORM food_places.require_access(h,target,'date_plan','edit',rev);
  SELECT * INTO plan_row FROM food_places.date_plans WHERE id=target FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  SELECT lnk.* INTO l FROM couple_calendar.event_source_links lnk
    WHERE lnk.source_resource_id=target AND lnk.purpose='calendar' AND lnk.scope='event'
      AND lnk.state IN ('linked','pending_sync','conflict')
    ORDER BY lnk.created_at DESC LIMIT 1 FOR UPDATE;

  IF op='plan.postpone' THEN
    IF plan_row.status NOT IN ('idea','scheduled','postponed') THEN
      RAISE EXCEPTION 'plan unavailable' USING ERRCODE='22023';
    END IF;
    IF l.id IS NOT NULL THEN
      event_outcome:=CASE WHEN app_internal.can_read_resource(h,l.event_id)
        THEN 'kept' ELSE 'unavailable' END;
    END IF;
    transition:=jsonb_build_object('action','postpone','eventOutcome',event_outcome,
      'at',clock_timestamp());
    UPDATE food_places.date_plans SET status='postponed',
      status_changed_at=CASE WHEN status<>'postponed' THEN clock_timestamp() ELSE status_changed_at END,
      updated_at=clock_timestamp(),last_transition=transition WHERE id=target;
    UPDATE account_platform.resources SET version=version+1 WHERE id=target;
    RETURN target;
  END IF;

  IF op='plan.complete' THEN
    IF plan_row.status<>'scheduled' THEN
      RAISE EXCEPTION 'plan unavailable' USING ERRCODE='22023';
    END IF;
    IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023';
    END IF;
    event_outcome:=CASE WHEN l.id IS NULL THEN 'none'
      WHEN app_internal.can_read_resource(h,l.event_id) THEN 'kept' ELSE 'unavailable' END;
    transition:=jsonb_build_object('action','complete','eventOutcome',event_outcome,
      'visitCreated',false,'reviewCreated',false,'at',clock_timestamp());
    UPDATE food_places.date_plans SET status='completed',status_changed_at=clock_timestamp(),
      updated_at=clock_timestamp(),last_transition=transition WHERE id=target;
    UPDATE account_platform.resources SET version=version+1 WHERE id=target;
    RETURN target;
  END IF;

  IF op='plan.cancel' THEN
    IF plan_row.status NOT IN ('idea','scheduled','postponed') THEN
      RAISE EXCEPTION 'plan unavailable' USING ERRCODE='22023';
    END IF;
    IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023';
    END IF;
    IF l.id IS NOT NULL AND coalesce(choice,'')='' THEN
      RAISE EXCEPTION 'explicit choice required' USING ERRCODE='22023';
    END IF;
    choice:=coalesce(nullif(choice,''),'cancel_source_keep_event');
    IF choice NOT IN ('cancel_source_keep_event','cancel_source_cancel_event',
        'keep_source_cancel_event') THEN
      RAISE EXCEPTION 'invalid cancellation choice' USING ERRCODE='22023';
    END IF;

    IF choice='keep_source_cancel_event' THEN
      IF l.id IS NULL THEN
        RAISE EXCEPTION 'calendar unavailable' USING ERRCODE='42501';
      END IF;
      event_outcome:=food_places.cancel_linked_event(h,cmd,l.event_id);
      IF event_outcome NOT IN ('cancelled','already_cancelled') THEN
        IF event_outcome='denied' THEN
          RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501';
        ELSIF event_outcome='conflict' THEN
          RAISE EXCEPTION 'calendar conflict' USING ERRCODE='40001';
        ELSE
          RAISE EXCEPTION 'calendar unavailable' USING ERRCODE='22023';
        END IF;
      END IF;
      link_outcome:=food_places.detach_plan_link(h,actor,cmd,l.id);
      transition:=jsonb_build_object('action','cancel-event','choice',choice,
        'eventOutcome',event_outcome,'linkOutcome',link_outcome,'at',clock_timestamp());
      UPDATE food_places.date_plans SET updated_at=clock_timestamp(),
        last_transition=transition WHERE id=target;
      UPDATE account_platform.resources SET version=version+1 WHERE id=target;
      RETURN target;
    END IF;

    IF l.id IS NOT NULL THEN
      IF choice='cancel_source_keep_event' THEN
        event_outcome:=CASE WHEN app_internal.can_read_resource(h,l.event_id)
          THEN 'kept' ELSE 'unavailable' END;
      ELSE
        event_outcome:=food_places.cancel_linked_event(h,cmd,l.event_id);
      END IF;
      link_outcome:=food_places.detach_plan_link(h,actor,cmd,l.id);
    END IF;
    transition:=jsonb_build_object('action','cancel','choice',choice,
      'eventOutcome',event_outcome,'linkOutcome',link_outcome,
      'visitCreated',false,'reviewCreated',false,'at',clock_timestamp());
    UPDATE food_places.date_plans SET status='cancelled',status_changed_at=clock_timestamp(),
      updated_at=clock_timestamp(),last_transition=transition WHERE id=target;
    UPDATE account_platform.resources SET version=version+1 WHERE id=target;
    RETURN target;
  END IF;

  RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
END $$;

CREATE OR REPLACE FUNCTION food_places.plan_card(h text, p food_places.date_plans)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT food_places.access_info(h,p.id) || jsonb_build_object(
    'name',p.name,'status',p.status,'notes',p.notes,
    'budget',p.estimated_budget,'created',p.created_at,'updated',p.updated_at,
    'statusChangedAt',p.status_changed_at,'lastTransition',p.last_transition,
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
          'review',app_internal.calendar_source_review(h,e.id,l.id),
          'canCancel',app_internal.can_manage_calendar_event(h,e.id)
            AND e.status IN ('tentative','confirmed')
            AND NOT EXISTS (SELECT FROM couple_calendar.event_series s WHERE s.event_id=e.id))
        ELSE jsonb_build_object('unavailable',true) END
      FROM couple_calendar.event_source_links l
      JOIN couple_calendar.events e ON e.id=l.event_id
      WHERE l.source_resource_id=p.id AND l.purpose='calendar' AND l.scope='event'
        AND l.state IN ('linked','pending_sync','conflict')
      ORDER BY l.created_at DESC LIMIT 1))
$$;

CREATE OR REPLACE FUNCTION food_places.change_plan(h text, actor uuid, cmd uuid, q jsonb)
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
  IF op IN ('plan.postpone','plan.complete','plan.cancel') THEN
    RETURN food_places.lifecycle_plan(h,actor,cmd,q);
  END IF;
  RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA food_places FROM PUBLIC;
