-- M08 D10–12. Incomplete private plans have no scheduled action.
-- Keep both personal archives separate from the common reveal state.
ALTER TABLE special_moments.secret_surprises
  ALTER COLUMN reveal_at DROP NOT NULL,
  ALTER COLUMN reveal_timezone DROP NOT NULL,
  DROP CONSTRAINT secret_surprises_content_check,
  ADD COLUMN private_notes text NOT NULL DEFAULT '' CHECK(length(private_notes)<=12000),
  ADD COLUMN recipient_archived_at timestamptz,
  ADD CONSTRAINT m08_surprise_body CHECK(length(content)<=12000 AND
    (state NOT IN ('scheduled','revealed') OR (length(btrim(content))>0
      AND reveal_at IS NOT NULL AND isfinite(reveal_at) AND reveal_timezone IS NOT NULL))),
  ADD CONSTRAINT m08_surprise_read CHECK(opened_at IS NULL OR state='revealed');

CREATE FUNCTION app_internal.m08_plan_surprise(h text,cmd uuid,p_id uuid,v bigint,p_state text,
  subject text,message text,notes text,recipient uuid,anniversary uuid,due timestamptz,
  zone text,mode text,teaser text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); target uuid; prior app_internal.command_receipts;
  item special_moments.secret_surprises; fingerprint text;
BEGIN
  IF actor IS NULL OR cmd IS NULL OR p_id IS NULL OR v IS NULL OR v<0 OR p_state IS NULL
    OR p_state NOT IN ('draft','preparing','scheduled') OR recipient IS NULL
    OR subject IS NULL OR length(btrim(subject)) NOT BETWEEN 1 AND 160
    OR message IS NULL OR length(message)>12000 OR notes IS NULL OR length(notes)>12000
    OR mode IS NULL OR mode NOT IN ('secret','teaser')
    OR (mode='secret' AND teaser IS NOT NULL)
    OR (mode='teaser' AND (teaser IS NULL OR length(btrim(teaser)) NOT BETWEEN 1 AND 240))
    OR (p_state='scheduled' AND (due IS NULL OR message !~ '[^[:space:]]'))
    OR (due IS NOT NULL AND (NOT isfinite(due) OR NOT EXISTS(
      SELECT FROM pg_timezone_names WHERE name=zone))) THEN
    RAISE EXCEPTION 'invalid plan' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||cmd::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,v,p_state,subject,message,notes,
    recipient,anniversary,extract(epoch FROM due),zone,mode,teaser)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'surprise.plan' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF v>0 THEN
    SELECT * INTO item FROM special_moments.secret_surprises WHERE id=p_id AND owner_id=actor FOR UPDATE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(h,p_id) THEN
      RAISE EXCEPTION 'denied' USING ERRCODE='42501';
    END IF;
    IF item.version<>v OR item.state NOT IN ('draft','preparing','scheduled')
      OR (item.state='scheduled' AND item.reveal_at<=app_internal.m08_now()) THEN
      RAISE EXCEPTION 'stale' USING ERRCODE='40001';
    END IF;
  END IF;
  target:=app_internal.m08_member_space(actor,recipient);
  IF target IS NULL OR (v>0 AND (target<>item.space_id OR recipient<>item.recipient_id))
    OR app_internal.lock_active_space_write(h,target) IS DISTINCT FROM actor
    OR (anniversary IS NOT NULL AND NOT EXISTS(
      SELECT FROM app_internal.list_anniversaries(h) WHERE id=anniversary)) THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  IF p_state='scheduled' AND due<=app_internal.m08_now() THEN
    RAISE EXCEPTION 'invalid time' USING ERRCODE='22023';
  END IF;
  IF v=0 THEN
    INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
      VALUES(p_id,'M08','surprise',actor,'standard');
    INSERT INTO special_moments.secret_surprises(id,owner_id,recipient_id,space_id,anniversary_id,
      title,content,private_notes,reveal_at,reveal_timezone,reveal_mode,teaser_text,state)
    VALUES(p_id,actor,recipient,target,anniversary,btrim(subject),message,notes,due,zone,mode,teaser,p_state);
  ELSE
    UPDATE special_moments.secret_surprises SET title=btrim(subject),content=message,private_notes=notes,
      anniversary_id=anniversary,reveal_at=due,reveal_timezone=zone,reveal_mode=mode,teaser_text=teaser,
      state=p_state,version=version+1,updated_at=clock_timestamp() WHERE id=p_id;
    UPDATE account_platform.resources SET version=version+1 WHERE id=p_id;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M08','surprise.plan',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,cmd,'surprise.plan',p_id);
  RETURN p_id;
