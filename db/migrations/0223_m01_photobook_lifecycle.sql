-- M01 Book archive and recoverable Trash lifecycle.
CREATE TABLE m01.photobook_trash_recoveries (
  trash_item_id uuid PRIMARY KEY REFERENCES m10.trashed_items(id) ON DELETE RESTRICT,
  book_id uuid NOT NULL REFERENCES m01.photobooks(id) ON DELETE RESTRICT,
  prior_status text NOT NULL CHECK (prior_status IN ('draft','published','archived')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  restored_at timestamptz
);

ALTER TABLE m01.photobook_trash_recoveries ENABLE ROW LEVEL SECURITY;
ALTER TABLE m01.photobook_trash_recoveries FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE m01.photobook_trash_recoveries FROM PUBLIC;

CREATE FUNCTION app_internal.set_photobook_archive(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_expected_version bigint,
  p_action text,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  current_book m01.photobooks%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  next_status text;
  next_version bigint;
  receipt_action text;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_expected_version IS NULL
    OR p_expected_version < 1 OR p_action NOT IN ('archive','restore')
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook archive request' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text, 0));
  receipt_action := 'photobook.' || CASE WHEN p_action='archive' THEN 'archive' ELSE 'archive.restore' END;
  fingerprint := encode(sha256(convert_to(
    jsonb_build_array(p_book_id,p_expected_version,p_action,p_confirmed)::text,'UTF8'
  )), 'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>receipt_action OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook archive command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  PERFORM 1 FROM m10.accounts WHERE id=actor AND state='active' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook archive denied' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM m10.sessions WHERE account_id=actor AND token_hash=p_session_hash
    AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook archive denied' USING ERRCODE='42501'; END IF;

  SELECT b.* INTO current_book
  FROM m01.photobooks b
  JOIN m10.resources r ON r.id=b.id
  WHERE b.id=p_book_id AND b.owner_id=actor AND r.owner_id=actor
    AND r.module='M01' AND r.kind='photobook' AND r.access_mode='standard'
    AND r.deleted_at IS NULL
  FOR UPDATE OF b,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook archive denied' USING ERRCODE='42501'; END IF;
  IF current_book.version<>p_expected_version THEN
    RAISE EXCEPTION 'stale photobook version' USING ERRCODE='40001';
  END IF;

  IF p_action='archive' THEN
    IF current_book.status NOT IN ('draft','published') THEN
      RAISE EXCEPTION 'photobook cannot be archived' USING ERRCODE='23505';
    END IF;
    next_status := 'archived';
  ELSE
    IF current_book.status<>'archived' THEN
      RAISE EXCEPTION 'photobook is not archived' USING ERRCODE='23505';
    END IF;
    next_status := CASE WHEN current_book.published_publication_id IS NULL THEN 'draft' ELSE 'published' END;
  END IF;

  UPDATE m01.photobooks SET status=next_status,updated_at=clock_timestamp(),version=version+1
    WHERE id=p_book_id RETURNING version INTO next_version;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01',receipt_action,fingerprint,p_book_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01',receipt_action,p_book_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,next_version,
      CASE WHEN p_action='archive' THEN 'photobook.archived' ELSE 'photobook.archive.restored' END);
  RETURN p_book_id;
END;
$function$;

CREATE FUNCTION app_internal.trash_photobook(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_expected_version bigint,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  current_book m01.photobooks%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  result_id uuid;
  next_version bigint;
  context_space uuid;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_expected_version IS NULL
    OR p_expected_version < 1 OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook trash request' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text, 0));
  fingerprint := encode(sha256(convert_to(
    jsonb_build_array(p_book_id,p_expected_version,p_confirmed)::text,'UTF8'
  )), 'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.trash' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook trash command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  PERFORM 1 FROM m10.accounts WHERE id=actor AND state='active' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook trash denied' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM m10.sessions WHERE account_id=actor AND token_hash=p_session_hash
    AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook trash denied' USING ERRCODE='42501'; END IF;

  SELECT b.* INTO current_book
  FROM m01.photobooks b
  JOIN m10.resources r ON r.id=b.id
  WHERE b.id=p_book_id AND b.owner_id=actor AND r.owner_id=actor
    AND r.module='M01' AND r.kind='photobook' AND r.access_mode='standard'
    AND r.deleted_at IS NULL AND b.status IN ('draft','published','archived')
  FOR UPDATE OF b,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook trash denied' USING ERRCODE='42501'; END IF;
  IF current_book.version<>p_expected_version THEN
    RAISE EXCEPTION 'stale photobook version' USING ERRCODE='40001';
  END IF;

  SELECT g.space_id INTO context_space FROM m10.resource_grants g
  WHERE g.resource_id=p_book_id AND g.revoked_at IS NULL ORDER BY g.space_id LIMIT 1;
  UPDATE m01.photobooks SET status='trashed',updated_at=clock_timestamp(),version=version+1
    WHERE id=p_book_id RETURNING version INTO next_version;
  UPDATE m10.resources SET deleted_at=clock_timestamp(),version=version+1 WHERE id=p_book_id;
  INSERT INTO m10.trashed_items(owner_id,space_id,source_module,source_type,source_id,title_key)
    VALUES(actor,context_space,'M01','photobook',p_book_id,current_book.title)
    RETURNING id INTO result_id;
  INSERT INTO m01.photobook_trash_recoveries(trash_item_id,book_id,prior_status)
    VALUES(result_id,p_book_id,current_book.status);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.trash',fingerprint,result_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.trash',p_book_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,next_version,'photobook.trashed');
  RETURN result_id;
END;
$function$;

CREATE FUNCTION app_internal.apply_photobook_trash_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  recovery m01.photobook_trash_recoveries%ROWTYPE;
  restored_status text;
  next_version bigint;
  transition_command uuid;
BEGIN
  IF OLD.source_module<>'M01' OR OLD.source_type<>'photobook' OR NEW.state=OLD.state THEN
    RETURN NEW;
  END IF;
  IF OLD.state<>'trashed' OR NEW.state NOT IN ('restored','purged') THEN
    RAISE EXCEPTION 'invalid photobook trash transition' USING ERRCODE='23505';
  END IF;

  SELECT * INTO recovery FROM m01.photobook_trash_recoveries r
  WHERE r.trash_item_id=OLD.id AND r.book_id=OLD.source_id AND r.restored_at IS NULL
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook trash recovery unavailable' USING ERRCODE='23505'; END IF;
  PERFORM 1 FROM m10.resources r WHERE r.id=OLD.source_id AND r.owner_id=OLD.owner_id
    AND r.module='M01' AND r.kind='photobook' AND r.deleted_at IS NOT NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook trash source unavailable' USING ERRCODE='23505'; END IF;
  PERFORM 1 FROM m01.photobooks b WHERE b.id=OLD.source_id AND b.owner_id=OLD.owner_id
    AND b.status='trashed' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook trash source unavailable' USING ERRCODE='23505'; END IF;

  IF NEW.state='purged' THEN
    RAISE EXCEPTION 'photobook purge requires domain retention cleanup' USING ERRCODE='23505';
  END IF;
  IF OLD.expires_at<=clock_timestamp() THEN
    RAISE EXCEPTION 'photobook trash restore expired' USING ERRCODE='23505';
  END IF;

  UPDATE m10.resources SET deleted_at=NULL,version=version+1
    WHERE id=OLD.source_id AND owner_id=OLD.owner_id;
  UPDATE m01.photobooks SET status=recovery.prior_status,updated_at=clock_timestamp(),version=version+1
    WHERE id=OLD.source_id RETURNING version INTO next_version;
  UPDATE m01.photobook_trash_recoveries SET restored_at=clock_timestamp()
    WHERE trash_item_id=OLD.id;
  transition_command:=gen_random_uuid();
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(OLD.owner_id,transition_command,'M01','photobook.trash.restore',
      encode(sha256(convert_to(jsonb_build_array(OLD.id,'restored')::text,'UTF8')),'hex'),OLD.source_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),OLD.owner_id,transition_command,'M01','photobook.trash.restore',OLD.source_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),OLD.owner_id,transition_command,'M01',OLD.source_id,next_version,'photobook.trash.restored');
  RETURN NEW;
END;
$function$;

CREATE TRIGGER apply_photobook_trash_transition
BEFORE UPDATE OF state ON m10.trashed_items
FOR EACH ROW EXECUTE FUNCTION app_internal.apply_photobook_trash_transition();

REVOKE ALL ON FUNCTION app_internal.set_photobook_archive(text,uuid,uuid,bigint,text,boolean),
  app_internal.trash_photobook(text,uuid,uuid,bigint,boolean),
  app_internal.apply_photobook_trash_transition() FROM PUBLIC;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.set_photobook_archive(text,uuid,uuid,bigint,text,boolean),
      app_internal.trash_photobook(text,uuid,uuid,bigint,boolean) TO ourspace_runtime;
  END IF;
END;
$runtime$;
