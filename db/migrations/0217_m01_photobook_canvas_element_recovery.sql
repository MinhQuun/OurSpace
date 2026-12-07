CREATE TABLE app_internal.photobook_canvas_element_recovery (
  delete_command_id uuid PRIMARY KEY,
  actor_id uuid NOT NULL,
  book_id uuid NOT NULL REFERENCES m01.photobooks(id) ON DELETE CASCADE,
  page_id uuid NOT NULL REFERENCES m01.pages(id) ON DELETE CASCADE,
  element_id uuid NOT NULL,
  element_payload jsonb NOT NULL,
  element_ordinal bigint NOT NULL CHECK (element_ordinal > 0),
  expires_at timestamptz NOT NULL
);
ALTER TABLE app_internal.photobook_canvas_element_recovery ENABLE ROW LEVEL SECURITY;
ALTER TABLE app_internal.photobook_canvas_element_recovery FORCE ROW LEVEL SECURITY;
REVOKE ALL ON app_internal.photobook_canvas_element_recovery FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE ALL ON app_internal.photobook_canvas_element_recovery FROM ourspace_runtime;
  END IF;
END $$;

-- Removing a different layer shifts array ordinals. Preserve a locked layer's
-- relative position among surviving layers instead of pinning its absolute index.
CREATE OR REPLACE FUNCTION app_internal.enforce_photobook_locked_elements()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $function$
DECLARE old_item record; new_element jsonb; new_ordinal bigint; expected_ordinal bigint;
  new_count integer; item record;
BEGIN
  IF jsonb_typeof(coalesce(NEW.content->'elements','[]'::jsonb))<>'array' THEN
    RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE='22023';
  END IF;
  FOR item IN SELECT value FROM jsonb_array_elements(coalesce(NEW.content->'elements','[]'::jsonb)) AS element(value)
  LOOP
    IF (item.value ? 'hidden' AND jsonb_typeof(item.value->'hidden')<>'boolean')
      OR (item.value ? 'locked' AND jsonb_typeof(item.value->'locked')<>'boolean') THEN
      RAISE EXCEPTION 'invalid photobook element state' USING ERRCODE='22023';
    END IF;
  END LOOP;
  FOR old_item IN
    SELECT value,ordinality FROM jsonb_array_elements(coalesce(OLD.content->'elements','[]'::jsonb))
      WITH ORDINALITY AS element(value,ordinality) WHERE value->>'locked'='true'
  LOOP
    SELECT count(*)::integer,min(ordinality)::bigint,(array_agg(value ORDER BY ordinality))[1]
      INTO new_count,new_ordinal,new_element
      FROM jsonb_array_elements(coalesce(NEW.content->'elements','[]'::jsonb))
        WITH ORDINALITY AS element(value,ordinality) WHERE value->>'id'=old_item.value->>'id';
    SELECT count(*)::bigint+1 + (
        SELECT count(*)::bigint FROM app_internal.photobook_canvas_element_recovery recovery
        WHERE recovery.page_id=OLD.id AND recovery.expires_at>clock_timestamp()
          AND recovery.element_ordinal<old_item.ordinality
          AND EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(NEW.content->'elements','[]'::jsonb)) AS restored(value)
            WHERE restored.value->>'id'=recovery.element_id::text)
      ) INTO expected_ordinal
      FROM jsonb_array_elements(coalesce(OLD.content->'elements','[]'::jsonb))
        WITH ORDINALITY AS old_element(value,ordinality)
      WHERE old_element.ordinality<old_item.ordinality
        AND EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(NEW.content->'elements','[]'::jsonb)) AS current(value)
          WHERE current.value->>'id'=old_element.value->>'id');
    IF new_count<>1 OR new_ordinal<>expected_ordinal
      OR (old_item.value-'locked'-'hidden') IS DISTINCT FROM (new_element-'locked'-'hidden') THEN
      RAISE EXCEPTION 'photobook element is locked' USING ERRCODE='42501';
    END IF;
  END LOOP;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.enforce_photobook_locked_elements() FROM PUBLIC;

