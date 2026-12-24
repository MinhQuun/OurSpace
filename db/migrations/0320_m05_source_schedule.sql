-- M05 owns calendar time. A Date Plan or Activity can propose a change
-- through its existing link, without writing any source-owned fields.
ALTER TABLE couple_calendar.event_source_links
  ADD COLUMN pending_schedule jsonb,
  ADD COLUMN proposed_source_version bigint,
  ADD COLUMN confirmed_event_version bigint,
  ADD COLUMN confirmed_source_version bigint,
  ADD CONSTRAINT pending_calendar_time_shape CHECK (
    pending_schedule IS NULL OR
    (source_module IN ('M03','M04') AND scope='event' AND state='conflict'
      AND proposed_source_version IS NOT NULL AND jsonb_typeof(pending_schedule)='array'
      AND jsonb_array_length(pending_schedule)=10)
  );
UPDATE couple_calendar.event_source_links l
SET confirmed_event_version=e.version,confirmed_source_version=s.version
FROM couple_calendar.events e,account_platform.resources s
WHERE e.id=l.event_id AND s.id=l.source_resource_id;

CREATE FUNCTION app_internal.valid_calendar_schedule(p jsonb)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  all_day boolean;
  start_date date;
  end_date date;
  zone text;
  start_local timestamp without time zone;
  start_at timestamptz;
  start_offset integer;
  end_local timestamp without time zone;
  end_at timestamptz;
  end_offset integer;
BEGIN
  IF p IS NULL OR jsonb_typeof(p)<>'array' OR jsonb_array_length(p)<>10
    OR jsonb_typeof(p->0)<>'boolean' THEN RETURN false; END IF;
  BEGIN
    all_day:=(p->>0)::boolean;
    IF all_day THEN
      IF jsonb_typeof(p->1)<>'string' OR jsonb_typeof(p->2) NOT IN ('null','string')
        OR (p->3) IS DISTINCT FROM 'null'::jsonb OR (p->4) IS DISTINCT FROM 'null'::jsonb
        OR (p->5) IS DISTINCT FROM 'null'::jsonb OR (p->6) IS DISTINCT FROM 'null'::jsonb
        OR (p->7) IS DISTINCT FROM 'null'::jsonb OR (p->8) IS DISTINCT FROM 'null'::jsonb
        OR (p->9) IS DISTINCT FROM 'null'::jsonb THEN RETURN false; END IF;
      start_date:=(p->>1)::date;
      IF (p->>2) IS NOT NULL THEN end_date:=(p->>2)::date; END IF;
      RETURN end_date IS NULL OR end_date>=start_date;
    END IF;
    IF (p->2) IS DISTINCT FROM 'null'::jsonb OR jsonb_typeof(p->3)<>'string'
      OR jsonb_typeof(p->1)<>'string' OR jsonb_typeof(p->4)<>'string'
      OR jsonb_typeof(p->5)<>'string' OR jsonb_typeof(p->6) NOT IN ('number','string')
      OR jsonb_typeof(p->7) NOT IN ('null','string')
      OR jsonb_typeof(p->8) NOT IN ('null','string')
      OR jsonb_typeof(p->9) NOT IN ('null','number','string') THEN RETURN false; END IF;
    IF (p->>6) !~ '^-?[0-9]{1,4}$' OR ((p->>7) IS NOT NULL AND (p->>9) !~ '^-?[0-9]{1,4}$')
      OR ((p->>7) IS NULL) <> ((p->>8) IS NULL) OR ((p->>7) IS NULL) <> ((p->>9) IS NULL) THEN
      RETURN false;
    END IF;
    zone:=p->>3;
    IF NOT EXISTS (SELECT FROM pg_timezone_names WHERE name=zone) THEN RETURN false; END IF;
    start_date:=(p->>1)::date;
    start_local:=(p->>4)::timestamp without time zone;
    start_at:=(p->>5)::timestamptz;
    start_offset:=(p->>6)::integer;
    IF start_offset NOT BETWEEN -840 AND 840 OR start_date<>start_local::date
      OR start_at<>(start_local AT TIME ZONE 'UTC')-make_interval(mins=>start_offset)
      OR (start_at AT TIME ZONE zone)<>start_local THEN
      RETURN false;
    END IF;
    IF (p->>7) IS NOT NULL THEN
      end_local:=(p->>7)::timestamp without time zone;
      end_at:=(p->>8)::timestamptz;
      end_offset:=(p->>9)::integer;
      IF end_offset NOT BETWEEN -840 AND 840
        OR end_at<>(end_local AT TIME ZONE 'UTC')-make_interval(mins=>end_offset)
        OR (end_at AT TIME ZONE zone)<>end_local
        OR end_at<=start_at THEN RETURN false; END IF;
    END IF;
    RETURN true;
  EXCEPTION WHEN others THEN
    RETURN false;
  END;
