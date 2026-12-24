-- M08 P0: Secret Surprise remains private until a trusted server request reaches reveal_at.
CREATE TABLE special_moments.secret_surprises (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  recipient_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  space_id uuid NOT NULL REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT,
  anniversary_id uuid REFERENCES couple_calendar.anniversaries(id) ON DELETE RESTRICT,
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 160),
  content text NOT NULL CHECK (length(btrim(content)) > 0 AND length(content) <= 12000),
  reveal_at timestamptz NOT NULL,
  reveal_timezone text NOT NULL,
  reveal_mode text NOT NULL DEFAULT 'secret' CHECK (reveal_mode IN ('secret','teaser')),
  teaser_text text,
  state text NOT NULL DEFAULT 'scheduled'
    CHECK (state IN ('scheduled','revealed','cancelled')),
  revealed_at timestamptz,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  FOREIGN KEY (id,owner_id) REFERENCES account_platform.resources(id,owner_id) ON DELETE RESTRICT,
  CHECK (owner_id <> recipient_id),
  CHECK (reveal_mode <> 'secret' OR teaser_text IS NULL),
  CHECK ((state='revealed') = (revealed_at IS NOT NULL)),
  CHECK ((state='cancelled') = (cancelled_at IS NOT NULL)),
  CHECK (updated_at >= created_at)
);
ALTER TABLE special_moments.secret_surprises ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.secret_surprises FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.secret_surprises FROM PUBLIC;
CREATE INDEX m08_secret_surprises_owner_state
  ON special_moments.secret_surprises(owner_id,state,reveal_at,id);
CREATE INDEX m08_secret_surprises_recipient_state
  ON special_moments.secret_surprises(recipient_id,state,reveal_at,id);
INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES ('M08','surprise','viewer') ON CONFLICT DO NOTHING;

CREATE FUNCTION app_internal.register_secret_surprise(
  p_session_hash text,p_command uuid,p_id uuid,p_recipient uuid,p_anniversary uuid,p_title text,p_content text,
  p_reveal_at timestamptz,p_timezone text,p_mode text,p_teaser text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; target_space uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_recipient IS NULL OR p_title IS NULL OR p_content IS NULL
    OR p_reveal_at IS NULL OR p_timezone IS NULL OR p_mode NOT IN ('secret','teaser')
    OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR length(p_content)>12000
    OR (p_mode='secret' AND p_teaser IS NOT NULL)
    OR (p_mode='teaser' AND (p_teaser IS NULL OR length(p_teaser)>240))
    OR NOT EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=p_timezone)
    OR (p_anniversary IS NOT NULL AND NOT EXISTS(
      SELECT 1 FROM couple_calendar.anniversaries a
      JOIN account_platform.resources r ON r.id=a.id
      WHERE a.id=p_anniversary AND r.module='M05' AND r.kind='anniversary'
        AND r.deleted_at IS NULL AND app_internal.can_read_resource(p_session_hash,a.id)
    )) THEN
    RAISE EXCEPTION 'invalid surprise' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_id,p_recipient,p_anniversary,btrim(p_title),p_content,p_reveal_at,p_timezone,p_mode,p_teaser
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'surprise.schedule' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'surprise command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT m.space_id INTO target_space
  FROM account_platform.couple_memberships m
  JOIN account_platform.couple_spaces s ON s.id=m.space_id AND s.state='active'
  JOIN account_platform.accounts a ON a.id=m.account_id AND a.state='active'
  WHERE m.account_id=actor AND EXISTS(
    SELECT 1 FROM account_platform.couple_memberships other
    JOIN account_platform.accounts oa ON oa.id=other.account_id AND oa.state='active'
    WHERE other.space_id=m.space_id AND other.account_id=p_recipient AND other.account_id<>actor
  ) LIMIT 1;
  IF target_space IS NULL THEN RAISE EXCEPTION 'surprise recipient denied' USING ERRCODE='42501'; END IF;
  INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
    VALUES(p_id,'M08','surprise',actor,'standard');
  INSERT INTO special_moments.secret_surprises(
    id,owner_id,recipient_id,space_id,anniversary_id,title,content,reveal_at,reveal_timezone,reveal_mode,teaser_text
  ) VALUES (
    p_id,actor,p_recipient,target_space,p_anniversary,btrim(p_title),p_content,p_reveal_at,p_timezone,p_mode,p_teaser
  );
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','surprise.schedule',fingerprint,p_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M08','surprise.schedule',p_id);
  RETURN p_id;
