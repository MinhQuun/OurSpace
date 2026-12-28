-- Pre-upgrade votes cannot attest a particular Space. Leave them uncounted.
ALTER TABLE special_moments.time_capsule_cancel_confirmations
  ADD COLUMN consent_space uuid REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT,
  ADD COLUMN sealed_revision bigint CHECK (sealed_revision>0);

CREATE OR REPLACE FUNCTION app_internal.m08_capsule_action_locked(p_session_hash text,p_id uuid,p_action text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; item special_moments.time_capsules%ROWTYPE; action_id uuid:=gen_random_uuid();
  result jsonb; acted_at timestamptz; recipient_row boolean; snap jsonb; live uuid;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN RETURN NULL; END IF;
  IF p_action='open' THEN
    SELECT c.* INTO item FROM special_moments.time_capsules c
      WHERE c.id=p_id AND (EXISTS(SELECT 1 FROM special_moments.time_capsule_recipients r
        WHERE r.capsule_id=c.id AND r.recipient_id=actor) OR c.recipient_id=actor)
      FOR UPDATE;
  ELSE
    SELECT c.* INTO item FROM special_moments.time_capsules c
      WHERE c.id=p_id AND (c.owner_id=actor OR (p_action='cancel' AND EXISTS (
        SELECT FROM special_moments.time_capsule_collaborators tc
          WHERE tc.capsule_id=c.id AND tc.collaborator_id=actor))) FOR UPDATE;
  END IF;
  IF NOT FOUND OR item.state<>'sealed' THEN RETURN NULL; END IF;
  IF p_action='open' THEN
    IF app_internal.m08_capsule_space(item.id) IS NULL THEN RETURN NULL; END IF;
    IF app_internal.lock_active_space_write(p_session_hash,app_internal.m08_capsule_space(item.id))
        IS DISTINCT FROM actor THEN RETURN NULL; END IF;
  ELSE
    PERFORM 1 FROM account_platform.accounts WHERE id=actor AND state='active' FOR SHARE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    PERFORM 1 FROM account_platform.sessions WHERE account_id=actor AND token_hash=p_session_hash
      AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN RETURN NULL; END IF;
  END IF;
  IF app_internal.session_actor(p_session_hash) IS DISTINCT FROM actor THEN RETURN NULL; END IF;
  acted_at:=app_internal.m08_now();
  CASE p_action
    WHEN 'open' THEN
      PERFORM 1 FROM account_platform.resources WHERE id=p_id AND deleted_at IS NULL FOR SHARE;
      IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM app_internal.available_time_capsules(p_session_hash,p_id))
        THEN RETURN NULL; END IF;
      SELECT snapshot INTO snap FROM special_moments.time_capsule_snapshots WHERE capsule_id=p_id;
      result:=jsonb_build_object('opened',true,'title',item.title,'content',item.content);
      IF snap IS NOT NULL THEN
        result:=result||jsonb_build_object('items',coalesce(snap->'items','[]'::jsonb));
      END IF;
      SELECT EXISTS(SELECT 1 FROM special_moments.time_capsule_recipients r
        WHERE r.capsule_id=item.id AND r.recipient_id=actor) INTO recipient_row;
      IF recipient_row THEN
        IF EXISTS(SELECT 1 FROM special_moments.time_capsule_recipients r
          WHERE r.capsule_id=item.id AND r.recipient_id=actor AND r.opened_at IS NOT NULL) THEN RETURN result; END IF;
        UPDATE special_moments.time_capsule_recipients SET opened_at=acted_at
          WHERE capsule_id=item.id AND recipient_id=actor;
      ELSE
        IF item.opened_at IS NOT NULL THEN RETURN result; END IF;
        UPDATE special_moments.time_capsules SET opened_at=acted_at WHERE id=p_id;
      END IF;
    WHEN 'cancel' THEN
      result:='{"cancelled":true}';
      IF item.cancelled_at IS NOT NULL THEN RETURN result; END IF;
      IF item.revoked_at IS NOT NULL OR acted_at>=item.unlock_at THEN RETURN NULL; END IF;
      IF EXISTS (SELECT FROM special_moments.time_capsule_collaborators WHERE capsule_id=p_id) THEN
        live:=app_internal.m08_capsule_space(p_id);
        IF live IS NULL OR app_internal.lock_active_space_write(p_session_hash,live) IS DISTINCT FROM actor
          OR NOT EXISTS (SELECT FROM special_moments.time_capsule_confirmations
            WHERE capsule_id=p_id AND collaborator_id=actor AND revision=item.version-1)
          THEN RETURN NULL; END IF;
        INSERT INTO special_moments.time_capsule_cancel_confirmations AS old_vote
          (capsule_id,collaborator_id,command_id,consent_space,sealed_revision)
          VALUES(p_id,actor,action_id,live,item.version)
          ON CONFLICT (capsule_id,collaborator_id) DO UPDATE
          SET command_id=EXCLUDED.command_id,consent_space=live,sealed_revision=item.version,confirmed_at=clock_timestamp()
          WHERE (old_vote.consent_space,old_vote.sealed_revision) IS DISTINCT FROM (live,item.version);
        IF EXISTS (
          SELECT item.owner_id
          UNION SELECT collaborator_id FROM special_moments.time_capsule_collaborators WHERE capsule_id=p_id
          EXCEPT SELECT collaborator_id FROM special_moments.time_capsule_cancel_confirmations WHERE capsule_id=p_id
            AND consent_space=live AND sealed_revision=item.version
        ) THEN
          RETURN jsonb_build_object('cancelled',false,'pendingConsent',true);
        END IF;
      END IF;
      IF app_internal.m08_now()>=item.unlock_at THEN RETURN NULL; END IF;
      UPDATE special_moments.time_capsules SET cancelled_at=acted_at WHERE id=p_id;
    WHEN 'revoke' THEN
      result:='{"revoked":true}';
      IF item.revoked_at IS NOT NULL THEN RETURN result; END IF;
      IF item.cancelled_at IS NOT NULL OR EXISTS (
        SELECT FROM special_moments.time_capsule_collaborators WHERE capsule_id=p_id
      ) THEN RETURN NULL; END IF;
      UPDATE special_moments.time_capsules SET revoked_at=acted_at WHERE id=p_id;
    ELSE RETURN NULL;
  END CASE;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,action_id,'M08','capsule.'||p_action,
      encode(sha256(convert_to(p_id::text||':'||p_action,'UTF8')),'hex'),p_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,action_id,'M08','capsule.'||p_action,p_id);
  RETURN result;