END
$fn$;

CREATE FUNCTION app_internal.can_propose_calendar_source(p_hash text,p_event uuid,p_link uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT EXISTS (
    SELECT FROM couple_calendar.event_source_links l
    JOIN account_platform.resources s ON s.id=l.source_resource_id
    JOIN account_platform.resources e ON e.id=l.event_id
    WHERE l.event_id=p_event AND l.id=p_link AND e.module='M05' AND e.kind='event'
      AND l.state IN ('linked','pending_sync','conflict') AND l.scope='event'
      AND l.source_module IN ('M03','M04') AND s.module=l.source_module
      AND e.deleted_at IS NULL AND s.deleted_at IS NULL
      AND app_internal.can_read_resource(p_hash,e.id)
      AND app_internal.can_read_resource(p_hash,s.id)
      AND app_internal.calendar_space_writable(e.id)
      AND app_internal.calendar_space_writable(s.id)
      AND (s.owner_id=app_internal.session_actor(p_hash) OR EXISTS (
        SELECT FROM account_platform.resource_grants g WHERE g.resource_id=s.id
          AND g.grantee_id=app_internal.session_actor(p_hash) AND g.role='editor' AND g.revoked_at IS NULL))
  )
$fn$;

CREATE FUNCTION app_internal.can_resolve_calendar_source(p_hash text,p_event uuid,p_link uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT EXISTS (
    SELECT FROM couple_calendar.event_source_links l
    JOIN account_platform.resources s ON s.id=l.source_resource_id
    JOIN account_platform.resources e ON e.id=l.event_id
    WHERE l.event_id=p_event AND l.id=p_link AND e.module='M05' AND e.kind='event'
      AND l.state IN ('linked','pending_sync','conflict') AND l.scope='event'
      AND l.source_module IN ('M03','M04') AND s.module=l.source_module
      AND e.deleted_at IS NULL AND s.deleted_at IS NULL
      AND app_internal.can_manage_calendar_event(p_hash,e.id)
      AND app_internal.can_read_resource(p_hash,s.id)
      AND app_internal.calendar_space_writable(s.id)
  )
$fn$;

CREATE FUNCTION app_internal.drop_calendar_schedule_proposal()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  NEW.pending_schedule:=NULL;
  NEW.proposed_source_version:=NULL;
  RETURN NEW;
END
$fn$;
CREATE TRIGGER discard_proposal_on_unlink BEFORE UPDATE OF state ON couple_calendar.event_source_links
  FOR EACH ROW WHEN (NEW.state='unlinked') EXECUTE FUNCTION app_internal.drop_calendar_schedule_proposal();

CREATE OR REPLACE FUNCTION app_internal.link_calendar_source(
  p_hash text,p_command uuid,p_event uuid,p_source uuid,p_purpose text,p_scope text,
  p_occurrence date,p_event_version bigint,p_source_version bigint
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  e couple_calendar.events%ROWTYPE;
  er account_platform.resources%ROWTYPE;
  sr account_platform.resources%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  link_id uuid;
  fingerprint text;
BEGIN
  PERFORM app_internal.lock_calendar_write($1,$3,$4);
  IF actor IS NULL OR p_command IS NULL OR p_event IS NULL OR p_source IS NULL
    OR p_purpose<>'calendar' OR p_scope NOT IN ('event','series','occurrence')
    OR (p_scope='occurrence')<>(p_occurrence IS NOT NULL)
    OR p_event_version<1 OR p_source_version<1 THEN
    RAISE EXCEPTION 'invalid calendar source link' USING ERRCODE='22023';
  END IF;
  SELECT * INTO e FROM couple_calendar.events WHERE id=p_event FOR UPDATE;
  SELECT * INTO er FROM account_platform.resources WHERE id=p_event FOR UPDATE;
  SELECT * INTO sr FROM account_platform.resources WHERE id=p_source FOR UPDATE;
  IF e.id IS NULL OR er.id IS NULL OR er.module<>'M05' OR er.kind<>'event' OR er.deleted_at IS NOT NULL
    OR e.version<>p_event_version THEN
    RAISE EXCEPTION 'calendar source link conflict' USING ERRCODE='40001';
  END IF;
  IF NOT (e.owner_id=actor OR EXISTS(SELECT FROM account_platform.resource_grants g
      WHERE g.resource_id=p_event AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL))
    OR NOT app_internal.can_read_resource(p_hash,p_event) THEN
    RAISE EXCEPTION 'calendar source link denied' USING ERRCODE='42501';
  END IF;
  IF sr.id IS NULL OR NOT ((sr.module='M01' AND sr.kind='diary_entry')
      OR (sr.module='M03' AND sr.kind='date_plan') OR (sr.module='M04' AND sr.kind='activity'))
    OR sr.deleted_at IS NOT NULL OR sr.version<>p_source_version
    OR NOT (sr.owner_id=actor OR EXISTS(SELECT FROM account_platform.resource_grants g
      WHERE g.resource_id=p_source AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL))
    OR NOT app_internal.can_read_resource(p_hash,p_source)
    OR (sr.module='M01' AND NOT EXISTS(
      SELECT FROM app_internal.browse_diary(p_hash,jsonb_build_object(
        'entryId',p_source,'status','active')) AS visible(entry)
      WHERE visible.entry->>'id'=p_source::text)) THEN
    RAISE EXCEPTION 'calendar source link denied' USING ERRCODE='42501';
  END IF;
  IF p_scope IN ('series','occurrence') AND NOT EXISTS(
    SELECT FROM couple_calendar.event_series s WHERE s.event_id=p_event) THEN
    RAISE EXCEPTION 'calendar source recurrence scope mismatch' USING ERRCODE='22023';
  END IF;
  IF p_scope='occurrence' AND (p_occurrence<e.start_date OR EXISTS(
    SELECT FROM couple_calendar.event_series s WHERE s.event_id=p_event
      AND s.recurrence_rule ? 'endDate'
      AND p_occurrence>(s.recurrence_rule->>'endDate')::date)) THEN
    RAISE EXCEPTION 'calendar occurrence unavailable' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_event,p_source,p_purpose,p_scope,p_occurrence,p_event_version,p_source_version)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.source.link' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar source link command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT id INTO link_id FROM couple_calendar.event_source_links
    WHERE source_resource_id=p_source AND purpose=p_purpose AND state IN ('linked','pending_sync','conflict');
  IF link_id IS NOT NULL THEN RAISE EXCEPTION 'calendar source already linked' USING ERRCODE='40001'; END IF;
  INSERT INTO couple_calendar.event_source_links(event_id,source_resource_id,source_module,purpose,scope,
    occurrence_key,created_by,updated_by,confirmed_event_version,confirmed_source_version)
    VALUES(p_event,p_source,sr.module,p_purpose,p_scope,p_occurrence,actor,actor,e.version,sr.version)
    RETURNING id INTO link_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.source.link',fingerprint,link_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.source.link',p_event);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',link_id,1,'calendar.source.linked');
  RETURN link_id;
END
$fn$;

CREATE OR REPLACE FUNCTION app_internal.calendar_source_review(p_hash text,p_event uuid,p_link uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT jsonb_build_object(
    'state',l.state,
    'linkVersion',l.version,
    'eventVersion',e.version,
    'sourceVersion',s.version,
    'lastConfirmedEventVersion',l.confirmed_event_version,
    'lastConfirmedSourceVersion',l.confirmed_source_version,
    'proposal',CASE WHEN l.state='conflict' AND l.pending_schedule IS NOT NULL
      AND l.proposed_source_version=s.version THEN l.pending_schedule END,
    'proposalStale',l.pending_schedule IS NOT NULL AND l.proposed_source_version IS DISTINCT FROM s.version,
    'canResolve',app_internal.can_resolve_calendar_source(p_hash,p_event,p_link)
      AND e.status IN ('tentative','confirmed')
      AND NOT EXISTS (SELECT FROM couple_calendar.event_series WHERE event_id=e.id)
      AND l.state IN ('conflict','pending_sync'),
    'canPropose',app_internal.can_propose_calendar_source(p_hash,p_event,p_link)
      AND e.status IN ('tentative','confirmed')
      AND NOT EXISTS (SELECT FROM couple_calendar.event_series WHERE event_id=e.id)
  )
  FROM couple_calendar.event_source_links l
  JOIN account_platform.resources s ON s.id=l.source_resource_id AND s.deleted_at IS NULL
  JOIN couple_calendar.events e ON e.id=l.event_id
  JOIN account_platform.resources er ON er.id=e.id AND er.deleted_at IS NULL
  WHERE l.event_id=p_event AND l.id=p_link AND l.scope='event'
    AND l.state IN ('linked','pending_sync','conflict')
    AND l.source_module IN ('M03','M04') AND l.source_module=s.module
    AND app_internal.can_read_resource(p_hash,e.id)
    AND app_internal.can_read_resource(p_hash,l.source_resource_id)
$fn$;

CREATE OR REPLACE FUNCTION app_internal.sync_calendar_source_time(
  p_hash text,p_command uuid,p_event uuid,p_link uuid,p_event_version bigint,
  p_link_version bigint,p_source_version bigint,p_action text,p_schedule jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  e couple_calendar.events%ROWTYPE;
  l couple_calendar.event_source_links%ROWTYPE;
  source_version bigint;
  prior app_internal.command_receipts%ROWTYPE;
  digest text;
  outcome text;
  next_state text;
  next_version bigint;
  next_event_version bigint;
  stored_type text;
  timing jsonb:=p_schedule;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501'; END IF;
  IF p_command IS NULL OR p_event IS NULL OR p_link IS NULL
     OR coalesce(p_event_version,0)<1 OR coalesce(p_link_version,0)<1 OR coalesce(p_source_version,0)<1
     OR coalesce(p_action,'') NOT IN ('propose','apply','keep','confirm')
     OR (p_action='propose')<>(p_schedule IS NOT NULL)
     OR (p_schedule IS NOT NULL AND NOT app_internal.valid_calendar_schedule(p_schedule)) THEN
    RAISE EXCEPTION 'invalid linked time' USING ERRCODE='22023';
  END IF;
  PERFORM app_internal.lock_calendar_write(p_hash,p_event,(SELECT source_resource_id
    FROM couple_calendar.event_source_links WHERE id=p_link AND event_id=p_event));
  SELECT * INTO e FROM couple_calendar.events WHERE id=p_event FOR UPDATE;
  PERFORM FROM account_platform.resources WHERE id=p_event FOR UPDATE;
  SELECT * INTO l FROM couple_calendar.event_source_links
    WHERE id=p_link AND event_id=p_event FOR UPDATE;
  IF NOT FOUND OR l.state NOT IN ('linked','pending_sync','conflict') THEN
    RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501';
  END IF;
  SELECT version INTO source_version FROM account_platform.resources
    WHERE id=l.source_resource_id AND deleted_at IS NULL FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash,l.source_resource_id) THEN
    RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501';
  END IF;
  IF p_action IN ('propose','confirm') THEN
    IF NOT app_internal.can_propose_calendar_source(p_hash,p_event,p_link) THEN
      RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501';
    END IF;
  ELSIF NOT app_internal.can_resolve_calendar_source(p_hash,p_event,p_link) THEN
    RAISE EXCEPTION 'calendar denied' USING ERRCODE='42501';
  END IF;
  IF e.status NOT IN ('tentative','confirmed')
    OR EXISTS (SELECT FROM couple_calendar.event_series WHERE event_id=p_event) THEN
    RAISE EXCEPTION 'calendar source schedule unavailable' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  digest:=encode(sha256(convert_to(jsonb_build_array(p_event,p_link,p_event_version,p_link_version,
    p_source_version,p_action,p_schedule)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.source.schedule' OR prior.request_hash<>digest THEN
      RAISE EXCEPTION 'linked time replay mismatch' USING ERRCODE='40001';
    END IF;
    SELECT event_type,source_revision INTO STRICT stored_type,next_version FROM app_internal.outbox
      WHERE actor_id=actor AND command_id=p_command AND source_module='M05' AND source_id=p_link;
    outcome:=split_part(stored_type,'.',4);
    next_state:=CASE outcome WHEN 'conflict' THEN 'conflict' ELSE 'linked' END;
    SELECT version INTO next_event_version FROM couple_calendar.events WHERE id=p_event;
    RETURN jsonb_build_object('state',next_state,'outcome',outcome,'version',next_version,
      'eventVersion',next_event_version);
  END IF;
  IF l.version<>p_link_version OR source_version<>p_source_version
    OR l.source_module NOT IN ('M03','M04') OR l.scope<>'event' THEN
    RAISE EXCEPTION 'linked source changed' USING ERRCODE='40001';
  END IF;
  IF p_action='propose' THEN
    next_event_version:=e.version;
    IF l.state='linked' AND l.confirmed_event_version=e.version AND p_event_version=e.version
      AND app_internal.can_manage_calendar_event(p_hash,p_event) THEN
      PERFORM set_config('app.calendar_skip_source_sync',p_link::text,true);
      next_event_version:=app_internal.edit_calendar_event(p_hash,gen_random_uuid(),p_event,e.version,
        e.title,e.category,e.description,(timing->>0)::boolean,(timing->>1)::date,(timing->>2)::date,
        timing->>3,(timing->>4)::timestamp without time zone,(timing->>5)::timestamptz,(timing->>6)::smallint,
        (timing->>7)::timestamp without time zone,(timing->>8)::timestamptz,(timing->>9)::smallint,'{}'::jsonb);
      PERFORM set_config('app.calendar_skip_source_sync','',true);
      outcome:='applied';
      next_state:='linked';
      UPDATE couple_calendar.event_source_links SET state='linked',pending_schedule=NULL,
        proposed_source_version=NULL,confirmed_event_version=next_event_version,
        confirmed_source_version=source_version,version=version+1,updated_by=actor,
        updated_at=clock_timestamp()
        WHERE id=p_link RETURNING version INTO next_version;
    ELSE
      outcome:='conflict';
      next_state:='conflict';
      UPDATE couple_calendar.event_source_links SET state='conflict',pending_schedule=p_schedule,
        proposed_source_version=source_version,version=version+1,updated_by=actor,
        updated_at=clock_timestamp()
        WHERE id=p_link RETURNING version INTO next_version;
    END IF;
  ELSIF p_action='apply' THEN
    IF l.state<>'conflict' OR l.pending_schedule IS NULL
      OR l.proposed_source_version IS DISTINCT FROM source_version OR e.version<>p_event_version THEN
      RAISE EXCEPTION 'linked source changed' USING ERRCODE='40001';
    END IF;
    timing:=l.pending_schedule;
    PERFORM set_config('app.calendar_skip_source_sync',p_link::text,true);
    next_event_version:=app_internal.edit_calendar_event(p_hash,gen_random_uuid(),p_event,e.version,
      e.title,e.category,e.description,(timing->>0)::boolean,(timing->>1)::date,(timing->>2)::date,
      timing->>3,(timing->>4)::timestamp without time zone,(timing->>5)::timestamptz,(timing->>6)::smallint,
      (timing->>7)::timestamp without time zone,(timing->>8)::timestamptz,(timing->>9)::smallint,'{}'::jsonb);
    PERFORM set_config('app.calendar_skip_source_sync','',true);
    outcome:='applied';
    next_state:='linked';
    UPDATE couple_calendar.event_source_links SET state='linked',pending_schedule=NULL,
      proposed_source_version=NULL,confirmed_event_version=next_event_version,
      confirmed_source_version=source_version,version=version+1,updated_by=actor,
      updated_at=clock_timestamp()
      WHERE id=p_link RETURNING version INTO next_version;
  ELSIF p_action='keep' THEN
    IF l.state NOT IN ('conflict','pending_sync') OR e.version<>p_event_version THEN
      RAISE EXCEPTION 'linked source changed' USING ERRCODE='40001';
    END IF;
    outcome:='kept';
    next_state:='linked';
    next_event_version:=e.version;
    UPDATE couple_calendar.event_source_links SET state='linked',pending_schedule=NULL,
      proposed_source_version=NULL,confirmed_event_version=e.version,
      confirmed_source_version=source_version,version=version+1,updated_by=actor,
      updated_at=clock_timestamp()
      WHERE id=p_link RETURNING version INTO next_version;
  ELSE
    IF l.state<>'pending_sync' OR e.version<>p_event_version THEN
      RAISE EXCEPTION 'linked source changed' USING ERRCODE='40001';
    END IF;
    outcome:='confirmed';
    next_state:='linked';
    next_event_version:=e.version;
    UPDATE couple_calendar.event_source_links SET state='linked',pending_schedule=NULL,
      proposed_source_version=NULL,confirmed_event_version=e.version,
      confirmed_source_version=source_version,version=version+1,updated_by=actor,
      updated_at=clock_timestamp()
      WHERE id=p_link RETURNING version INTO next_version;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.source.schedule',digest,p_link);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.source.schedule.'||outcome,p_event);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',p_link,next_version,'calendar.source.schedule.'||outcome);
  RETURN jsonb_build_object('state',next_state,'outcome',outcome,'version',next_version,
    'eventVersion',next_event_version);
END
$fn$;

CREATE FUNCTION app_internal.mark_calendar_source_pending()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  guard text:=coalesce(current_setting('app.calendar_skip_source_sync',true),'');
  actor uuid:=nullif(current_setting('app.calendar_actor_id',true),'')::uuid;
  link record;
  next_version bigint;
  pending_command uuid;
BEGIN
  IF actor IS NULL THEN RETURN NEW; END IF;
  FOR link IN SELECT l.id FROM couple_calendar.event_source_links l
    WHERE l.event_id=NEW.id AND l.source_module IN ('M03','M04')
      AND l.scope='event' AND l.state IN ('linked','pending_sync')
      AND l.id::text<>guard
    ORDER BY l.id FOR UPDATE
  LOOP
    UPDATE couple_calendar.event_source_links SET state='pending_sync',pending_schedule=NULL,
      proposed_source_version=NULL,version=version+1,updated_by=actor,updated_at=clock_timestamp()
      WHERE id=link.id RETURNING version INTO next_version;
    pending_command:=gen_random_uuid();
    INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
      VALUES(actor,pending_command,'M05','calendar.source.pending',
        encode(sha256(convert_to(jsonb_build_array(link.id,NEW.id,NEW.version,next_version)::text,'UTF8')),'hex'),
        link.id);
    INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
      VALUES(gen_random_uuid(),actor,pending_command,'M05','calendar.source.schedule.pending',NEW.id);
    INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
      VALUES(gen_random_uuid(),actor,pending_command,'M05',link.id,next_version,
        'calendar.source.schedule.pending');
  END LOOP;
  RETURN NEW;
END
$fn$;
CREATE TRIGGER calendar_event_timing_pending
  AFTER UPDATE OF is_all_day,start_date,end_date,time_zone,start_local,start_at,
    start_offset_minutes,end_local,end_at,end_offset_minutes
  ON couple_calendar.events FOR EACH ROW
  WHEN (OLD.is_all_day IS DISTINCT FROM NEW.is_all_day
    OR OLD.start_date IS DISTINCT FROM NEW.start_date
    OR OLD.end_date IS DISTINCT FROM NEW.end_date
    OR OLD.time_zone IS DISTINCT FROM NEW.time_zone
    OR OLD.start_local IS DISTINCT FROM NEW.start_local
    OR OLD.start_at IS DISTINCT FROM NEW.start_at
    OR OLD.start_offset_minutes IS DISTINCT FROM NEW.start_offset_minutes
    OR OLD.end_local IS DISTINCT FROM NEW.end_local
    OR OLD.end_at IS DISTINCT FROM NEW.end_at
    OR OLD.end_offset_minutes IS DISTINCT FROM NEW.end_offset_minutes)
  EXECUTE FUNCTION app_internal.mark_calendar_source_pending();

CREATE OR REPLACE FUNCTION app_internal.calendar_event_history(p_hash text,p_event uuid)
RETURNS TABLE(kind text,revision bigint,actor_role text,action text,occurred_at timestamptz,
  changed_fields text[],scope text,occurrence_date date)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  owner_id uuid;
BEGIN
  SELECT e.owner_id INTO owner_id FROM couple_calendar.events e
    WHERE e.id=p_event AND app_internal.can_read_resource(p_hash,e.id);
  IF actor IS NULL OR owner_id IS NULL THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;

  RETURN QUERY
  WITH normalized AS (
    SELECT v.*,
      CASE WHEN v.snapshot ? 'location' THEN v.snapshot
        ELSE v.snapshot || jsonb_build_object('location',coalesce(previous.location_value,'null'::jsonb)) END AS current_snapshot
    FROM couple_calendar.event_revisions v
    LEFT JOIN LATERAL (
      SELECT prior.snapshot->'location' AS location_value
      FROM couple_calendar.event_revisions prior
      WHERE prior.event_id=v.event_id AND prior.revision<v.revision AND prior.snapshot ? 'location'
      ORDER BY prior.revision DESC LIMIT 1
    ) previous ON true
    WHERE v.event_id=p_event
  ), versions AS (
    SELECT v.*,lag(v.current_snapshot) OVER (ORDER BY v.revision) AS previous
    FROM normalized v
  ), feed AS (
    SELECT 'event'::text AS kind,v.revision,v.actor_id,v.action,v.occurred_at,
      ARRAY(
        SELECT field FROM unnest(ARRAY['title','description','category','location','status',
          'isAllDay','startDate','endDate','timeZone','startLocal','endLocal','startAt','endAt']) field
        WHERE v.action='updated' AND v.previous IS NOT NULL
          AND v.current_snapshot->field IS DISTINCT FROM v.previous->field
      ) AS changed_fields,NULL::text AS scope,NULL::date AS occurrence_date
    FROM versions v
    UNION ALL
    SELECT 'event'::text,NULL::bigint,a.actor_id,'created'::text,c.committed_at,ARRAY[]::text[],
      NULL::text,NULL::date
    FROM app_internal.audit_events a
    JOIN app_internal.command_receipts c ON c.actor_id=a.actor_id AND c.command_id=a.command_id
    WHERE a.resource_id=p_event AND a.module='M05' AND a.action='calendar.event.register'
      AND NOT EXISTS (
        SELECT FROM couple_calendar.event_revisions v
        WHERE v.event_id=p_event AND v.action='created'
      )
    UNION ALL
    SELECT CASE WHEN a.module='M10' THEN 'permission'
        WHEN a.action LIKE 'calendar.source.%' THEN 'source'
        WHEN a.action LIKE 'calendar.event.%' THEN 'series' ELSE 'attendance' END,
      o.source_revision,a.actor_id,
      CASE WHEN h.cancelled THEN 'calendar.series.cancelled'
           WHEN h.cancelled=false THEN 'calendar.series.moved' ELSE a.action END,
      a.recorded_at,ARRAY[]::text[],
      coalesce(h.scope,edit.scope,link.scope),coalesce(h.original_date,edit.original_date,link.occurrence_key)
    FROM app_internal.audit_events a
    JOIN app_internal.command_receipts c ON c.actor_id=a.actor_id AND c.command_id=a.command_id
    LEFT JOIN app_internal.outbox o ON o.actor_id=a.actor_id AND o.command_id=a.command_id
      AND o.source_module=a.module
    LEFT JOIN couple_calendar.occurrence_history h ON h.actor_id=a.actor_id AND h.command_id=a.command_id
    LEFT JOIN couple_calendar.event_occurrence_edits edit ON edit.series_event_id=p_event
      AND edit.created_by=a.actor_id AND edit.command_id=a.command_id
    LEFT JOIN couple_calendar.event_source_links link ON link.id=c.result_ref AND link.event_id=p_event
    WHERE a.resource_id=p_event AND a.module IN ('M05','M10') AND (
      (a.module='M10' AND a.action IN ('permission.grant','permission.revoke'))
      OR (a.module='M05' AND a.action IN ('calendar.participant.invited','calendar.attendance.responded',
        'calendar.event.exception','calendar.event.occurrence_edit','calendar.event.occurrence_scope'))
      OR (a.module='M05' AND a.action IN ('calendar.source.link','calendar.source.unlink',
        'calendar.source.schedule.applied','calendar.source.schedule.conflict',
        'calendar.source.schedule.kept','calendar.source.schedule.confirmed',
        'calendar.source.schedule.pending')
        AND link.source_module IN ('M03','M04')
        AND app_internal.can_read_resource(p_hash,link.source_resource_id))
    )
  )
  SELECT f.kind,f.revision,CASE WHEN f.actor_id=actor THEN 'self' WHEN f.actor_id=owner_id THEN 'owner'
      ELSE 'partner' END,f.action,f.occurred_at,f.changed_fields,f.scope,f.occurrence_date
  FROM feed f ORDER BY f.occurred_at DESC,f.kind,f.revision DESC;
END
$fn$;

REVOKE ALL ON FUNCTION app_internal.valid_calendar_schedule(jsonb),
  app_internal.can_propose_calendar_source(text,uuid,uuid),
  app_internal.can_resolve_calendar_source(text,uuid,uuid),
  app_internal.drop_calendar_schedule_proposal(),
  app_internal.mark_calendar_source_pending() FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.calendar_source_review(text,uuid,uuid),
  app_internal.sync_calendar_source_time(text,uuid,uuid,uuid,bigint,bigint,bigint,text,jsonb) FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.calendar_source_review(text,uuid,uuid),
      app_internal.sync_calendar_source_time(text,uuid,uuid,uuid,bigint,bigint,bigint,text,jsonb) TO ourspace_runtime;
  END IF;
END
$grant$;
