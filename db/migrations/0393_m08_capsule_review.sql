-- Ready is a projection of one revision and current permissions. It expires
-- without rewriting the draft when an M02 grant disappears or time runs out.
CREATE FUNCTION app_internal.m08_review_capsule(h text,target uuid,revision bigint,signature uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE c special_moments.time_capsules%ROWTYPE; details jsonb;
BEGIN
  IF signature IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended(app_internal.session_actor(h)::text||':'||signature::text,0));
  END IF;
  SELECT * INTO c FROM special_moments.time_capsules WHERE id=target FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.m08_capsule_writable(h,target) THEN
    RAISE EXCEPTION 'draft unavailable' USING ERRCODE='42501';
  END IF;
  IF c.version IS DISTINCT FROM revision THEN RAISE EXCEPTION 'conflict' USING ERRCODE='40001'; END IF;
  IF c.unlock_at IS NULL OR c.unlock_at<=app_internal.m08_now()
    OR NOT EXISTS (SELECT FROM pg_catalog.pg_timezone_names WHERE name=c.timezone)
    OR NOT EXISTS (SELECT FROM special_moments.time_capsule_items WHERE capsule_id=target)
    OR NOT EXISTS (SELECT FROM special_moments.time_capsule_recipients WHERE capsule_id=target)
    OR EXISTS (SELECT FROM special_moments.time_capsule_recipients r WHERE r.capsule_id=target
      AND NOT EXISTS (SELECT FROM account_platform.couple_memberships m
        JOIN account_platform.accounts a ON a.id=m.account_id AND a.state='active'
        WHERE m.space_id=c.space_id AND m.account_id=r.recipient_id)) THEN
    RAISE EXCEPTION 'incomplete' USING ERRCODE='22023';
  END IF;
  details:=app_internal.read_my_capsule(h,target);
  IF details IS NULL OR EXISTS(SELECT FROM jsonb_array_elements(details->'items') i
    WHERE (i->>'unavailable')::boolean) THEN
    RAISE EXCEPTION 'draft unavailable' USING ERRCODE='42501';
  END IF;
  IF signature IS NOT NULL THEN
    PERFORM app_internal.confirm_capsule(h,signature,target,revision);
    RETURN jsonb_build_object('confirmed',true);
  END IF;
  RETURN details||jsonb_build_object('state','ready');
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_review_capsule(text,uuid,bigint,uuid) FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS(SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.confirm_capsule(text,uuid,uuid,bigint) FROM ourspace_runtime;
  END IF;
END $$;
