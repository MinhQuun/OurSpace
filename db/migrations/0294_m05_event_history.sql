-- M05: authorized, append-only event history.
CREATE OR REPLACE FUNCTION app_internal.record_calendar_event_revision()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid;
BEGIN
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

CREATE FUNCTION app_internal.list_calendar_event_revisions(p_session_hash text,p_event uuid)
RETURNS TABLE(revision bigint,actor_id uuid,action text,snapshot jsonb,occurred_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF app_internal.session_actor(p_session_hash) IS NULL OR p_event IS NULL
    OR NOT app_internal.can_read_resource(p_session_hash,p_event) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
  RETURN QUERY SELECT h.revision,h.actor_id,h.action,h.snapshot,h.occurred_at
    FROM couple_calendar.event_revisions h
    WHERE h.event_id=p_event
    ORDER BY h.revision DESC;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.list_calendar_event_revisions(text,uuid) FROM PUBLIC;
