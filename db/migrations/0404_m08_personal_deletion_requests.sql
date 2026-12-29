-- DEC-01.A4/A5. Intake and private status only. No runtime role may
-- approve a request, cancel a joint work or alter a retention schedule.
CREATE TABLE special_moments.deletion_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  requester_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  media_id uuid,
  state text NOT NULL DEFAULT 'requested' CHECK (state IN ('requested','under_review',
    'approved','rejected','partially_approved','processing','completed','failed')),
  requested_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE special_moments.deletion_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.deletion_requests FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.deletion_requests FROM PUBLIC;
CREATE UNIQUE INDEX m08_one_pending_deletion ON special_moments.deletion_requests
  (requester_id,media_id) NULLS NOT DISTINCT
  WHERE state NOT IN ('rejected','completed','failed');

CREATE FUNCTION app_internal.m08_deletion_transition()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF TG_OP='INSERT' THEN
    IF NEW.state='requested' THEN RETURN NEW; END IF;
  ELSIF (NEW.id,NEW.requester_id,NEW.media_id,NEW.requested_at) IS NOT DISTINCT FROM
      (OLD.id,OLD.requester_id,OLD.media_id,OLD.requested_at) AND (
    (OLD.state='requested' AND NEW.state='under_review')
    OR (OLD.state='under_review' AND NEW.state IN ('approved','partially_approved','rejected'))
    OR (OLD.state IN ('approved','partially_approved') AND NEW.state='processing')
    OR (OLD.state='processing' AND NEW.state IN ('completed','failed'))
  ) THEN
    NEW.updated_at:=clock_timestamp();
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'invalid transition' USING ERRCODE='23514';
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_deletion_transition() FROM PUBLIC;
CREATE TRIGGER guard_m08_deletion BEFORE INSERT OR UPDATE ON special_moments.deletion_requests
  FOR EACH ROW EXECUTE FUNCTION app_internal.m08_deletion_transition();

-- NULL media means the requester's personal data across M08, including
-- their contributions. Neither scope tests whether a sealed reference exists.
CREATE FUNCTION app_internal.m08_request_deletion(h text,cmd uuid,media uuid,confirmed boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); prior app_internal.command_receipts%ROWTYPE;
  fingerprint text; ticket uuid;
BEGIN
  IF actor IS NULL OR cmd IS NULL OR confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||cmd::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(media)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'deletion.request' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF media IS NOT NULL AND NOT EXISTS (
    SELECT FROM account_platform.resources WHERE id=media AND module='M02'
      AND kind='media' AND owner_id=actor
  ) THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('m08.deletion:'||actor::text,0));
  SELECT id INTO ticket FROM special_moments.deletion_requests
    WHERE requester_id=actor AND media_id IS NOT DISTINCT FROM media
      AND state NOT IN ('rejected','completed','failed') FOR UPDATE;
  IF NOT FOUND THEN
    INSERT INTO special_moments.deletion_requests(requester_id,media_id)
      VALUES(actor,media) RETURNING id INTO ticket;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M08','deletion.request',fingerprint,ticket);
  PERFORM app_internal.m08_audit(actor,cmd,'deletion.request',ticket);
  RETURN ticket;
END $$;

CREATE FUNCTION app_internal.m08_deletion_status(h text)
RETURNS TABLE(id uuid,scope text,state text,requested_at timestamptz,updated_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT d.id, CASE WHEN d.media_id IS NULL THEN 'personal' ELSE 'media' END,
    d.state,d.requested_at,d.updated_at
  FROM special_moments.deletion_requests d
  WHERE d.requester_id=app_internal.session_actor(h)
  ORDER BY d.requested_at DESC,d.id DESC
$$;

CREATE FUNCTION app_internal.m08_deletion_media(h text,term text)
RETURNS TABLE(id uuid,title text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT m.id,m.title FROM media_library.media m
  JOIN account_platform.resources r ON r.id=m.id AND r.module='M02' AND r.kind='media'
    AND r.owner_id=app_internal.session_actor(h) AND r.deleted_at IS NULL
  WHERE length(btrim(term)) BETWEEN 1 AND 100 AND strpos(lower(m.title),lower(btrim(term)))>0
  ORDER BY m.title,m.id LIMIT 20
$$;
REVOKE ALL ON FUNCTION app_internal.m08_request_deletion(text,uuid,uuid,boolean),
  app_internal.m08_deletion_status(text),app_internal.m08_deletion_media(text,text) FROM PUBLIC;
