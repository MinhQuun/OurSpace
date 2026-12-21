-- CC-11. A config is attached to the original occurrence, even when it moves.
CREATE TABLE couple_calendar.event_reminder_configs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id uuid NOT NULL REFERENCES couple_calendar.events(id) ON DELETE RESTRICT,
  recipient_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  grant_id uuid REFERENCES account_platform.resource_grants(id) ON DELETE RESTRICT,
  occurrence_date date NOT NULL,
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL CHECK (ends_at>starts_at),
  offset_minutes integer NOT NULL CHECK (offset_minutes BETWEEN 0 AND 525600),
  enabled boolean NOT NULL,
  state text NOT NULL CHECK (state IN ('scheduled','deferred','processed','cancelled','skipped')),
  processed_at timestamptz,
  UNIQUE(event_id,recipient_id,occurrence_date,offset_minutes),
  CHECK ((processed_at IS NOT NULL)=(state='processed'))
);
ALTER TABLE couple_calendar.event_reminder_configs ENABLE ROW LEVEL SECURITY;
ALTER TABLE couple_calendar.event_reminder_configs FORCE ROW LEVEL SECURITY;
REVOKE ALL ON couple_calendar.event_reminder_configs FROM PUBLIC;
CREATE INDEX m05_reminders_by_recipient ON couple_calendar.event_reminder_configs(recipient_id,starts_at)
  WHERE state IN ('scheduled','deferred');

CREATE FUNCTION app_internal.read_calendar_reminders(p_hash text,p_event uuid,p_day date)
RETURNS TABLE(offset_minutes integer,enabled boolean,state text,due_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT c.offset_minutes,c.enabled,c.state,c.starts_at-make_interval(mins=>c.offset_minutes)
  FROM couple_calendar.event_reminder_configs c
  WHERE c.event_id=p_event AND c.recipient_id=app_internal.session_actor(p_hash)
    AND c.occurrence_date=p_day AND app_internal.can_read_resource(p_hash,c.event_id)
    AND (c.grant_id IS NULL OR EXISTS (SELECT FROM account_platform.resource_grants g
      WHERE g.id=c.grant_id AND g.revoked_at IS NULL))
  ORDER BY c.offset_minutes
$fn$;

CREATE FUNCTION app_internal.configure_calendar_reminders(
  p_hash text,p_command uuid,p_event uuid,p_day date,p_version bigint,p_series_version bigint,
  p_start timestamptz,p_end timestamptz,p_offsets integer[],p_enabled boolean
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  e couple_calendar.events%ROWTYPE;
  series couple_calendar.event_series%ROWTYPE;
  binding uuid;
  effective_day date;
  zone text;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  IF actor IS NULL OR p_command IS NULL OR p_day IS NULL OR p_enabled IS NULL
    OR p_offsets IS NULL OR cardinality(p_offsets)>8 OR (p_enabled AND cardinality(p_offsets)=0)
    OR EXISTS (SELECT FROM unnest(p_offsets) val WHERE val IS NULL OR val NOT BETWEEN 0 AND 525600) THEN
    RAISE EXCEPTION 'invalid reminder' USING ERRCODE='22023';
  END IF;
  SELECT * INTO e FROM couple_calendar.events WHERE id=p_event FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash,p_event)
    OR e.status IN ('cancelled','completed') THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
  IF e.owner_id<>actor THEN
    SELECT g.id INTO binding FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_event AND g.grantee_id=actor AND g.revoked_at IS NULL AND s.state='active'
      FOR SHARE OF g,s;
    IF binding IS NULL THEN RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501'; END IF;
  END IF;
  SELECT * INTO series FROM couple_calendar.event_series WHERE event_id=p_event FOR SHARE;
  IF e.version IS DISTINCT FROM p_version OR series.version IS DISTINCT FROM p_series_version THEN
    RAISE EXCEPTION 'calendar changed' USING ERRCODE='40001';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_event,p_day,p_offsets,p_enabled,binding)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.reminder.configure' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'reminder command conflict' USING ERRCODE='40001';
    END IF;
    RETURN;
  END IF;
  IF series.event_id IS NULL THEN
    IF p_day<>e.start_date THEN RAISE EXCEPTION 'invalid date' USING ERRCODE='22023'; END IF;
    p_start:=e.start_at;
    p_end:=e.end_at;
  END IF;
  SELECT CASE WHEN x.is_cancelled THEN NULL ELSE coalesce(x.override_start_date,p_day) END INTO effective_day
    FROM couple_calendar.event_occurrence_exceptions x WHERE x.series_event_id=p_event AND x.original_date=p_day;
  IF NOT FOUND THEN effective_day:=p_day; END IF;
  IF effective_day IS NULL OR p_day<e.start_date OR p_day>(series.recurrence_rule->>'endDate')::date THEN
    RAISE EXCEPTION 'invalid occurrence' USING ERRCODE='22023';
  END IF;
  IF e.is_all_day THEN
    SELECT timezone INTO zone FROM account_platform.personal_preferences WHERE user_id=actor;
    zone:=coalesce(zone,'Asia/Ho_Chi_Minh');
    p_start:=effective_day::timestamp AT TIME ZONE zone;
    p_end:=(effective_day+coalesce(e.end_date-e.start_date,0)+1)::timestamp AT TIME ZONE zone;
  END IF;
  IF p_start IS NULL OR p_end IS NULL OR p_start>=p_end OR (p_enabled AND p_end<=now()) THEN
    RAISE EXCEPTION 'invalid reminder time' USING ERRCODE='22023';
  END IF;
  UPDATE couple_calendar.event_reminder_configs SET enabled=false,
    state=CASE WHEN state='processed' THEN state ELSE 'cancelled' END
    WHERE event_id=p_event AND recipient_id=actor AND occurrence_date=p_day;
  INSERT INTO couple_calendar.event_reminder_configs AS c
    (event_id,recipient_id,grant_id,occurrence_date,starts_at,ends_at,offset_minutes,enabled,state)
    SELECT DISTINCT p_event,actor,binding,p_day,p_start,p_end,val,p_enabled,
      CASE WHEN p_enabled THEN 'scheduled' ELSE 'cancelled' END FROM unnest(p_offsets) val
    ON CONFLICT(event_id,recipient_id,occurrence_date,offset_minutes) DO UPDATE
      SET enabled=excluded.enabled,starts_at=excluded.starts_at,ends_at=excluded.ends_at,grant_id=binding,
          state=CASE WHEN c.processed_at IS NULL THEN excluded.state ELSE 'processed' END;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.reminder.configure',fingerprint,p_event);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.reminder.configure',p_event);