END
$function$;

CREATE FUNCTION app_internal.read_secret_surprise(p_session_hash text,p_id uuid)
RETURNS TABLE(id uuid,title text,content text,state text,reveal_mode text,teaser_text text,
  revealed_at timestamptz,opened boolean,anniversary_date date)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; item special_moments.secret_surprises%ROWTYPE; action_id uuid; fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_id IS NULL THEN RETURN; END IF;
  SELECT * INTO item FROM special_moments.secret_surprises WHERE secret_surprises.id=p_id FOR UPDATE;
  IF NOT FOUND THEN RETURN; END IF;
  IF item.owner_id=actor THEN
    RETURN QUERY SELECT item.id,item.title,item.content,item.state,item.reveal_mode,item.teaser_text,
      item.revealed_at,false,(SELECT a.original_date FROM couple_calendar.anniversaries a
        WHERE a.id=item.anniversary_id AND app_internal.can_read_resource(p_session_hash,a.id));
    RETURN;
  END IF;
  IF item.recipient_id<>actor OR item.state='cancelled' THEN RETURN; END IF;
  IF item.state='scheduled' AND item.reveal_at<=statement_timestamp()
    AND EXISTS(SELECT 1 FROM account_platform.couple_spaces s
      JOIN account_platform.couple_memberships owner_member ON owner_member.space_id=s.id
      JOIN account_platform.couple_memberships recipient_member ON recipient_member.space_id=s.id
      JOIN account_platform.accounts owner_account ON owner_account.id=owner_member.account_id AND owner_account.state='active'
      JOIN account_platform.accounts recipient_account ON recipient_account.id=recipient_member.account_id AND recipient_account.state='active'
      WHERE s.id=item.space_id AND s.state='active' AND owner_member.account_id=item.owner_id
        AND recipient_member.account_id=item.recipient_id) THEN
    UPDATE special_moments.secret_surprises SET state='revealed',revealed_at=statement_timestamp(),
      updated_at=statement_timestamp(),version=version+1 WHERE secret_surprises.id=item.id
      AND secret_surprises.state='scheduled' AND secret_surprises.reveal_at<=statement_timestamp();
    IF FOUND THEN
      INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
        VALUES(gen_random_uuid(),item.id,item.owner_id,item.recipient_id,item.space_id,'viewer')
        ON CONFLICT (resource_id,grantee_id,space_id) WHERE revoked_at IS NULL DO NOTHING;
      UPDATE account_platform.resources SET version=version+1 WHERE account_platform.resources.id=item.id;
      action_id:=gen_random_uuid();
      fingerprint:=encode(sha256(convert_to(jsonb_build_array(item.id,'surprise.reveal',item.version+1)::text,'UTF8')),'hex');
      INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
        VALUES(actor,action_id,'M08','surprise.reveal',fingerprint,item.id);
      INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
        VALUES(gen_random_uuid(),actor,action_id,'M08','surprise.reveal',item.id);
      SELECT * INTO item FROM special_moments.secret_surprises WHERE secret_surprises.id=p_id;
    END IF;
  END IF;
  IF item.state='scheduled' AND item.reveal_mode='teaser'
    AND EXISTS(SELECT 1 FROM account_platform.couple_spaces s
      JOIN account_platform.couple_memberships recipient_member ON recipient_member.space_id=s.id
      JOIN account_platform.accounts recipient_account ON recipient_account.id=recipient_member.account_id
        AND recipient_account.state='active'
      WHERE s.id=item.space_id AND s.state='active' AND recipient_member.account_id=item.recipient_id) THEN
    RETURN QUERY SELECT item.id,NULL::text,NULL::text,item.state,item.reveal_mode,item.teaser_text,
      NULL::timestamptz,false,NULL::date;
    RETURN;
  END IF;
  IF item.state<>'revealed' OR NOT app_internal.can_read_resource(p_session_hash,item.id) THEN RETURN; END IF;
  RETURN QUERY SELECT item.id,item.title,item.content,item.state,item.reveal_mode,item.teaser_text,
    item.revealed_at,false,(SELECT a.original_date FROM couple_calendar.anniversaries a
      WHERE a.id=item.anniversary_id AND app_internal.can_read_resource(p_session_hash,a.id));