END $$;

CREATE OR REPLACE FUNCTION app_internal.m08_checked_capsule(h text,target uuid,op text,verified jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE c special_moments.time_capsules%ROWTYPE; doc jsonb; visible jsonb; live uuid; actor uuid;
BEGIN
  -- The M05 compatibility endpoint cannot approve or initiate a joint cancellation.
  IF op='cancel' THEN
    PERFORM FROM special_moments.time_capsules WHERE id=target AND state='sealed'
      AND owner_id=app_internal.session_actor(h) FOR UPDATE;
    IF NOT FOUND OR EXISTS (SELECT FROM special_moments.time_capsule_collaborators WHERE capsule_id=target)
      THEN RETURN NULL; END IF;
  END IF;
  IF op IN ('cancel','revoke') THEN RETURN app_internal.act_on_time_capsule(h,target,op); END IF;
  actor:=app_internal.session_actor(h);
  IF actor IS NULL OR op IS NULL OR op NOT IN ('prepare','open') OR target IS NULL OR verified IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT * INTO c FROM special_moments.time_capsules WHERE id=target FOR UPDATE;
  IF NOT FOUND OR c.state<>'sealed' OR c.unlock_at>app_internal.m08_now() THEN RETURN NULL; END IF;
  live:=app_internal.m08_capsule_space(target);
  IF live IS NULL OR app_internal.lock_active_space_write(h,live) IS DISTINCT FROM actor THEN RETURN NULL; END IF;
  PERFORM FROM account_platform.resources WHERE id=target AND deleted_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  PERFORM FROM account_platform.resources WHERE id IN (
    SELECT media_resource_id FROM special_moments.time_capsule_items WHERE capsule_id=target
  ) ORDER BY id FOR SHARE;
  PERFORM FROM account_platform.resource_grants WHERE resource_id IN (
    SELECT media_resource_id FROM special_moments.time_capsule_items WHERE capsule_id=target
  ) ORDER BY id FOR SHARE;
  IF verified IS DISTINCT FROM app_internal.m08_open_plan(h,target) THEN RETURN NULL; END IF;
  IF op='open' THEN RETURN app_internal.act_on_time_capsule(h,target,'open'); END IF;

  -- The browser must receive the payload before it can acknowledge this open.
  -- No item IDs, source IDs, digests or file locations cross that boundary.
  SELECT snapshot INTO doc FROM special_moments.time_capsule_snapshots WHERE capsule_id=target;
  SELECT coalesce(jsonb_agg(CASE WHEN i->>'kind' IN ('photo','video') THEN
      jsonb_build_object('position',i->'position','kind',CASE WHEN EXISTS (
        SELECT FROM jsonb_array_elements(verified) pin WHERE pin->'position'=i->'position'
      ) THEN i->>'kind' ELSE 'unavailable' END)
      ELSE i-'media_resource_id' END ORDER BY (i->>'position')::int),'[]'::jsonb)
    INTO visible FROM jsonb_array_elements(doc->'items') i;
  RETURN jsonb_build_object('title',c.title,'content',c.content,'items',visible,
    'unlock_at',c.unlock_at,'timezone',c.timezone,'cover',c.cover);
END $$;

-- Only the author or a signer answering a current request sees management data.
CREATE FUNCTION app_internal.m08_cancellation_cards(h text)
RETURNS TABLE(id uuid,title text,revision bigint,space uuid,unlock_at timestamptz,
  joint boolean,request_id uuid,mine boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  WITH me AS (SELECT app_internal.session_actor(h) actor)
  SELECT c.id,c.title,c.version,s.id,c.unlock_at,
    EXISTS(SELECT FROM special_moments.time_capsule_collaborators tc WHERE tc.capsule_id=c.id),
    vote.command_id,c.owner_id=me.actor
  FROM special_moments.time_capsules c
  JOIN account_platform.couple_spaces s ON s.id=app_internal.m08_capsule_space(c.id) AND s.state='active'
  JOIN account_platform.couple_memberships m ON m.space_id=s.id
  JOIN me ON me.actor=m.account_id
  LEFT JOIN special_moments.time_capsule_cancel_confirmations vote
    ON vote.capsule_id=c.id AND vote.collaborator_id=c.owner_id
      AND vote.consent_space=s.id AND vote.sealed_revision=c.version
  WHERE c.unlock_at>app_internal.m08_now() AND app_internal.m08_reveal_policy(s.id)='Allowed'
    AND (c.owner_id=me.actor OR (vote.command_id IS NOT NULL AND EXISTS (
      SELECT FROM special_moments.time_capsule_collaborators tc
      JOIN special_moments.time_capsule_confirmations sig
        ON sig.capsule_id=tc.capsule_id AND sig.collaborator_id=tc.collaborator_id
      WHERE tc.capsule_id=c.id AND tc.collaborator_id=me.actor AND sig.revision=c.version-1
    )))
  ORDER BY c.unlock_at,c.id
$$;

CREATE FUNCTION app_internal.m08_decide_cancellation(h text,cmd uuid,target uuid,expected_space uuid,
  expected_revision bigint,expected_request uuid,approve boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); card record; outcome jsonb; fingerprint text; event_name text;
  prior app_internal.command_receipts%ROWTYPE;
BEGIN
  IF actor IS NULL OR cmd IS NULL OR target IS NULL OR expected_space IS NULL OR
    expected_revision IS NULL OR approve IS NULL THEN RETURN NULL; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||cmd::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(target,expected_space,expected_revision,
    expected_request,approve)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action NOT IN ('capsule.ask','capsule.keep','capsule.agree')
      OR prior.request_hash<>fingerprint THEN RAISE EXCEPTION 'conflict' USING ERRCODE='40001'; END IF;
    -- Replay acknowledges the command only. The UI reloads current authorizations.
    RETURN jsonb_build_object('recorded',true,'replayed',true);
  END IF;
  PERFORM FROM special_moments.time_capsules WHERE id=target AND state='sealed' FOR UPDATE;
  IF NOT FOUND OR app_internal.m08_capsule_space(target) IS DISTINCT FROM expected_space THEN RETURN NULL; END IF;
  IF NOT EXISTS (SELECT FROM app_internal.m08_cancellation_cards(h) c WHERE c.id=target) THEN RETURN NULL; END IF;
  IF app_internal.lock_active_space_write(h,expected_space) IS DISTINCT FROM actor THEN RETURN NULL; END IF;
  SELECT * INTO card FROM app_internal.m08_cancellation_cards(h) c WHERE c.id=target;
  IF NOT FOUND OR card.space<>expected_space OR card.revision<>expected_revision
    OR card.request_id IS DISTINCT FROM expected_request THEN RETURN NULL; END IF;
  IF approve THEN
    IF card.mine AND card.request_id IS NOT NULL THEN RETURN NULL; END IF;
    outcome:=app_internal.act_on_time_capsule(h,target,'cancel');
    IF outcome IS NULL THEN RETURN NULL; END IF;
    event_name:=CASE WHEN (outcome->>'cancelled')::boolean THEN 'capsule.agree' ELSE 'capsule.ask' END;
  ELSE
    IF expected_request IS NULL THEN RETURN NULL; END IF;
    DELETE FROM special_moments.time_capsule_cancel_confirmations
      WHERE capsule_id=target AND consent_space=expected_space AND sealed_revision=expected_revision;
    IF NOT FOUND THEN RETURN NULL; END IF;
    outcome:='{"kept":true}';
    event_name:='capsule.keep';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M08',event_name,fingerprint,target);
  PERFORM app_internal.m08_audit(actor,cmd,event_name,target);
  RETURN outcome||'{"recorded":true}'::jsonb;
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_cancellation_cards(text),
  app_internal.m08_decide_cancellation(text,uuid,uuid,uuid,bigint,uuid,boolean) FROM PUBLIC;