END;
$fn$;

-- Revoke, disconnect, deletion and moves invalidate old work even if access
-- is later granted again. Keep processed identities to prevent replay.
CREATE FUNCTION app_internal.invalidate_calendar_reminders()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  target uuid;
  who uuid;
  lower_day date;
  upper_day date;
  space_key uuid;
BEGIN
  CASE TG_TABLE_NAME
    WHEN 'resource_grants' THEN target:=NEW.resource_id; who:=NEW.grantee_id;
    WHEN 'couple_spaces' THEN space_key:=NEW.id;
    WHEN 'resources' THEN target:=NEW.id;
    WHEN 'events' THEN target:=NEW.id;
    WHEN 'event_occurrence_exceptions' THEN
      target:=NEW.series_event_id; lower_day:=NEW.original_date; upper_day:=lower_day;
    WHEN 'event_series' THEN
      target:=NEW.event_id;
      IF NEW.recurrence_rule-'endDate'-'count'=OLD.recurrence_rule-'endDate'-'count' THEN
        lower_day:=(NEW.recurrence_rule->>'endDate')::date+1;
      END IF;
    WHEN 'event_occurrence_edits' THEN
      target:=NEW.series_event_id;
      IF NEW.scope<>'entire_series' THEN lower_day:=NEW.original_date; END IF;
      IF NEW.scope='this_occurrence' THEN upper_day:=lower_day; END IF;
  END CASE;
  WITH affected AS (
    UPDATE couple_calendar.event_reminder_configs c SET enabled=false,
      state=CASE WHEN c.state='processed' THEN c.state ELSE 'cancelled' END
      WHERE (c.event_id=target OR c.grant_id IN (SELECT g.id FROM account_platform.resource_grants g WHERE g.space_id=space_key))
        AND (who IS NULL OR c.recipient_id=who)
        AND (lower_day IS NULL OR c.occurrence_date>=lower_day)
        AND (upper_day IS NULL OR c.occurrence_date<=upper_day)
      RETURNING c.id,c.recipient_id
  )
  UPDATE account_platform.notifications n SET hidden_at=now()
    FROM affected a WHERE n.recipient_id=a.recipient_id AND n.dedup_key='m05:'||a.id::text AND n.hidden_at IS NULL;
  RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.invalidate_calendar_reminders() FROM PUBLIC;