END
$function$;

CREATE FUNCTION app_internal.list_secret_surprises(p_session_hash text)
RETURNS TABLE(id uuid,title text,state text,reveal_mode text,reveal_at timestamptz,revealed_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; item record; projection record;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN RETURN; END IF;
  FOR item IN SELECT s.id,s.owner_id,s.recipient_id,s.state,s.reveal_mode,s.reveal_at,s.revealed_at,s.title
    FROM special_moments.secret_surprises s
    WHERE s.owner_id=actor OR (s.recipient_id=actor AND s.state IN ('scheduled','revealed'))
    ORDER BY s.reveal_at,s.id
  LOOP
    IF item.owner_id=actor THEN
      RETURN QUERY SELECT item.id,item.title,item.state,item.reveal_mode,item.reveal_at,item.revealed_at;
    ELSE
      SELECT * INTO projection FROM app_internal.read_secret_surprise(p_session_hash,item.id);
      IF FOUND THEN
        RETURN QUERY SELECT item.id,projection.title,projection.state,projection.reveal_mode,
          CASE WHEN projection.state='revealed' THEN item.reveal_at ELSE NULL END,
          projection.revealed_at;
      END IF;
    END IF;
  END LOOP;
END
$function$;

CREATE FUNCTION app_internal.cancel_secret_surprise(p_session_hash text,p_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; changed integer; action_id uuid; fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_id IS NULL THEN RETURN false; END IF;
  UPDATE special_moments.secret_surprises SET state='cancelled',cancelled_at=statement_timestamp(),
    updated_at=statement_timestamp(),version=version+1
  WHERE id=p_id AND owner_id=actor AND state='scheduled';
  GET DIAGNOSTICS changed=ROW_COUNT;
  IF changed=1 THEN
    action_id:=gen_random_uuid();
    fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,'surprise.cancel')::text,'UTF8')),'hex');
    INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
      VALUES(actor,action_id,'M08','surprise.cancel',fingerprint,p_id);
    INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
      VALUES(gen_random_uuid(),actor,action_id,'M08','surprise.cancel',p_id);
    RETURN true;
  END IF;
  RETURN EXISTS(SELECT 1 FROM special_moments.secret_surprises
    WHERE id=p_id AND owner_id=actor AND state='cancelled');
END
$function$;

REVOKE ALL ON FUNCTION app_internal.register_secret_surprise(text,uuid,uuid,uuid,uuid,text,text,timestamptz,text,text,text),
  app_internal.read_secret_surprise(text,uuid),app_internal.list_secret_surprises(text),
  app_internal.cancel_secret_surprise(text,uuid) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS(SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.register_secret_surprise(text,uuid,uuid,uuid,uuid,text,text,timestamptz,text,text,text),
      app_internal.read_secret_surprise(text,uuid),app_internal.list_secret_surprises(text),
      app_internal.cancel_secret_surprise(text,uuid) TO ourspace_runtime;
  END IF;
END
$runtime$;
