-- Date-only reminders are evaluated in the Anniversary's reference zone.
CREATE TABLE couple_calendar.anniversary_reminders (
  anniversary_id uuid NOT NULL REFERENCES couple_calendar.anniversaries(id),
  recipient_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  grant_id uuid REFERENCES account_platform.resource_grants(id),
  days_before integer[] NOT NULL,
  revision bigint NOT NULL DEFAULT 1,
  PRIMARY KEY(recipient_id,anniversary_id),
  CHECK (days_before <@ ARRAY[0,1,7] AND cardinality(days_before)<=3)
);
ALTER TABLE couple_calendar.anniversary_reminders ENABLE ROW LEVEL SECURITY;
ALTER TABLE couple_calendar.anniversary_reminders FORCE ROW LEVEL SECURITY;
REVOKE ALL ON couple_calendar.anniversary_reminders FROM PUBLIC;

CREATE FUNCTION app_internal.my_anniversary_reminders(p_hash text)
RETURNS TABLE(anniversary_id uuid,days_before integer[],revision bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT c.anniversary_id,c.days_before,c.revision
  FROM couple_calendar.anniversary_reminders c
  WHERE c.recipient_id=app_internal.session_actor(p_hash)
    AND app_internal.can_read_resource(p_hash,c.anniversary_id)
    AND (c.grant_id IS NULL OR EXISTS (
      SELECT FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
      WHERE g.id=c.grant_id AND g.revoked_at IS NULL))
$$;

CREATE FUNCTION app_internal.set_anniversary_reminders(
  p_hash text,p_command uuid,p_id uuid,p_revision bigint,p_days integer[]
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(p_hash); creator uuid; bound_grant uuid;
  prior app_internal.command_receipts%ROWTYPE; fingerprint text; space_key uuid;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  IF p_command IS NULL OR p_revision IS NULL OR p_revision<0 OR p_days IS NULL
    OR NOT p_days <@ ARRAY[0,1,7] OR cardinality(p_days)<>(SELECT count(DISTINCT d) FROM unnest(p_days) d)
    THEN RAISE EXCEPTION 'invalid offsets' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('calendar.reminders:'||actor::text,0));
  SELECT owner_id INTO creator FROM couple_calendar.anniversaries WHERE id=p_id;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash,p_id) THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  IF creator<>actor THEN
    SELECT g.id,g.space_id INTO bound_grant,space_key FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
      WHERE g.resource_id=p_id AND g.grantee_id=actor AND g.revoked_at IS NULL
        AND g.role IN ('viewer','editor');
    IF NOT FOUND OR app_internal.lock_active_space_write(p_hash,space_key) IS DISTINCT FROM actor
      THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  ELSE
    PERFORM 1 FROM account_platform.accounts WHERE id=actor AND state='active' FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id=actor AND token_hash=p_hash
      AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  END IF;
  -- Match revoke_resource_grant lock order before checking the live binding.
  PERFORM 1 FROM account_platform.resources WHERE id=p_id AND deleted_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  IF bound_grant IS NOT NULL THEN
    PERFORM 1 FROM account_platform.resource_grants WHERE id=bound_grant AND revoked_at IS NULL FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  END IF;
  IF app_internal.session_actor(p_hash) IS DISTINCT FROM actor OR NOT app_internal.can_read_resource(p_hash,p_id)
    THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,p_revision,p_days,bound_grant)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.action<>'anniversary.reminders' OR prior.module<>'M05' OR prior.request_hash<>fingerprint
      THEN RAISE EXCEPTION 'conflict' USING ERRCODE='40001'; END IF;
    RETURN true;
  END IF;
  IF p_revision<>coalesce((SELECT revision FROM couple_calendar.anniversary_reminders
      WHERE recipient_id=actor AND anniversary_id=p_id),0)
    THEN RAISE EXCEPTION 'conflict' USING ERRCODE='40001'; END IF;
  INSERT INTO couple_calendar.anniversary_reminders(anniversary_id,recipient_id,grant_id,days_before)
    VALUES(p_id,actor,bound_grant,p_days)
    ON CONFLICT(recipient_id,anniversary_id) DO UPDATE SET days_before=p_days,grant_id=bound_grant,revision=p_revision+1;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','anniversary.reminders',fingerprint,p_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','anniversary.reminders',p_id);
  RETURN true;
END
$$;

CREATE FUNCTION app_internal.anniversary_matches(original date,yearly boolean,policy text,target date)
RETURNS boolean LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog,pg_temp AS $$
  SELECT target=original OR (yearly AND target>original AND
    target=(original+make_interval(years=>extract(year FROM target)::int-extract(year FROM original)::int))::date
      + CASE WHEN policy='mar_1' AND to_char(original,'MMDD')='0229'
        AND extract(day FROM make_date(extract(year FROM target)::int,3,1)-1)=28 THEN 1 ELSE 0 END)
$$;