CREATE TRIGGER fence_event_reminder AFTER UPDATE ON couple_calendar.events FOR EACH ROW
  WHEN (NEW.status IN ('cancelled','completed') OR NEW.start_at IS DISTINCT FROM OLD.start_at
    OR NEW.start_date<>OLD.start_date OR NEW.end_at IS DISTINCT FROM OLD.end_at OR NEW.end_date IS DISTINCT FROM OLD.end_date)
  EXECUTE FUNCTION app_internal.invalidate_calendar_reminders();
CREATE TRIGGER fence_reminder_exception AFTER INSERT OR UPDATE ON couple_calendar.event_occurrence_exceptions
  FOR EACH ROW EXECUTE FUNCTION app_internal.invalidate_calendar_reminders();
CREATE TRIGGER fence_reminder_edit AFTER INSERT ON couple_calendar.event_occurrence_edits
  FOR EACH ROW WHEN (NEW.changes->>'status' IN ('cancelled','completed') OR NEW.changes ? 'timing')
  EXECUTE FUNCTION app_internal.invalidate_calendar_reminders();
CREATE TRIGGER fence_reminder_rule AFTER UPDATE OF recurrence_rule ON couple_calendar.event_series
  FOR EACH ROW WHEN (NEW.recurrence_rule<>OLD.recurrence_rule) EXECUTE FUNCTION app_internal.invalidate_calendar_reminders();
CREATE TRIGGER fence_reminder_grant AFTER UPDATE OF revoked_at ON account_platform.resource_grants
  FOR EACH ROW WHEN (NEW.revoked_at IS NOT NULL) EXECUTE FUNCTION app_internal.invalidate_calendar_reminders();
CREATE TRIGGER fence_reminder_space AFTER UPDATE OF state ON account_platform.couple_spaces
  FOR EACH ROW WHEN (NEW.state<>'active') EXECUTE FUNCTION app_internal.invalidate_calendar_reminders();
CREATE TRIGGER fence_reminder_resource AFTER UPDATE OF deleted_at,access_mode ON account_platform.resources
  FOR EACH ROW WHEN (NEW.module='M05' AND (NEW.deleted_at IS NOT NULL OR NEW.access_mode<>'standard'))
  EXECUTE FUNCTION app_internal.invalidate_calendar_reminders();

CREATE FUNCTION app_internal.calendar_is_quiet(p_instant timestamptz,p_zone text,p_from integer,p_until integer)
RETURNS boolean LANGUAGE sql STABLE STRICT SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT CASE WHEN p_from>p_until THEN m>=p_from OR m<p_until ELSE m>=p_from AND m<p_until END
    FROM (SELECT floor(extract(epoch FROM (p_instant AT TIME ZONE p_zone)::time)/60)::integer AS m) local_clock
$fn$;
REVOKE ALL ON FUNCTION app_internal.calendar_is_quiet(timestamptz,text,integer,integer) FROM PUBLIC;

CREATE FUNCTION app_internal.process_due_calendar_reminders(p_hash text)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  pref account_platform.notification_preferences%ROWTYPE;
  zone text;
  quiet boolean;
  item record;
  created integer:=0;