END $$;

CREATE FUNCTION app_internal.m08_surprise_action(h text,cmd uuid,p_id uuid,v bigint,op text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); prior app_internal.command_receipts;
  item special_moments.secret_surprises; fingerprint text;
BEGIN
  IF actor IS NULL OR cmd IS NULL OR p_id IS NULL OR op IS NULL OR op NOT IN ('open','archive','cancel')
    OR (op='cancel' AND v IS NULL) THEN
    RAISE EXCEPTION 'invalid input' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||cmd::text,0));
  SELECT * INTO item FROM special_moments.secret_surprises WHERE id=p_id FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(h,p_id)
    OR (op='cancel' AND item.owner_id<>actor)
    OR (op='open' AND item.recipient_id<>actor) THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  IF actor<>item.owner_id THEN
    IF actor<>item.recipient_id OR item.state<>'revealed' OR NOT app_internal.m08_lock_pair(item.space_id)
      THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
    PERFORM FROM account_platform.resource_grants g
      JOIN account_platform.resources r ON r.id=g.resource_id AND r.deleted_at IS NULL
      WHERE g.resource_id=p_id AND g.grantee_id=actor AND g.space_id=item.space_id
        AND g.revoked_at IS NULL FOR SHARE OF g,r;
    IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  END IF;
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,v,op)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'surprise.'||op OR prior.request_hash<>fingerprint
      THEN RAISE EXCEPTION 'conflict' USING ERRCODE='40001'; END IF;
    RETURN p_id;
  END IF;
  IF op='cancel' THEN
    IF item.version<>v OR item.state NOT IN ('draft','preparing','scheduled') THEN
      RAISE EXCEPTION 'conflict' USING ERRCODE='40001';
    END IF;
    UPDATE special_moments.secret_surprises SET state='cancelled',cancelled_at=clock_timestamp(),
      version=version+1,updated_at=clock_timestamp() WHERE id=p_id;
  ELSIF op='open' THEN
    UPDATE special_moments.secret_surprises SET opened_at=coalesce(opened_at,app_internal.m08_now()) WHERE id=p_id;
  ELSIF item.state NOT IN ('revealed','cancelled') THEN
    RAISE EXCEPTION 'conflict' USING ERRCODE='40001';
  ELSIF actor=item.owner_id THEN
    UPDATE special_moments.secret_surprises SET archived_at=coalesce(archived_at,clock_timestamp()) WHERE id=p_id;
  ELSE
    UPDATE special_moments.secret_surprises SET recipient_archived_at=coalesce(recipient_archived_at,clock_timestamp())
      WHERE id=p_id;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M08','surprise.'||op,fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,cmd,'surprise.'||op,p_id);
  RETURN p_id;
END $$;

REVOKE ALL ON FUNCTION app_internal.m08_plan_surprise(text,uuid,uuid,bigint,text,text,text,text,uuid,uuid,timestamptz,text,text,text),
  app_internal.m08_surprise_action(text,uuid,uuid,bigint,text) FROM PUBLIC;

-- Preserve the legacy M05 contract including a second successful cancellation.
CREATE OR REPLACE FUNCTION app_internal.cancel_secret_surprise(p_session_hash text,p_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE item special_moments.secret_surprises;
BEGIN
  SELECT * INTO item FROM special_moments.secret_surprises WHERE id=p_id
    AND owner_id=app_internal.session_actor(p_session_hash) FOR UPDATE;
  IF NOT FOUND OR item.state='revealed' THEN RETURN false; END IF;
  IF item.state='cancelled' THEN RETURN true; END IF;
  PERFORM app_internal.m08_surprise_action(p_session_hash,gen_random_uuid(),p_id,item.version,'cancel');
  RETURN true;
END $$;
