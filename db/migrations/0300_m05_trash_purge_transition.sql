-- M05 Events must participate in the shared M10 manual and expired Trash purge.
CREATE OR REPLACE FUNCTION app_internal.apply_calendar_trash_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  recovery couple_calendar.event_trash_recoveries%ROWTYPE;
  e couple_calendar.events%ROWTYPE;
  next_version bigint;
  command uuid:=gen_random_uuid();
BEGIN
  IF OLD.source_module<>'M05' OR OLD.source_type<>'event' OR OLD.state=NEW.state THEN RETURN NEW; END IF;
  IF OLD.state='trashed' AND NEW.state='purged' THEN
    -- M10 has already verified the actor for manual purge or the expiry boundary for batch purge.
    -- The Event Resource remains soft-deleted; source records are independent and never cascaded.
    RETURN NEW;
  END IF;
  IF OLD.state<>'trashed' OR NEW.state<>'restored' THEN
    RAISE EXCEPTION 'invalid calendar Event Trash transition' USING ERRCODE='23505';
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
