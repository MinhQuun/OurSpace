CREATE FUNCTION app_internal.add_photobook_canvas_shape(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_element_id uuid,
  p_shape text,
  p_fill_color text,
  p_border_color text,
  p_border_width integer,
  p_opacity double precision,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_resource m10.resources%ROWTYPE;
  current_book m01.photobooks%ROWTYPE;
  page_resource m10.resources%ROWTYPE;
  current_page m01.pages%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  elements jsonb;
  updated_elements jsonb;
  book_revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version<1 OR p_element_id IS NULL
    OR p_shape IS NULL OR p_shape NOT IN ('rectangle','ellipse')
    OR p_fill_color IS NULL OR p_fill_color !~ '^#[0-9A-Fa-f]{6}$'
    OR p_border_color IS NULL OR p_border_color !~ '^#[0-9A-Fa-f]{6}$'
    OR p_border_width IS NULL OR p_border_width NOT BETWEEN 0 AND 24
    OR p_opacity IS NULL OR p_opacity NOT BETWEEN 0 AND 1
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook shape request' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_page_id,
    p_expected_page_version,p_element_id,p_shape,upper(p_fill_color),upper(p_border_color),
    p_border_width,p_opacity,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.canvas_shape.add' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook shape command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT r.* INTO book_resource FROM m10.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook shape denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM m01.photobooks b WHERE b.id=p_book_id AND b.status='draft' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook shape denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook shape denied' USING ERRCODE='42501'; END IF;

  SELECT r.* INTO page_resource FROM m10.resources r
    WHERE r.id=p_page_id AND r.module='M01' AND r.kind='page'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook shape denied' USING ERRCODE='42501'; END IF;
  SELECT p.* INTO current_page FROM m01.pages p WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook shape denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND current_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_page_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook shape denied' USING ERRCODE='42501'; END IF;
  IF current_page.version<>p_expected_page_version THEN
    RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001';
  END IF;

  elements:=coalesce(current_page.content->'elements','[]'::jsonb);
  IF jsonb_typeof(elements)<>'array' THEN RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE='22023'; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(elements) AS item(value)
    WHERE value->>'id'=p_element_id::text) THEN
    RAISE EXCEPTION 'photobook shape element already exists' USING ERRCODE='22023';
  END IF;
  updated_elements:=elements||jsonb_build_array(jsonb_build_object(
    'id',p_element_id,'type','shape','role','canvas','shape',p_shape,
    'fillColor',upper(p_fill_color),'borderColor',upper(p_border_color),
    'borderWidth',p_border_width,'opacity',p_opacity,
    'layout',jsonb_build_object('x',0.32,'y',0.34,'width',0.36,'height',0.24),
    'rotation',0));

  UPDATE m01.pages SET content=jsonb_set(current_page.content,'{elements}',updated_elements,true),
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_page_id;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1
    WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id IN (p_book_id,p_page_id);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.canvas_shape.add',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.canvas_shape.add',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.canvas.shape_added');
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.add_photobook_canvas_shape(text,uuid,uuid,uuid,bigint,uuid,text,text,text,integer,double precision,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.add_photobook_canvas_shape(text,uuid,uuid,uuid,bigint,uuid,text,text,text,integer,double precision,boolean)
  TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.add_photobook_canvas_shape(text,uuid,uuid,uuid,bigint,uuid,text,text,text,integer,double precision,boolean)
      TO ourspace_runtime;
  END IF;
END $$;

CREATE FUNCTION app_internal.set_photobook_canvas_shape_style(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_element_id uuid,
  p_fill_color text,
  p_border_color text,
  p_border_width integer,
  p_opacity double precision,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_resource m10.resources%ROWTYPE;
  current_book m01.photobooks%ROWTYPE;
  page_resource m10.resources%ROWTYPE;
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
    OR p_fill_color IS NULL OR p_fill_color !~ '^#[0-9A-Fa-f]{6}$'
    OR p_border_color IS NULL OR p_border_color !~ '^#[0-9A-Fa-f]{6}$'
    OR p_border_width IS NULL OR p_border_width NOT BETWEEN 0 AND 24
    OR p_opacity IS NULL OR p_opacity NOT BETWEEN 0 AND 1
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook shape style request' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_page_id,
    p_expected_page_version,p_element_id,upper(p_fill_color),upper(p_border_color),
    p_border_width,p_opacity,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.canvas_shape.style' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook shape style command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT r.* INTO book_resource FROM m10.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook shape style denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM m01.photobooks b WHERE b.id=p_book_id AND b.status='draft' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook shape style denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook shape style denied' USING ERRCODE='42501'; END IF;

  SELECT r.* INTO page_resource FROM m10.resources r
    WHERE r.id=p_page_id AND r.module='M01' AND r.kind='page'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook shape style denied' USING ERRCODE='42501'; END IF;
  SELECT p.* INTO current_page FROM m01.pages p WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook shape style denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND current_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_page_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'photobook shape style denied' USING ERRCODE='42501'; END IF;
  IF current_page.version<>p_expected_page_version THEN
    RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001';
  END IF;

  elements:=coalesce(current_page.content->'elements','[]'::jsonb);
  IF jsonb_typeof(elements)<>'array' THEN RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE='22023'; END IF;
  SELECT count(*)::integer INTO target_count FROM jsonb_array_elements(elements) AS item(value)
    WHERE value->>'id'=p_element_id::text AND value->>'type'='shape'
      AND value->>'role'='canvas' AND coalesce(value->>'locked','false')<>'true';
  IF target_count<>1 THEN RAISE EXCEPTION 'photobook shape style unavailable' USING ERRCODE='42501'; END IF;
  SELECT coalesce(jsonb_agg(CASE WHEN value->>'id'=p_element_id::text THEN value || jsonb_build_object(
      'fillColor',upper(p_fill_color),'borderColor',upper(p_border_color),
      'borderWidth',p_border_width,'opacity',p_opacity
    ) ELSE value END ORDER BY ord),'[]'::jsonb)
    INTO updated_elements FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(value,ord);

  UPDATE m01.pages SET content=jsonb_set(current_page.content,'{elements}',updated_elements,true),
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_page_id;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1
    WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id IN (p_book_id,p_page_id);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.canvas_shape.style',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.canvas_shape.style',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.canvas.shape_styled');
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.set_photobook_canvas_shape_style(text,uuid,uuid,uuid,bigint,uuid,text,text,integer,double precision,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.set_photobook_canvas_shape_style(text,uuid,uuid,uuid,bigint,uuid,text,text,integer,double precision,boolean)
  TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.set_photobook_canvas_shape_style(text,uuid,uuid,uuid,bigint,uuid,text,text,integer,double precision,boolean)
      TO ourspace_runtime;
  END IF;
END $$;