BEGIN
  IF actor IS NULL THEN RETURN 0; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('calendar.reminders:'||actor::text,0));
  SELECT * INTO pref FROM account_platform.notification_preferences WHERE account_id=actor;
  SELECT timezone INTO zone FROM account_platform.personal_preferences WHERE user_id=actor;
  zone:=coalesce(zone,'Asia/Ho_Chi_Minh');
  quiet:=pref.quiet_hours_enabled AND app_internal.calendar_is_quiet(now(),zone,pref.quiet_start_minutes,pref.quiet_end_minutes);
  FOR item IN
    SELECT c.*,e.status FROM couple_calendar.event_reminder_configs c
    JOIN couple_calendar.events e ON e.id=c.event_id
    WHERE c.recipient_id=actor AND c.enabled AND c.state IN ('scheduled','deferred')
      AND c.starts_at-make_interval(mins=>c.offset_minutes)<=now()
    ORDER BY c.starts_at,c.offset_minutes DESC FOR UPDATE OF c
  LOOP
    IF item.status IN ('cancelled','completed') OR NOT app_internal.can_read_resource(p_hash,item.event_id)
      OR (item.grant_id IS NOT NULL AND NOT EXISTS (SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id WHERE g.id=item.grant_id
          AND g.revoked_at IS NULL AND s.state='active')) THEN
      UPDATE couple_calendar.event_reminder_configs SET state='cancelled',enabled=false WHERE id=item.id;
    ELSIF item.ends_at<=now() OR (item.starts_at<=now() AND item.offset_minutes>0)
      OR pref.enabled IS FALSE OR pref.type_preferences->'calendar_reminder'='false'::jsonb
      OR (pref.quiet_hours_enabled AND pref.type_preferences->'calendar_defer' IS DISTINCT FROM 'true'::jsonb
          AND app_internal.calendar_is_quiet(item.starts_at-make_interval(mins=>item.offset_minutes),
            zone,pref.quiet_start_minutes,pref.quiet_end_minutes))
      OR EXISTS (SELECT FROM couple_calendar.event_reminder_configs newer
        WHERE newer.event_id=item.event_id AND newer.recipient_id=actor AND newer.occurrence_date=item.occurrence_date
          AND newer.enabled AND newer.offset_minutes<item.offset_minutes
          AND newer.starts_at-make_interval(mins=>newer.offset_minutes)<=now()) THEN
      UPDATE couple_calendar.event_reminder_configs SET state='skipped' WHERE id=item.id;
    ELSIF quiet THEN
      UPDATE couple_calendar.event_reminder_configs SET state=CASE
        WHEN pref.type_preferences->'calendar_defer'='true'::jsonb THEN 'deferred' ELSE 'skipped' END WHERE id=item.id;
    ELSE
      -- Never copy an Event or linked source preview into the notification.
      INSERT INTO account_platform.notifications(recipient_id,notification_type,source_module,source_id,
        title_key,body_key,link_href,dedup_key,expires_at)
      VALUES(actor,'calendar_reminder','M05',item.event_id,'calendar.reminder.title',
        'calendar.reminder.body','/calendar/events/'||item.event_id::text,'m05:'||item.id::text,
        CASE WHEN item.offset_minutes=0 THEN item.ends_at ELSE item.starts_at END)
      ON CONFLICT(recipient_id,dedup_key) WHERE dedup_key IS NOT NULL DO NOTHING;
      IF FOUND THEN created:=created+1; END IF;
      UPDATE couple_calendar.event_reminder_configs SET state='processed',processed_at=now() WHERE id=item.id;
    END IF;
  END LOOP;
  RETURN created;
END;
$fn$;

CREATE FUNCTION app_internal.calendar_reminder_target(p_hash text,p_event uuid,p_date date)
RETURNS TABLE(version bigint,day_key text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT s.version,coalesce(x.override_start_date,p_date)::text FROM couple_calendar.event_series s
  LEFT JOIN couple_calendar.event_occurrence_exceptions x ON x.series_event_id=s.event_id AND x.original_date=p_date
  WHERE s.event_id=p_event AND app_internal.can_read_resource(p_hash,p_event)
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_calendar_reminders(text,uuid,date),
    app_internal.configure_calendar_reminders(text,uuid,uuid,date,bigint,bigint,timestamptz,timestamptz,integer[],boolean),
    app_internal.process_due_calendar_reminders(text),
    app_internal.calendar_reminder_target(text,uuid,date) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.read_calendar_reminders(text,uuid,date),
    app_internal.configure_calendar_reminders(text,uuid,uuid,date,bigint,bigint,timestamptz,timestamptz,integer[],boolean),
    app_internal.process_due_calendar_reminders(text),
    app_internal.calendar_reminder_target(text,uuid,date) TO ourspace_runtime;
  END IF;
END;
$runtime$;
