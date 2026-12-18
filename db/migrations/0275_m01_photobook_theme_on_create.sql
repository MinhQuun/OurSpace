-- M01 PB-02: persist a supported Book theme as part of the create command.
ALTER TABLE photobooks.photobooks
  ADD COLUMN theme text NOT NULL DEFAULT 'classic'
  CHECK (theme IN ('classic', 'warm', 'minimal'));

CREATE FUNCTION app_internal.register_photobook_with_theme(
  p_session_hash text,
  p_command uuid,
  p_title text,
  p_description text,
  p_orientation text,
  p_theme text
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_id uuid;
  page_id uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_title IS NULL OR p_orientation IS NULL
    OR p_theme IS NULL THEN
    RAISE EXCEPTION 'invalid photobook registration' USING ERRCODE='22023';
  END IF;
  IF length(btrim(p_title)) < 1 OR p_orientation NOT IN ('portrait', 'landscape')
    OR p_theme NOT IN ('classic', 'warm', 'minimal') THEN
    RAISE EXCEPTION 'invalid photobook fields' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text, 0));
  fingerprint := encode(sha256(convert_to(jsonb_build_array(
    p_title, p_description, p_orientation, p_theme
  )::text, 'UTF8')), 'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module <> 'M01' OR prior.action <> 'photobook.register.theme'
      OR prior.request_hash <> fingerprint THEN
      RAISE EXCEPTION 'photobook command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  book_id := gen_random_uuid();
  page_id := gen_random_uuid();
  INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (book_id, 'M01', 'photobook', actor, 'standard');
  INSERT INTO photobooks.photobooks(id, owner_id, title, description, orientation, theme)
    VALUES (book_id, actor, btrim(p_title), p_description, p_orientation, p_theme);
  INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (page_id, 'M01', 'page', actor, 'standard');
  INSERT INTO photobooks.pages(id, book_id, owner_id, page_order, title)
    VALUES (page_id, book_id, actor, 1, 'Page 1');

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.register.theme', fingerprint, book_id);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.register', book_id);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', book_id, 1, 'photobook.registered');
  RETURN book_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.register_photobook_with_theme(text,uuid,text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.register_photobook_with_theme(text,uuid,text,text,text,text) TO ourspace_runtime;
