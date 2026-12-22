-- M05: versioned cancellation with a durable, access-filtered revision trail.
CREATE TABLE couple_calendar.event_revisions (
  event_id uuid NOT NULL REFERENCES couple_calendar.events(id) ON DELETE RESTRICT,
  revision bigint NOT NULL,
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  action text NOT NULL CHECK (action IN ('created','updated','cancelled','restored')),
  snapshot jsonb NOT NULL,
  occurred_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(event_id,revision)
);
ALTER TABLE couple_calendar.event_revisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE couple_calendar.event_revisions FORCE ROW LEVEL SECURITY;
REVOKE ALL ON couple_calendar.event_revisions FROM PUBLIC;

CREATE FUNCTION app_internal.record_calendar_event_revision()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid;
BEGIN
  actor:=coalesce(nullif(current_setting('app.calendar_actor_id',true),'')::uuid,NEW.owner_id);
  INSERT INTO couple_calendar.event_revisions(event_id,revision,actor_id,action,snapshot)
  VALUES(NEW.id,NEW.version,actor,
    CASE WHEN NEW.status='cancelled' AND OLD.status IS DISTINCT FROM 'cancelled' THEN 'cancelled'
      WHEN TG_OP='INSERT' THEN 'created' ELSE 'updated' END,
    jsonb_build_object('title',NEW.title,'category',NEW.category,'description',NEW.description,
      'status',NEW.status,'isAllDay',NEW.is_all_day,'startDate',NEW.start_date,'endDate',NEW.end_date,
      'timeZone',NEW.time_zone,'startLocal',NEW.start_local,'startAt',NEW.start_at,
      'endLocal',NEW.end_local,'endAt',NEW.end_at));
  RETURN NEW;
END;
$fn$;
CREATE TRIGGER calendar_event_revision_insert AFTER INSERT ON couple_calendar.events
FOR EACH ROW EXECUTE FUNCTION app_internal.record_calendar_event_revision();
CREATE TRIGGER calendar_event_revision_update AFTER UPDATE OF version,status,title,description,start_date,end_date,
  start_local,start_at,end_local,end_at,time_zone,is_all_day,category ON couple_calendar.events
FOR EACH ROW WHEN (NEW.version IS DISTINCT FROM OLD.version)
EXECUTE FUNCTION app_internal.record_calendar_event_revision();
REVOKE ALL ON FUNCTION app_internal.record_calendar_event_revision() FROM PUBLIC;

CREATE FUNCTION app_internal.cancel_calendar_event(
  p_hash text,p_command uuid,p_event uuid,p_expected_version bigint,p_scope text,p_confirmed boolean
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid:=app_internal.session_actor(p_hash); e couple_calendar.events%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE; fingerprint text;
BEGIN
  IF actor IS NULL OR p_command IS NULL OR p_event IS NULL OR p_expected_version<1
    OR p_scope<>'event' OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid calendar cancellation' USING ERRCODE='22023';
  END IF;
  SELECT * INTO e FROM couple_calendar.events WHERE id=p_event FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash,p_event) OR NOT (
    e.owner_id=actor OR EXISTS(SELECT FROM account_platform.resource_grants g
      WHERE g.resource_id=p_event AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL)
  ) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_event,p_expected_version,p_scope,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.event.cancel' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar command conflict' USING ERRCODE='40001';
    END IF;
    RETURN e.version;
  END IF;
  IF e.version<>p_expected_version OR e.status='cancelled' THEN
    RAISE EXCEPTION 'calendar version conflict' USING ERRCODE='40001';
  END IF;
  IF p_scope='series' AND NOT EXISTS(SELECT FROM couple_calendar.event_series WHERE event_id=p_event) THEN
    RAISE EXCEPTION 'series unavailable' USING ERRCODE='22023';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.event.cancel',fingerprint,p_event);
  PERFORM set_config('app.calendar_actor_id',actor::text,true);
  UPDATE couple_calendar.events SET status='cancelled',version=version+1,updated_at=clock_timestamp()
    WHERE id=p_event RETURNING version INTO e.version;
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.event.cancel',p_event);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',p_event,e.version,'calendar.event.cancelled');
  RETURN e.version;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.cancel_calendar_event(text,uuid,uuid,bigint,text,boolean) FROM PUBLIC;
