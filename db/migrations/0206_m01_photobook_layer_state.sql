CREATE FUNCTION app_internal.enforce_photobook_locked_elements()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  old_item record;
  new_element jsonb;
  new_ordinal bigint;
  new_count integer;
  item record;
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
      WITH ORDINALITY AS element(value,ordinality)
    WHERE value->>'locked'='true'
  LOOP
    SELECT count(*)::integer,min(ordinality)::bigint,(array_agg(value ORDER BY ordinality))[1]
      INTO new_count,new_ordinal,new_element
      FROM jsonb_array_elements(coalesce(NEW.content->'elements','[]'::jsonb))
        WITH ORDINALITY AS element(value,ordinality)
      WHERE value->>'id'=old_item.value->>'id';
    IF new_count<>1 OR new_ordinal<>old_item.ordinality
      OR (old_item.value-'locked'-'hidden') IS DISTINCT FROM (new_element-'locked'-'hidden') THEN
      RAISE EXCEPTION 'photobook element is locked' USING ERRCODE='42501';
    END IF;
  END LOOP;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER photobook_pages_enforce_locked_elements
BEFORE UPDATE OF content ON m01.pages
FOR EACH ROW EXECUTE FUNCTION app_internal.enforce_photobook_locked_elements();
REVOKE ALL ON FUNCTION app_internal.enforce_photobook_locked_elements() FROM PUBLIC;

CREATE FUNCTION app_internal.set_photobook_page_element_state(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_element_id uuid,
  p_hidden boolean,
  p_locked boolean,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_resource m10.resources%ROWTYPE;
  page_resource m10.resources%ROWTYPE;
  current_book m01.photobooks%ROWTYPE;
  current_page m01.pages%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  elements jsonb;
  updated_elements jsonb;
  target_count integer;
  book_revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version<1 OR p_element_id IS NULL
    OR p_hidden IS NULL OR p_locked IS NULL OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook element state request' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_page_id,p_expected_page_version,
    p_element_id,p_hidden,p_locked,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.element_state' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook element state command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT r.* INTO book_resource FROM m10.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook element state denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM m01.photobooks b
    WHERE b.id=p_book_id AND b.status='draft' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook element state denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook element state denied' USING ERRCODE='42501'; END IF;

  SELECT r.* INTO page_resource FROM m10.resources r
    WHERE r.id=p_page_id AND r.module='M01' AND r.kind='page'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook element state denied' USING ERRCODE='42501'; END IF;
  SELECT p.* INTO current_page FROM m01.pages p
    WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook element state denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND current_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_page_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook element state denied' USING ERRCODE='42501'; END IF;
  IF current_page.version<>p_expected_page_version THEN
    RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001';
  END IF;

  elements:=coalesce(current_page.content->'elements','[]'::jsonb);
  IF jsonb_typeof(elements)<>'array' THEN
    RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE='22023';
  END IF;
  SELECT count(*)::integer INTO target_count FROM jsonb_array_elements(elements) AS item(value)
    WHERE value->>'id'=p_element_id::text AND value->>'type' IN ('text','image');
  IF target_count<>1 THEN RAISE EXCEPTION 'photobook element state unavailable' USING ERRCODE='42501'; END IF;
  SELECT coalesce(jsonb_agg(CASE WHEN value->>'id'=p_element_id::text
      THEN jsonb_set(jsonb_set(value,'{hidden}',to_jsonb(p_hidden),true),'{locked}',to_jsonb(p_locked),true)
      ELSE value END ORDER BY ordinality),'[]'::jsonb)
    INTO updated_elements FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(value,ordinality);

  UPDATE m01.pages SET content=jsonb_set(current_page.content,'{elements}',updated_elements,true),
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_page_id;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1
    WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id IN (p_book_id,p_page_id);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.element_state',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.element_state',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.element_state_updated');
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.set_photobook_page_element_state(text,uuid,uuid,uuid,bigint,uuid,boolean,boolean,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.set_photobook_page_element_state(text,uuid,uuid,uuid,bigint,uuid,boolean,boolean,boolean)
  TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.set_photobook_page_element_state(text,uuid,uuid,uuid,bigint,uuid,boolean,boolean,boolean)
      TO ourspace_runtime;
  END IF;
END $$;

CREATE FUNCTION app_internal.filter_hidden_photobook_layers()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  SELECT coalesce(jsonb_agg(CASE WHEN jsonb_typeof(page.value->'content')='object'
      AND jsonb_typeof(page.value->'content'->'elements')='array'
    THEN jsonb_set(page.value,'{content,elements}',
      coalesce((SELECT jsonb_agg(element.value ORDER BY element.ordinality)
        FROM jsonb_array_elements(page.value->'content'->'elements') WITH ORDINALITY AS element(value,ordinality)
        WHERE element.value->'hidden' IS DISTINCT FROM 'true'::jsonb),'[]'::jsonb),true)
    ELSE page.value END ORDER BY page.ordinality),'[]'::jsonb)
    INTO NEW.pages
    FROM jsonb_array_elements(NEW.pages) WITH ORDINALITY AS page(value,ordinality);
  RETURN NEW;
END;
$function$;
CREATE TRIGGER photobook_publications_filter_hidden_layers
BEFORE INSERT ON m01.photobook_publications
FOR EACH ROW EXECUTE FUNCTION app_internal.filter_hidden_photobook_layers();
REVOKE ALL ON FUNCTION app_internal.filter_hidden_photobook_layers() FROM PUBLIC;
