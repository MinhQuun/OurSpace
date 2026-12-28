-- Eligibility remains a live server predicate. This job only notifies recipients.
-- Seal, snapshot and due event commit together. A paused event can only be
-- rescheduled by a fresh item-level receipt after all required approvals.
CREATE FUNCTION app_internal.m08_schedule_capsule()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,
    source_revision,event_type,available_at)
  SELECT gen_random_uuid(),NEW.actor_id,NEW.command_id,'M08',c.id,c.version,'capsule.due',c.unlock_at
    FROM special_moments.time_capsules c WHERE c.id=NEW.result_ref AND c.state='sealed'
      AND c.revoked_at IS NULL AND c.cancelled_at IS NULL
      AND (NEW.action<>'item.resume' OR app_internal.m08_capsule_space(c.id) IS NOT NULL)
  ON CONFLICT (source_module,source_id,source_revision,event_type) DO UPDATE
    SET actor_id=EXCLUDED.actor_id,command_id=EXCLUDED.command_id,
        available_at=EXCLUDED.available_at,completed_at=NULL
    WHERE NEW.action='item.resume';
  IF NOT FOUND AND NEW.action<>'item.resume' THEN
    RAISE EXCEPTION 'missing schedule' USING ERRCODE='40001';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER m08_schedule_capsule AFTER INSERT ON app_internal.command_receipts
  FOR EACH ROW WHEN (NEW.module='M08' AND NEW.action IN ('capsule.seal','capsule.seal.full','item.resume'))
  EXECUTE FUNCTION app_internal.m08_schedule_capsule();

-- Only active, still sealed items qualify on upgrade.
INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,
  source_revision,event_type,available_at)
SELECT gen_random_uuid(),q.actor_id,q.command_id,'M08',c.id,c.version,'capsule.due',c.unlock_at
FROM special_moments.time_capsules c CROSS JOIN LATERAL (
  SELECT actor_id,command_id FROM app_internal.command_receipts
  WHERE result_ref=c.id AND module='M08' AND action IN ('capsule.seal','capsule.seal.full','item.resume')
  ORDER BY committed_at DESC,command_id LIMIT 1
) q WHERE app_internal.m08_capsule_space(c.id) IS NOT NULL AND c.opened_at IS NULL
ON CONFLICT DO NOTHING;

CREATE FUNCTION app_internal.m08_capsule_notices()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE job record; c special_moments.time_capsules%ROWTYPE; target uuid; sent integer:=0; added integer;
BEGIN
  FOR job IN SELECT o.* FROM app_internal.outbox o
    JOIN special_moments.time_capsules t ON t.id=o.source_id
    WHERE o.source_module='M08' AND o.event_type='capsule.due' AND o.completed_at IS NULL
      AND ((o.available_at<=app_internal.m08_now() AND t.unlock_at<=app_internal.m08_now())
        OR t.state<>'sealed' OR t.cancelled_at IS NOT NULL OR t.revoked_at IS NOT NULL
        OR t.version<>o.source_revision)
    ORDER BY o.available_at,o.event_id LIMIT 50 FOR UPDATE OF o SKIP LOCKED
  LOOP
    BEGIN
      SELECT * INTO c FROM special_moments.time_capsules WHERE id=job.source_id FOR UPDATE NOWAIT;
      target:=app_internal.m08_capsule_space(c.id);
      IF c.version=job.source_revision AND target IS NOT NULL AND c.unlock_at<=app_internal.m08_now()
        AND app_internal.m08_lock_pair(target) AND target=app_internal.m08_capsule_space(c.id) THEN
        INSERT INTO account_platform.notifications(recipient_id,space_id,notification_type,
          source_module,source_id,title_key,link_href,dedup_key)
        SELECT m.account_id,target,'m08_capsule_ready','M08',c.id,'Có hộp thời gian đến hẹn',
          '/special-moments/capsules/'||c.id,'m08:capsule:'||c.id
          FROM account_platform.couple_memberships m
          LEFT JOIN account_platform.notification_preferences p ON p.account_id=m.account_id
          LEFT JOIN account_platform.personal_preferences pp ON pp.user_id=m.account_id
          WHERE m.space_id=target AND p.enabled IS NOT FALSE
            AND p.type_preferences->'m08_capsule_ready' IS DISTINCT FROM 'false'::jsonb
            AND p.type_preferences->'space' IS DISTINCT FROM 'false'::jsonb
            AND NOT (coalesce(p.quiet_hours_enabled,false) AND app_internal.calendar_is_quiet(
              app_internal.m08_now(),coalesce(pp.timezone,'Asia/Ho_Chi_Minh'),p.quiet_start_minutes,p.quiet_end_minutes))
            AND (EXISTS (SELECT FROM special_moments.time_capsule_recipients rr
              WHERE rr.capsule_id=c.id AND rr.recipient_id=m.account_id AND rr.opened_at IS NULL)
              OR (c.content IS NOT NULL AND c.recipient_id=m.account_id AND c.opened_at IS NULL
                AND NOT EXISTS (SELECT FROM special_moments.time_capsule_recipients rr WHERE rr.capsule_id=c.id)))
          ON CONFLICT DO NOTHING;
        GET DIAGNOSTICS added=ROW_COUNT;
        sent:=sent+added;
      END IF;
      UPDATE app_internal.outbox SET completed_at=clock_timestamp(),attempts=attempts+1 WHERE event_id=job.event_id;
    EXCEPTION WHEN OTHERS THEN
      UPDATE app_internal.outbox SET attempts=attempts+1,available_at=app_internal.m08_now()+interval '1 minute'
        WHERE event_id=job.event_id;
    END;
  END LOOP;
  RETURN sent;
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_schedule_capsule(),app_internal.m08_capsule_notices() FROM PUBLIC;
