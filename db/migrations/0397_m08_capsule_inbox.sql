CREATE OR REPLACE FUNCTION app_internal.guard_time_capsule_snapshot()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF OLD.state IN ('draft','ready') THEN
    IF NEW.id<>OLD.id OR NEW.owner_id<>OLD.owner_id OR NEW.space_id<>OLD.space_id THEN
      RAISE EXCEPTION 'capsule identity is immutable' USING ERRCODE='23514';
    END IF;
    IF OLD.cancelled_at IS NOT NULL OR OLD.revoked_at IS NOT NULL THEN
      RAISE EXCEPTION 'cancelled capsule is immutable' USING ERRCODE='23514';
    END IF;
    NEW.updated_at:=clock_timestamp();
    NEW.version:=OLD.version+1;
    RETURN NEW;
  END IF;
  IF (NEW.id,NEW.owner_id,NEW.recipient_id,NEW.space_id,NEW.anniversary_id,NEW.title,
      NEW.content,NEW.unlock_at,NEW.timezone,NEW.sealed_at,NEW.cover,NEW.reveal_mode) IS DISTINCT FROM
     (OLD.id,OLD.owner_id,OLD.recipient_id,OLD.space_id,OLD.anniversary_id,OLD.title,
      OLD.content,OLD.unlock_at,OLD.timezone,OLD.sealed_at,OLD.cover,OLD.reveal_mode)
     OR OLD.cancelled_at IS NOT NULL OR OLD.revoked_at IS NOT NULL
     OR (OLD.opened_at IS NOT NULL AND NEW.opened_at IS DISTINCT FROM OLD.opened_at) THEN
    RAISE EXCEPTION 'sealed capsule is immutable' USING ERRCODE='23514';
  END IF;
  NEW.updated_at:=clock_timestamp();
  -- For legacy single-recipient capsules, reading does not change the sealed revision.
  NEW.version:=CASE WHEN (to_jsonb(NEW)-ARRAY['updated_at','opened_at','archived_at'])
    = (to_jsonb(OLD)-ARRAY['updated_at','opened_at','archived_at']) THEN OLD.version ELSE OLD.version+1 END;
  RETURN NEW;
END $$;
-- A countdown discloses only the opted-in instant, never a resource identifier.
CREATE FUNCTION app_internal.m08_capsule_inbox(h text)
RETURNS SETOF jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  WITH viewer AS MATERIALIZED (
    SELECT app_internal.session_actor(h) actor,app_internal.m08_now() checked
  ), cards AS (
    SELECT c.unlock_at, jsonb_build_object('status','countdown','unlock_at',c.unlock_at,
      'seconds',ceil(extract(epoch FROM c.unlock_at-v.checked))) card
    FROM viewer v
    JOIN special_moments.time_capsule_recipients r ON r.recipient_id=v.actor
    JOIN special_moments.time_capsules c ON c.id=r.capsule_id
    JOIN account_platform.accounts a ON a.id=c.owner_id AND a.state='active'
    JOIN account_platform.couple_spaces s ON s.id=app_internal.m08_capsule_space(c.id) AND s.state='active'
    JOIN account_platform.couple_memberships m ON m.space_id=s.id AND m.account_id=v.actor
    WHERE c.unlock_at>v.checked AND c.reveal_mode='countdown'
      AND app_internal.m08_reveal_policy(s.id)='Allowed'
    UNION ALL
    SELECT c.unlock_at, jsonb_build_object('id',c.id,'unlock_at',c.unlock_at,
      'status',CASE WHEN NOT d.opened THEN 'available'
        WHEN coalesce(r.archived_at,c.archived_at) IS NOT NULL THEN 'archived' ELSE 'opened' END)
      || CASE WHEN d.opened THEN jsonb_build_object('title',c.title) ELSE '{}'::jsonb END
    FROM viewer v CROSS JOIN app_internal.available_time_capsules(h,NULL) d
    JOIN special_moments.time_capsules c ON c.id=d.id
    LEFT JOIN special_moments.time_capsule_recipients r ON r.capsule_id=c.id
      AND r.recipient_id=app_internal.session_actor(h)
    WHERE c.unlock_at<=v.checked
  )
  SELECT card FROM cards ORDER BY unlock_at,card->>'id'
$$;

CREATE FUNCTION app_internal.m08_archive_capsule(h text,cmd uuid,target uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); live uuid; stamp timestamptz;
BEGIN
  IF actor IS NULL OR target IS NULL OR cmd IS NULL THEN RETURN false; END IF;
  PERFORM FROM special_moments.time_capsules WHERE id=target FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  live:=app_internal.m08_capsule_space(target);
  IF live IS NULL OR app_internal.lock_active_space_write(h,live) IS DISTINCT FROM actor THEN RETURN false; END IF;
  PERFORM FROM account_platform.resources WHERE id=target AND deleted_at IS NULL FOR SHARE;
  IF NOT FOUND OR NOT EXISTS (
    SELECT FROM app_internal.available_time_capsules(h,target) d WHERE d.opened
  ) THEN RETURN false; END IF;
  stamp:=app_internal.m08_now();
  UPDATE special_moments.time_capsule_recipients SET archived_at=stamp
    WHERE capsule_id=target AND recipient_id=actor AND opened_at IS NOT NULL AND archived_at IS NULL;
  IF NOT FOUND THEN
    UPDATE special_moments.time_capsules SET archived_at=stamp
      WHERE id=target AND recipient_id=actor AND content IS NOT NULL
        AND opened_at IS NOT NULL AND archived_at IS NULL;
    IF NOT FOUND THEN RETURN true; END IF;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M08','capsule.archive',encode(sha256(convert_to(target::text,'UTF8')),'hex'),target);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,'M08','capsule.archive',target);
  RETURN true;
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_capsule_inbox(text),
  app_internal.m08_archive_capsule(text,uuid,uuid) FROM PUBLIC;
