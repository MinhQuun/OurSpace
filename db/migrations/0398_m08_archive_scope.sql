-- Check recipient scope before taking a write lock. Unknown, unopened and
-- unrelated IDs have the same denial, including for actors outside the pair.
CREATE OR REPLACE FUNCTION app_internal.m08_archive_capsule(h text,cmd uuid,target uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); live uuid; stamp timestamptz;
BEGIN
  IF actor IS NULL OR target IS NULL OR cmd IS NULL THEN RETURN false; END IF;
  IF NOT EXISTS (
    SELECT FROM app_internal.available_time_capsules(h,target) d WHERE d.opened
  ) THEN RETURN false; END IF;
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