CREATE FUNCTION app_internal.delete_photobook_canvas_element(
  p_session_hash text,p_command uuid,p_book_id uuid,p_page_id uuid,
  p_expected_page_version bigint,p_element_id uuid,p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid; book_resource m10.resources%ROWTYPE; page_resource m10.resources%ROWTYPE;
  current_book m01.photobooks%ROWTYPE; current_page m01.pages%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE; fingerprint text; elements jsonb;
  element jsonb; element_ordinal bigint; element_count integer; updated_elements jsonb; book_revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version<1 OR p_element_id IS NULL
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook canvas deletion' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_page_id,
    p_expected_page_version,p_element_id,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.canvas_element.delete' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook canvas deletion command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;
  DELETE FROM app_internal.photobook_canvas_element_recovery WHERE expires_at<=clock_timestamp();
  SELECT r.* INTO book_resource FROM m10.resources r WHERE r.id=p_book_id AND r.module='M01'
    AND r.kind='photobook' AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook canvas deletion denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM m01.photobooks b WHERE b.id=p_book_id AND b.status='draft' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook canvas deletion denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
      AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook canvas deletion denied' USING ERRCODE='42501'; END IF;
  SELECT r.* INTO page_resource FROM m10.resources r WHERE r.id=p_page_id AND r.module='M01'
    AND r.kind='page' AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook canvas deletion denied' USING ERRCODE='42501'; END IF;
  SELECT p.* INTO current_page FROM m01.pages p WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook canvas deletion denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND current_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_page_id AND g.grantee_id=actor AND g.role='editor'
      AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook canvas deletion denied' USING ERRCODE='42501'; END IF;
  IF current_page.version<>p_expected_page_version THEN RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001'; END IF;
  elements:=coalesce(current_page.content->'elements','[]'::jsonb);
  IF jsonb_typeof(elements)<>'array' THEN RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE='22023'; END IF;
  SELECT count(*)::integer INTO element_count FROM jsonb_array_elements(elements) AS item(value)
    WHERE value->>'id'=p_element_id::text;
  IF element_count<>1 THEN RAISE EXCEPTION 'photobook canvas element unavailable' USING ERRCODE='42501'; END IF;
  SELECT value,ordinality INTO element,element_ordinal FROM jsonb_array_elements(elements) WITH ORDINALITY
    AS item(value,ordinality) WHERE value->>'id'=p_element_id::text;
  IF (element->>'type' NOT IN ('text','sticker','shape'))
    OR (element->>'type'='text' AND element->>'role' IS DISTINCT FROM 'canvas')
    OR (element->>'type'='sticker' AND element->>'role' IS NOT NULL AND element->>'role'<>'canvas')
    OR (element->>'type'='shape' AND element->>'role' IS DISTINCT FROM 'canvas') THEN
    RAISE EXCEPTION 'photobook canvas element unavailable' USING ERRCODE='42501';
  END IF;
  IF element->>'locked'='true' THEN RAISE EXCEPTION 'photobook canvas element locked' USING ERRCODE='42501'; END IF;
  INSERT INTO app_internal.photobook_canvas_element_recovery
    (delete_command_id,actor_id,book_id,page_id,element_id,element_payload,element_ordinal,expires_at)
    VALUES(p_command,actor,p_book_id,p_page_id,p_element_id,element,element_ordinal,clock_timestamp()+interval '30 minutes');
  SELECT coalesce(jsonb_agg(value ORDER BY ordinality),'[]'::jsonb) INTO updated_elements
    FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(value,ordinality)
    WHERE ordinality<>element_ordinal;
  UPDATE m01.pages SET content=jsonb_set(current_page.content,'{elements}',updated_elements,true),
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_page_id;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1 WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id IN (p_book_id,p_page_id);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.canvas_element.delete',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.canvas_element.delete',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.canvas_element_deleted');
  RETURN p_page_id;
END;
$function$;

CREATE FUNCTION app_internal.restore_photobook_canvas_element(
  p_session_hash text,p_command uuid,p_book_id uuid,p_page_id uuid,
  p_expected_page_version bigint,p_delete_command_id uuid,p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid; book_resource m10.resources%ROWTYPE; page_resource m10.resources%ROWTYPE;
  current_book m01.photobooks%ROWTYPE; current_page m01.pages%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE; recovery app_internal.photobook_canvas_element_recovery%ROWTYPE;
  fingerprint text; elements jsonb; updated_elements jsonb; book_revision bigint; element_count integer;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL OR p_delete_command_id IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version<1 OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook canvas restore' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_page_id,p_expected_page_version,
    p_delete_command_id,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.canvas_element.restore' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook canvas restore command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;
  DELETE FROM app_internal.photobook_canvas_element_recovery WHERE expires_at<=clock_timestamp();
  SELECT r.* INTO book_resource FROM m10.resources r WHERE r.id=p_book_id AND r.module='M01'
    AND r.kind='photobook' AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook canvas restore denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM m01.photobooks b WHERE b.id=p_book_id AND b.status='draft' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook canvas restore denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
      AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook canvas restore denied' USING ERRCODE='42501'; END IF;
  SELECT r.* INTO page_resource FROM m10.resources r WHERE r.id=p_page_id AND r.module='M01'
    AND r.kind='page' AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook canvas restore denied' USING ERRCODE='42501'; END IF;
  SELECT p.* INTO current_page FROM m01.pages p WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook canvas restore denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND current_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_page_id AND g.grantee_id=actor AND g.role='editor'
      AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook canvas restore denied' USING ERRCODE='42501'; END IF;
  IF current_page.version<>p_expected_page_version THEN RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001'; END IF;
  SELECT * INTO recovery FROM app_internal.photobook_canvas_element_recovery r
    WHERE r.delete_command_id=p_delete_command_id AND r.actor_id=actor AND r.book_id=p_book_id
      AND r.page_id=p_page_id AND r.expires_at>clock_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook canvas restore expired' USING ERRCODE='42501'; END IF;
  elements:=coalesce(current_page.content->'elements','[]'::jsonb);
  IF jsonb_typeof(elements)<>'array' THEN RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE='22023'; END IF;
  SELECT count(*)::integer INTO element_count FROM jsonb_array_elements(elements) AS item(value)
    WHERE value->>'id'=recovery.element_id::text;
  IF element_count<>0 THEN RAISE EXCEPTION 'photobook canvas element already exists' USING ERRCODE='40001'; END IF;
  SELECT coalesce(jsonb_agg(value ORDER BY position),'[]'::jsonb) INTO updated_elements
    FROM (SELECT value,ordinality+CASE WHEN ordinality>=recovery.element_ordinal THEN 1 ELSE 0 END AS position
        FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(value,ordinality)
      UNION ALL SELECT recovery.element_payload,recovery.element_ordinal) AS merged;
  UPDATE m01.pages SET content=jsonb_set(current_page.content,'{elements}',updated_elements,true),
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_page_id;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1 WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id IN (p_book_id,p_page_id);
  DELETE FROM app_internal.photobook_canvas_element_recovery WHERE delete_command_id=p_delete_command_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.canvas_element.restore',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.canvas_element.restore',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.canvas_element_restored');
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.delete_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.restore_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.delete_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean) TO ourspace_owner;
GRANT EXECUTE ON FUNCTION app_internal.restore_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean) TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.delete_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.restore_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean) TO ourspace_runtime;
  END IF;
END $$;