-- Never restore a revoked account's settings or old alerts on a later grant.
CREATE FUNCTION app_internal.fence_anniversary_reminders()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE revoked uuid; frozen uuid; removed uuid;
BEGIN
  CASE TG_TABLE_NAME
    WHEN 'resource_grants' THEN revoked:=NEW.id;
    WHEN 'couple_spaces' THEN frozen:=NEW.id;
    WHEN 'resources' THEN removed:=NEW.id;
  END CASE;
  WITH affected AS (
    DELETE FROM couple_calendar.anniversary_reminders c
      WHERE c.grant_id=revoked OR c.anniversary_id=removed OR
        (frozen IS NOT NULL AND c.grant_id IN (SELECT id FROM account_platform.resource_grants WHERE space_id=frozen))
      RETURNING c.anniversary_id,c.recipient_id
  )
  UPDATE account_platform.notifications n SET hidden_at=clock_timestamp()
    FROM affected a WHERE n.recipient_id=a.recipient_id AND n.source_id=a.anniversary_id
      AND n.source_module='M05' AND n.notification_type='calendar_reminder' AND n.hidden_at IS NULL;
  RETURN NEW;
END
$$;
CREATE TRIGGER anniversary_grant_fence AFTER UPDATE OF revoked_at ON account_platform.resource_grants
  FOR EACH ROW WHEN (NEW.revoked_at IS NOT NULL) EXECUTE FUNCTION app_internal.fence_anniversary_reminders();
CREATE TRIGGER anniversary_space_fence AFTER UPDATE OF state ON account_platform.couple_spaces
  FOR EACH ROW WHEN (NEW.state<>'active') EXECUTE FUNCTION app_internal.fence_anniversary_reminders();
CREATE TRIGGER anniversary_source_fence AFTER UPDATE OF deleted_at,access_mode ON account_platform.resources
  FOR EACH ROW WHEN (NEW.kind='anniversary' AND (NEW.deleted_at IS NOT NULL OR NEW.access_mode<>'standard'))
  EXECUTE FUNCTION app_internal.fence_anniversary_reminders();

CREATE FUNCTION app_internal.process_anniversary_reminders(p_hash text)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(p_hash); zone text;
  pref account_platform.notification_preferences%ROWTYPE; quiet boolean;
  item record; skipped boolean; created integer:=0;
BEGIN
  IF actor IS NULL THEN RETURN 0; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('calendar.reminders:'||actor::text,0));
  SELECT * INTO pref FROM account_platform.notification_preferences WHERE account_id=actor;
  SELECT timezone INTO zone FROM account_platform.personal_preferences WHERE user_id=actor;
  zone:=coalesce(zone,'Asia/Ho_Chi_Minh');
  quiet:=coalesce(pref.quiet_hours_enabled,false) AND
    app_internal.calendar_is_quiet(now(),zone,pref.quiet_start_minutes,pref.quiet_end_minutes);
  FOR item IN
    SELECT a.id,a.reference_timezone AS tz,d.days,(now() AT TIME ZONE a.reference_timezone)::date AS today
      FROM app_internal.my_anniversary_reminders(p_hash) mine
      JOIN couple_calendar.anniversaries a ON a.id=mine.anniversary_id
      JOIN couple_calendar.anniversary_reminders c ON c.anniversary_id=a.id AND c.recipient_id=actor
      CROSS JOIN LATERAL unnest(c.days_before) AS d(days)
      WHERE app_internal.anniversary_matches(a.original_date,a.yearly,a.feb_29_policy,
        (now() AT TIME ZONE a.reference_timezone)::date+d.days)
      FOR UPDATE OF c
  LOOP
    skipped:=pref.enabled IS FALSE OR pref.type_preferences->'calendar_reminder'='false'::jsonb;
    IF quiet AND pref.type_preferences->'calendar_defer'='true'::jsonb AND skipped IS NOT TRUE
      THEN CONTINUE; END IF;
    -- A hidden delivery receipt prevents replay after quiet hours or re-enabling.
    INSERT INTO account_platform.notifications(recipient_id,notification_type,source_module,source_id,
      title_key,body_key,link_href,dedup_key,expires_at,hidden_at)
    VALUES(actor,'calendar_reminder','M05',item.id,'calendar.reminder.title',
      'calendar.reminder.body','/calendar','m05:anniversary:'||item.id::text||':'||
      (item.today+item.days-date '2000-01-01')::text||':'||item.days::text,
      (item.today+1)::timestamp AT TIME ZONE item.tz,CASE WHEN quiet OR skipped THEN now() END)
    ON CONFLICT(recipient_id,dedup_key) WHERE dedup_key IS NOT NULL DO NOTHING;
    IF FOUND AND NOT quiet AND skipped IS NOT TRUE THEN created:=created+1; END IF;
  END LOOP;
  RETURN created;
END
$$;
REVOKE ALL ON FUNCTION app_internal.anniversary_matches(date,boolean,text,date),
  app_internal.fence_anniversary_reminders(),app_internal.process_anniversary_reminders(text),
  app_internal.my_anniversary_reminders(text),
  app_internal.set_anniversary_reminders(text,uuid,uuid,bigint,integer[]) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS(SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.process_anniversary_reminders(text),
      app_internal.my_anniversary_reminders(text),
      app_internal.set_anniversary_reminders(text,uuid,uuid,bigint,integer[]) TO ourspace_runtime;
  END IF;
END
$runtime$;
