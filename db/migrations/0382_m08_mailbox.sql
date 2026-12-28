-- M08 D07–09. A correction is a separate private draft, never a new
-- revision of an already delivered letter. Resolve both links on each read.
ALTER TABLE special_moments.love_letters
  ADD COLUMN previous_id uuid REFERENCES special_moments.love_letters(id) ON DELETE RESTRICT,
  ADD COLUMN anniversary_id uuid;

CREATE FUNCTION app_internal.m08_compose(p_session text,p_command uuid,p_id uuid,p_title text,p_body text,
  p_previous uuid,p_anniversary uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL
    OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 200
    OR p_body IS NULL OR length(p_body)>30000 THEN
    RAISE EXCEPTION 'invalid letter' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,btrim(p_title),p_body,p_previous,p_anniversary)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'letter.create' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'letter command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF p_previous IS NOT NULL AND NOT EXISTS (
    SELECT FROM special_moments.love_letters l
    JOIN app_internal.m08_partner(actor) p ON p.partner_id=l.recipient_id
    WHERE l.id=p_previous AND l.state='delivered' AND l.author_id=actor
      AND app_internal.can_read_resource(p_session,l.id)
  ) THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  IF p_anniversary IS NOT NULL AND NOT EXISTS (
    SELECT FROM app_internal.list_anniversaries(p_session) a WHERE a.id=p_anniversary
  ) THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
    VALUES(p_id,'M08','letter',actor,'standard');
  INSERT INTO special_moments.love_letters(id,author_id,title,state,previous_id,anniversary_id)
    VALUES(p_id,actor,btrim(p_title),'draft',p_previous,p_anniversary);
  INSERT INTO special_moments.letter_revisions(letter_id,revision,title,body,created_by)
    VALUES(p_id,1,btrim(p_title),p_body,actor);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','letter.create',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'letter.create',p_id);
  RETURN p_id;
END $$;

CREATE FUNCTION app_internal.m08_schedule_letter(p_session text,p_command uuid,p_id uuid,p_recipient uuid,
  p_scheduled_at timestamptz,p_timezone text,p_version bigint)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  item special_moments.love_letters%ROWTYPE; pair record;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_recipient IS NULL OR p_recipient=actor
    OR p_scheduled_at IS NULL OR NOT isfinite(p_scheduled_at) OR p_version IS NULL
    OR p_timezone IS NULL OR NOT EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=p_timezone) THEN
    RAISE EXCEPTION 'invalid letter schedule' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,p_recipient,
    extract(epoch FROM p_scheduled_at),p_timezone,p_version)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'letter.schedule' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'letter command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO item FROM special_moments.love_letters WHERE id=p_id AND author_id=actor FOR UPDATE;
  IF NOT FOUND OR item.state<>'draft' THEN RAISE EXCEPTION 'letter not schedulable' USING ERRCODE='42501'; END IF;
  IF item.version<>p_version THEN RAISE EXCEPTION 'stale' USING ERRCODE='40001'; END IF;
  IF p_scheduled_at<=app_internal.m08_now() THEN
    RAISE EXCEPTION 'invalid time' USING ERRCODE='22023';
  END IF;
  SELECT * INTO pair FROM app_internal.m08_partner(actor);
  IF NOT FOUND OR pair.partner_id<>p_recipient OR
    app_internal.lock_active_space_write(p_session,pair.space_id) IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'letter recipient denied' USING ERRCODE='42501';
  END IF;
  UPDATE special_moments.love_letters
    SET recipient_id=p_recipient,space_id=pair.space_id,scheduled_at=p_scheduled_at,timezone=p_timezone,
        state='scheduled',version=version+1,updated_at=clock_timestamp()
    WHERE id=p_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','letter.schedule',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'letter.schedule',p_id);
  RETURN p_id;
END $$;

CREATE FUNCTION app_internal.m08_followup_guard() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF NEW.previous_id IS NOT NULL AND NEW.recipient_id IS NOT NULL AND NOT EXISTS (
    SELECT FROM special_moments.love_letters l WHERE l.id=NEW.previous_id
      AND l.state='delivered' AND l.author_id=NEW.author_id AND l.recipient_id=NEW.recipient_id
  ) THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER m08_followup_guard BEFORE UPDATE OF recipient_id,state ON special_moments.love_letters
  FOR EACH ROW EXECUTE FUNCTION app_internal.m08_followup_guard();

-- Only the explicit open RPC serves a recipient's text. Even after opening,
-- no receipt or private archive field is returned to the author.
CREATE FUNCTION app_internal.m08_mailbox(h text)
RETURNS TABLE(id uuid,role text,title text,body text,state text,recipient_id uuid,author_id uuid,
  scheduled_at timestamptz,timezone text,delivered_at timestamptz,opened_at timestamptz,
  archived_at timestamptz,revision bigint,version bigint,created_at timestamptz,
  previous_id uuid,anniversary_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  WITH me AS (SELECT app_internal.session_actor(h) actor)
  SELECT l.id,CASE WHEN l.author_id=me.actor THEN 'author' ELSE 'recipient' END,
    r.title,CASE WHEN l.author_id=me.actor THEN r.body END,l.state,l.recipient_id,l.author_id,
    l.scheduled_at,l.timezone,l.delivered_at,s.opened_at,s.archived_at,r.revision,l.version,l.created_at,
    CASE WHEN app_internal.can_read_resource(h,l.previous_id) THEN l.previous_id END,a.id
  FROM me CROSS JOIN special_moments.love_letters l
  JOIN LATERAL (SELECT v.title,v.body,v.revision FROM special_moments.letter_revisions v
    WHERE v.letter_id=l.id AND (l.delivered_revision IS NULL OR v.revision=l.delivered_revision)
    ORDER BY v.revision DESC LIMIT 1) r ON true
  LEFT JOIN special_moments.letter_recipient_state s ON s.letter_id=l.id AND s.recipient_id=me.actor
  LEFT JOIN app_internal.list_anniversaries(h) a ON a.id=l.anniversary_id
  WHERE (l.author_id=me.actor OR (l.recipient_id=me.actor AND l.state='delivered' AND s.letter_id IS NOT NULL))
    AND app_internal.can_read_resource(h,l.id)
  ORDER BY l.created_at DESC,l.id
$$;

REVOKE ALL ON FUNCTION app_internal.m08_mailbox(text),
  app_internal.m08_followup_guard(),
  app_internal.m08_compose(text,uuid,uuid,text,text,uuid,uuid),
  app_internal.m08_schedule_letter(text,uuid,uuid,uuid,timestamptz,text,bigint) FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.list_letters(text),
      app_internal.create_letter(text,uuid,uuid,text,text),
      app_internal.schedule_letter(text,uuid,uuid,uuid,timestamptz,text) FROM ourspace_runtime;
  END IF;
END $$;
