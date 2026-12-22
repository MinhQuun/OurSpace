-- M05: soft-delete an Event through the shared 30-day Trash Center.
ALTER TABLE couple_calendar.event_revisions
  DROP CONSTRAINT event_revisions_action_check;
ALTER TABLE couple_calendar.event_revisions
  ADD CONSTRAINT event_revisions_action_check
  CHECK (action IN ('created','updated','cancelled','trashed','restored'));

CREATE TABLE couple_calendar.event_trash_recoveries (
  trash_item_id uuid PRIMARY KEY REFERENCES account_platform.trashed_items(id) ON DELETE RESTRICT,
  event_id uuid NOT NULL REFERENCES couple_calendar.events(id) ON DELETE RESTRICT,
  reminder_ids uuid[] NOT NULL DEFAULT '{}',
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE couple_calendar.event_trash_recoveries ENABLE ROW LEVEL SECURITY;
ALTER TABLE couple_calendar.event_trash_recoveries FORCE ROW LEVEL SECURITY;
REVOKE ALL ON couple_calendar.event_trash_recoveries FROM PUBLIC,ourspace_runtime;

CREATE OR REPLACE FUNCTION app_internal.record_calendar_event_revision()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid;
BEGIN
  IF current_setting('app.calendar_history_suppress',true)='on' THEN RETURN NEW; END IF;
  actor:=coalesce(nullif(current_setting('app.calendar_actor_id',true),'')::uuid,NEW.owner_id);
  INSERT INTO couple_calendar.event_revisions(event_id,revision,actor_id,action,snapshot)
  VALUES(NEW.id,NEW.version,actor,
    CASE WHEN TG_OP='UPDATE' AND NEW.status='cancelled' AND OLD.status IS DISTINCT FROM 'cancelled' THEN 'cancelled'
      WHEN TG_OP='INSERT' THEN 'created' ELSE 'updated' END,
    jsonb_build_object('title',NEW.title,'category',NEW.category,'description',NEW.description,
      'status',NEW.status,'isAllDay',NEW.is_all_day,'startDate',NEW.start_date,'endDate',NEW.end_date,
      'timeZone',NEW.time_zone,'startLocal',NEW.start_local,'startAt',NEW.start_at,
      'endLocal',NEW.end_local,'endAt',NEW.end_at));
  RETURN NEW;
END;
$fn$;

CREATE FUNCTION app_internal.trash_calendar_event(
  p_hash text,p_command uuid,p_event uuid,p_expected_version bigint,p_scope text,p_confirmed boolean
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  e couple_calendar.events%ROWTYPE;
  resource account_platform.resources%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  item uuid;
  fingerprint text;
  reminders uuid[];
BEGIN
  IF actor IS NULL OR p_command IS NULL OR p_event IS NULL OR p_expected_version<1
    OR p_scope NOT IN ('event','series') OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid calendar trash request' USING ERRCODE='22023';
  END IF;
  SELECT ev.* INTO e FROM couple_calendar.events ev
    JOIN account_platform.resources r ON r.id=ev.id
    WHERE ev.id=p_event FOR UPDATE OF ev,r;
  IF NOT FOUND OR e.owner_id<>actor THEN
    RAISE EXCEPTION 'calendar trash denied' USING ERRCODE='42501';
  END IF;
  SELECT r.* INTO resource FROM account_platform.resources r WHERE r.id=p_event FOR UPDATE;
  IF NOT FOUND OR resource.owner_id<>actor
    OR resource.module<>'M05' OR resource.kind<>'event' THEN
    RAISE EXCEPTION 'calendar trash denied' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_event,p_expected_version,p_scope,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.event.trash' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar trash command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF resource.deleted_at IS NOT NULL THEN
    RAISE EXCEPTION 'calendar Event already trashed' USING ERRCODE='40001';
  END IF;
  IF e.version<>p_expected_version THEN RAISE EXCEPTION 'calendar version conflict' USING ERRCODE='40001'; END IF;
  IF EXISTS(SELECT FROM couple_calendar.event_series s WHERE s.event_id=p_event)<>(p_scope='series') THEN
    RAISE EXCEPTION 'calendar trash scope mismatch' USING ERRCODE='22023';
  END IF;

  SELECT coalesce(array_agg(c.id),'{}'::uuid[]) INTO reminders
    FROM couple_calendar.event_reminder_configs c
    WHERE c.event_id=p_event AND c.enabled AND c.processed_at IS NULL;
  INSERT INTO account_platform.trashed_items(owner_id,space_id,source_module,source_type,source_id,title_key)
    SELECT actor,(SELECT g.space_id FROM account_platform.resource_grants g
      WHERE g.resource_id=p_event AND g.revoked_at IS NULL ORDER BY g.space_id LIMIT 1),
      'M05','event',p_event,e.title RETURNING id INTO item;
  INSERT INTO couple_calendar.event_trash_recoveries(trash_item_id,event_id,reminder_ids)
    VALUES(item,p_event,reminders);
  UPDATE account_platform.resources SET deleted_at=clock_timestamp(),version=version+1 WHERE id=p_event;
  PERFORM set_config('app.calendar_actor_id',actor::text,true);
  PERFORM set_config('app.calendar_history_suppress','on',true);
  UPDATE couple_calendar.events SET version=version+1,updated_at=clock_timestamp()
    WHERE id=p_event RETURNING version INTO e.version;
  INSERT INTO couple_calendar.event_revisions(event_id,revision,actor_id,action,snapshot)
    VALUES(p_event,e.version,actor,'trashed',jsonb_build_object(
      'title',e.title,'category',e.category,'description',e.description,'status',e.status,
      'isAllDay',e.is_all_day,'startDate',e.start_date,'endDate',e.end_date,
      'timeZone',e.time_zone,'startLocal',e.start_local,'startAt',e.start_at,
      'endLocal',e.end_local,'endAt',e.end_at,'scope',p_scope));
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.event.trash',fingerprint,item);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.event.trash',p_event);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',p_event,e.version,'calendar.event.trashed');
  RETURN item;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.trash_calendar_event(text,uuid,uuid,bigint,text,boolean) FROM PUBLIC;

CREATE FUNCTION app_internal.apply_calendar_trash_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  recovery couple_calendar.event_trash_recoveries%ROWTYPE;
  e couple_calendar.events%ROWTYPE;
  next_version bigint;
  command uuid:=gen_random_uuid();
BEGIN
  IF OLD.source_module<>'M05' OR OLD.source_type<>'event' OR OLD.state=NEW.state THEN RETURN NEW; END IF;
  IF OLD.state<>'trashed' OR NEW.state<>'restored' THEN
    RAISE EXCEPTION 'calendar Event is retained in Trash' USING ERRCODE='23505';
  END IF;
  IF OLD.expires_at<=clock_timestamp() THEN
    RAISE EXCEPTION 'calendar Event restore expired' USING ERRCODE='23505';
  END IF;
  SELECT * INTO recovery FROM couple_calendar.event_trash_recoveries r
    WHERE r.trash_item_id=OLD.id AND r.event_id=OLD.source_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'calendar restore unavailable' USING ERRCODE='23505'; END IF;
  SELECT ev.* INTO e FROM couple_calendar.events ev
    JOIN account_platform.resources r ON r.id=ev.id
    WHERE ev.id=OLD.source_id AND ev.owner_id=OLD.owner_id AND r.owner_id=OLD.owner_id
      AND r.module='M05' AND r.kind='event' AND r.deleted_at IS NOT NULL FOR UPDATE OF ev,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'calendar Event unavailable' USING ERRCODE='23505'; END IF;
  UPDATE account_platform.resources SET deleted_at=NULL,version=version+1 WHERE id=OLD.source_id;
  PERFORM set_config('app.calendar_actor_id',OLD.owner_id::text,true);
  PERFORM set_config('app.calendar_history_suppress','on',true);
  UPDATE couple_calendar.events SET version=version+1,updated_at=clock_timestamp()
    WHERE id=OLD.source_id RETURNING version INTO next_version;
  INSERT INTO couple_calendar.event_revisions(event_id,revision,actor_id,action,snapshot)
    VALUES(OLD.source_id,next_version,OLD.owner_id,'restored',jsonb_build_object(
      'title',e.title,'category',e.category,'description',e.description,'status',e.status,
      'isAllDay',e.is_all_day,'startDate',e.start_date,'endDate',e.end_date,
      'timeZone',e.time_zone,'startLocal',e.start_local,'startAt',e.start_at,
      'endLocal',e.end_local,'endAt',e.end_at));
  UPDATE couple_calendar.event_reminder_configs c SET
    enabled=(e.status IN ('tentative','confirmed') AND c.ends_at>clock_timestamp()
      AND c.starts_at-make_interval(mins=>c.offset_minutes)>clock_timestamp()
      AND (c.grant_id IS NULL OR EXISTS(SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id
        WHERE g.id=c.grant_id AND g.resource_id=OLD.source_id AND g.revoked_at IS NULL AND s.state='active'))),
    state=CASE WHEN e.status NOT IN ('tentative','confirmed') THEN 'cancelled'
      WHEN c.ends_at<=clock_timestamp() OR c.starts_at-make_interval(mins=>c.offset_minutes)<=clock_timestamp()
        THEN 'skipped'
      WHEN c.grant_id IS NOT NULL AND NOT EXISTS(SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id
        WHERE g.id=c.grant_id AND g.resource_id=OLD.source_id AND g.revoked_at IS NULL AND s.state='active')
        THEN 'cancelled'
      ELSE 'scheduled' END
    FROM unnest(recovery.reminder_ids) item(id)
    WHERE c.id=item.id AND c.event_id=OLD.source_id AND c.processed_at IS NULL;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(OLD.owner_id,command,'M05','calendar.event.restore',
      encode(sha256(convert_to(jsonb_build_array(OLD.id,'restored')::text,'UTF8')),'hex'),OLD.source_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),OLD.owner_id,command,'M05','calendar.event.restore',OLD.source_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),OLD.owner_id,command,'M05',OLD.source_id,next_version,'calendar.event.restored');
  RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.apply_calendar_trash_transition() FROM PUBLIC,ourspace_runtime;
CREATE TRIGGER trashed_items_apply_calendar_transition AFTER UPDATE OF state ON account_platform.trashed_items
  FOR EACH ROW WHEN (OLD.source_module='M05' AND OLD.source_type='event')
  EXECUTE FUNCTION app_internal.apply_calendar_trash_transition();

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.trash_calendar_event(text,uuid,uuid,bigint,text,boolean)
      TO ourspace_runtime;
  END IF;
END
$runtime$;
