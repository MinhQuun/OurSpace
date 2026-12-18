-- M01 §6.5: copy a server-owned element into an explicitly selected Page.
-- The record also identifies the actor's inserted element for personal history.
CREATE TABLE photobooks.canvas_element_copies (
  command_id uuid PRIMARY KEY,
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  source_book_id uuid NOT NULL,
  source_page_id uuid NOT NULL,
  source_element_id uuid NOT NULL,
  book_id uuid NOT NULL REFERENCES photobooks.photobooks(id) ON DELETE CASCADE,
  page_id uuid NOT NULL REFERENCES photobooks.pages(id) ON DELETE CASCADE,
  element_id uuid NOT NULL,
  element_payload jsonb NOT NULL CHECK (jsonb_typeof(element_payload)='object'),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(page_id,element_id)
);
ALTER TABLE photobooks.canvas_element_copies ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON photobooks.canvas_element_copies FROM PUBLIC,ourspace_runtime;

CREATE FUNCTION app_internal.copy_photobook_canvas_element(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_element_id uuid,
  p_source_book_id uuid,
  p_source_page_id uuid,
  p_source_element_id uuid,
  p_expected_source_version bigint,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  v_actor uuid;
  v_session_expiry timestamptz;
  v_prior app_internal.command_receipts%ROWTYPE;
  v_replay boolean;
  v_fingerprint text;
  v_page photobooks.pages%ROWTYPE;
  v_source photobooks.pages%ROWTYPE;
  v_book photobooks.photobooks%ROWTYPE;
  v_resource account_platform.resources%ROWTYPE;
  v_source_resource account_platform.resources%ROWTYPE;
  v_element jsonb;
  v_elements jsonb;
  v_count integer;
  v_source_index integer;
  v_media uuid;
  v_variant uuid;
  v_media_owner uuid;
  v_revision bigint;
BEGIN
  v_actor := app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN RAISE EXCEPTION 'copy denied' USING ERRCODE='42501'; END IF;
  IF p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL OR p_element_id IS NULL
    OR p_source_book_id IS NULL OR p_source_page_id IS NULL OR p_source_element_id IS NULL
    OR p_element_id=p_source_element_id
    OR p_expected_page_version IS NULL OR p_expected_page_version<1
    OR p_expected_source_version IS NULL OR p_expected_source_version<1
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid copy' USING ERRCODE='22023';
  END IF;
  SELECT expires_at INTO v_session_expiry FROM account_platform.sessions
    WHERE token_hash=p_session_hash AND account_id=v_actor AND revoked_at IS NULL
      AND expires_at>clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'copy denied' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::text||':'||p_command::text,0));
  v_fingerprint := encode(sha256(convert_to(jsonb_build_array(
    p_book_id,p_page_id,p_expected_page_version,p_element_id,p_source_book_id,
    p_source_page_id,p_source_element_id,p_expected_source_version,p_confirmed
  )::text,'UTF8')),'hex');
  SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id=v_actor AND command_id=p_command;
  v_replay := FOUND;
  IF v_replay AND (v_prior.module<>'M01' OR v_prior.action<>'photobook.canvas_element.copy'
    OR v_prior.request_hash<>v_fingerprint) THEN
    RAISE EXCEPTION 'copy command conflict' USING ERRCODE='22023';
  END IF;

  -- Deterministic ordering also covers simultaneous opposite-direction copies.
  PERFORM 1 FROM account_platform.resources WHERE id IN (p_book_id,p_source_book_id)
    ORDER BY id FOR UPDATE;
  PERFORM 1 FROM photobooks.photobooks WHERE id IN (p_book_id,p_source_book_id)
    ORDER BY id FOR UPDATE;
  PERFORM 1 FROM account_platform.resources WHERE id IN (p_page_id,p_source_page_id)
    ORDER BY id FOR UPDATE;
  PERFORM 1 FROM photobooks.pages WHERE id IN (p_page_id,p_source_page_id)
    ORDER BY id FOR UPDATE;
  SELECT * INTO v_resource FROM account_platform.resources WHERE id=p_book_id
    AND module='M01' AND kind='photobook' AND deleted_at IS NULL AND access_mode='standard';
  IF NOT FOUND THEN RAISE EXCEPTION 'copy destination denied' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_source_resource FROM account_platform.resources WHERE id=p_source_book_id
    AND module='M01' AND kind='photobook' AND deleted_at IS NULL AND access_mode='standard';
  IF NOT FOUND THEN RAISE EXCEPTION 'copy source denied' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_book FROM photobooks.photobooks WHERE id=p_book_id AND status IN ('draft','published');
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM photobooks.photobooks
    WHERE id=p_source_book_id AND status IN ('draft','published')) THEN
    RAISE EXCEPTION 'copy book denied' USING ERRCODE='42501';
  END IF;
  SELECT p.* INTO v_page FROM photobooks.pages p JOIN account_platform.resources r ON r.id=p.id
    WHERE p.id=p_page_id AND p.book_id=p_book_id AND r.deleted_at IS NULL
      AND r.module='M01' AND r.kind='page' AND r.access_mode='standard';
  IF NOT FOUND THEN RAISE EXCEPTION 'copy destination denied' USING ERRCODE='42501'; END IF;
  SELECT p.* INTO v_source FROM photobooks.pages p JOIN account_platform.resources r ON r.id=p.id
    WHERE p.id=p_source_page_id AND p.book_id=p_source_book_id AND r.deleted_at IS NULL
      AND r.module='M01' AND r.kind='page' AND r.access_mode='standard';
  IF NOT FOUND THEN RAISE EXCEPTION 'copy source denied' USING ERRCODE='42501'; END IF;
  -- Draft source content is available only to its current Owner/Editor.
  IF EXISTS (
    SELECT 1 FROM (VALUES
      (p_book_id,p_page_id,v_resource.owner_id,v_page.access_mode),
      (p_source_book_id,p_source_page_id,v_source_resource.owner_id,v_source.access_mode)
    ) scope(book_id,page_id,owner_id,page_access)
    WHERE scope.owner_id<>v_actor AND (
      NOT EXISTS (SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=scope.book_id AND g.grantee_id=v_actor AND g.role='editor'
          AND g.revoked_at IS NULL AND s.state='active')
      OR (scope.page_access='private' AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
          JOIN account_platform.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=scope.page_id AND g.grantee_id=v_actor AND g.role='editor'
            AND g.revoked_at IS NULL AND s.state='active'))
    )
  ) THEN RAISE EXCEPTION 'copy access denied' USING ERRCODE='42501'; END IF;

  IF v_replay THEN
    SELECT element_payload INTO v_element FROM photobooks.canvas_element_copies
      WHERE command_id=p_command AND actor_id=v_actor;
    IF NOT FOUND THEN RAISE EXCEPTION 'copy receipt unavailable' USING ERRCODE='42501'; END IF;
  ELSE
    IF v_source.version<>p_expected_source_version OR v_page.version<>p_expected_page_version THEN
      RAISE EXCEPTION 'stale copy version' USING ERRCODE='40001';
    END IF;
    IF jsonb_typeof(v_source.content->'elements') IS DISTINCT FROM 'array' THEN
      RAISE EXCEPTION 'invalid copy source' USING ERRCODE='22023';
    END IF;
    SELECT count(*) INTO v_count FROM jsonb_array_elements(v_source.content->'elements') item
      WHERE item->>'id'=p_source_element_id::text;
    IF v_count<>1 THEN RAISE EXCEPTION 'copy source unavailable' USING ERRCODE='42501'; END IF;
    SELECT item,(position-1)::integer INTO v_element,v_source_index
      FROM jsonb_array_elements(v_source.content->'elements') WITH ORDINALITY AS source(item,position)
      WHERE item->>'id'=p_source_element_id::text;
    IF v_element->>'type' IS NULL OR v_element->>'type' NOT IN ('text','image','sticker','shape') THEN
      RAISE EXCEPTION 'unsupported copy source' USING ERRCODE='22023';
    END IF;
    -- Match getPhotobookCanvasElements: fallback positions depend on source index.
    -- Materialize effective geometry so inserting at a new index cannot move it.
    IF jsonb_typeof(v_element->'layout') IS DISTINCT FROM 'object' OR EXISTS (
      SELECT 1 FROM unnest(ARRAY['x','y','width','height']) coordinate
        WHERE jsonb_typeof(v_element->'layout'->coordinate) IS DISTINCT FROM 'number'
    ) THEN
      v_element := v_element || jsonb_build_object('layout',
        CASE v_element->>'type'
          WHEN 'text' THEN jsonb_build_object('x',0.08,'y',0.08+least(v_source_index,3)*0.16,'width',0.84,'height',0.16)
          WHEN 'image' THEN jsonb_build_object('x',0.1+(v_source_index%2)*0.06,'y',0.32+least(v_source_index,3)*0.05,'width',0.78,'height',0.52)
          WHEN 'sticker' THEN jsonb_build_object('x',0.82,'y',0.03,'width',0.13,'height',0.13)
          WHEN 'shape' THEN jsonb_build_object('x',0.32,'y',0.34,'width',0.36,'height',0.24)
        END);
    END IF;
    -- New text is an independent canvas box, never the source Page's live text slot.
    v_element := v_element || jsonb_build_object('id',p_element_id,'role','canvas');
  END IF;

  IF v_element->>'type'='image' THEN
    v_media := (v_element->>'mediaId')::uuid;
    v_variant := (v_element->>'variantId')::uuid;
    SELECT r.owner_id INTO v_media_owner FROM account_platform.resources r
      JOIN media_library.media m ON m.id=r.id
      WHERE r.id=v_media AND r.module='M02' AND r.kind='media'
        AND r.deleted_at IS NULL AND r.access_mode='standard'
        AND app_internal.can_read_resource(p_session_hash,r.id) FOR SHARE OF r;
    IF NOT FOUND THEN RAISE EXCEPTION 'copy media denied' USING ERRCODE='42501'; END IF;
    IF v_variant IS NOT NULL THEN
      PERFORM 1 FROM media_library.media_variants WHERE id=v_variant AND media_id=v_media
        AND state='ready' FOR SHARE;
      IF NOT FOUND THEN RAISE EXCEPTION 'copy variant unavailable' USING ERRCODE='42501'; END IF;
    END IF;
    -- Include the destination owner, even when only an Editor is inserting.
    IF EXISTS (
      SELECT 1 FROM (
        SELECT v_resource.owner_id AS id
        UNION SELECT g.grantee_id FROM account_platform.resource_grants g
          JOIN account_platform.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=CASE WHEN v_page.access_mode='private' THEN p_page_id ELSE p_book_id END
            AND g.role IN ('viewer','commenter','editor') AND g.revoked_at IS NULL AND s.state='active'
      ) audience
      WHERE audience.id<>v_media_owner AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
          JOIN account_platform.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=v_media AND g.grantee_id=audience.id
            AND g.role IN ('viewer','commenter','editor') AND g.revoked_at IS NULL AND s.state='active'
      )
    ) THEN RAISE EXCEPTION 'copy media audience denied' USING ERRCODE='42501'; END IF;
  END IF;
  IF v_session_expiry<=clock_timestamp() THEN
    RAISE EXCEPTION 'copy session expired' USING ERRCODE='42501';
  END IF;
  IF v_replay THEN RETURN v_prior.result_ref; END IF;
  v_elements := coalesce(v_page.content->'elements','[]'::jsonb);
  IF jsonb_typeof(v_elements)<>'array' THEN RAISE EXCEPTION 'invalid copy destination' USING ERRCODE='22023'; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_elements) item WHERE item->>'id'=p_element_id::text)
    OR EXISTS (SELECT 1 FROM photobooks.canvas_element_copies WHERE page_id=p_page_id AND element_id=p_element_id) THEN
    RAISE EXCEPTION 'copy target already exists' USING ERRCODE='40001';
  END IF;
  IF v_media IS NOT NULL THEN
    PERFORM app_internal.register_media_usage_link(p_session_hash,
      md5(p_command::text||':m02-canvas-copy')::uuid,v_media,v_variant,'M01',p_page_id,
      p_element_id,'photobook_page',true);
  END IF;
  UPDATE photobooks.pages SET content=jsonb_set(content,'{elements}',v_elements||jsonb_build_array(v_element)),
    version=version+1,updated_at=clock_timestamp() WHERE id=p_page_id;
  UPDATE photobooks.photobooks SET status='draft',version=version+1,updated_at=clock_timestamp()
    WHERE id=p_book_id RETURNING version INTO v_revision;
  UPDATE account_platform.resources SET version=version+1 WHERE id IN (p_book_id,p_page_id);
  INSERT INTO photobooks.canvas_element_copies(command_id,actor_id,source_book_id,source_page_id,
    source_element_id,book_id,page_id,element_id,element_payload)
    VALUES(p_command,v_actor,p_source_book_id,p_source_page_id,p_source_element_id,
      p_book_id,p_page_id,p_element_id,v_element);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(v_actor,p_command,'M01','photobook.canvas_element.copy',v_fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),v_actor,p_command,'M01','photobook.canvas_element.copy',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),v_actor,p_command,'M01',p_book_id,v_revision,'photobook.canvas.element_copied');
  IF v_session_expiry<=clock_timestamp() THEN
    RAISE EXCEPTION 'copy session expired' USING ERRCODE='42501';
  END IF;
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.copy_photobook_canvas_element(
  text,uuid,uuid,uuid,bigint,uuid,uuid,uuid,uuid,bigint,boolean
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.copy_photobook_canvas_element(
  text,uuid,uuid,uuid,bigint,uuid,uuid,uuid,uuid,bigint,boolean
) TO ourspace_owner,ourspace_runtime;
