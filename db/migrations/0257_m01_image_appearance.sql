-- M01 §6.4: image opacity and basic border/frame, with the same lease boundary
-- as geometry/crop. Existing image identity, media links and crop stay unchanged.
CREATE FUNCTION app_internal.set_photobook_canvas_image_style(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_element_id uuid,
  p_opacity double precision,
  p_border_color text,
  p_border_width integer,
  p_confirmed boolean,
  p_lease_token_hash text
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  v_actor uuid;
  v_session uuid;
  v_session_expiry timestamptz;
  v_lease_expiry timestamptz;
  v_book_resource account_platform.resources%ROWTYPE;
  v_book photobooks.photobooks%ROWTYPE;
  v_page photobooks.pages%ROWTYPE;
  v_prior app_internal.command_receipts%ROWTYPE;
  v_has_receipt boolean;
  v_fingerprint text;
  v_elements jsonb;
  v_updated jsonb;
  v_targets integer;
  v_revision bigint;
BEGIN
  v_actor := app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'image style denied' USING ERRCODE='42501';
  END IF;
  IF p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version < 1
    OR p_element_id IS NULL OR p_opacity IS NULL OR p_opacity NOT BETWEEN 0 AND 1
    OR p_border_color IS NULL OR p_border_color !~ '^#[0-9A-Fa-f]{6}$'
    OR p_border_width IS NULL OR p_border_width NOT BETWEEN 0 AND 24
    OR p_confirmed IS DISTINCT FROM true OR p_lease_token_hash IS NULL
    OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid image style' USING ERRCODE='22023';
  END IF;
  SELECT id, expires_at INTO v_session, v_session_expiry
    FROM account_platform.sessions
    WHERE token_hash=p_session_hash AND account_id=v_actor
      AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
  IF v_session IS NULL THEN
    RAISE EXCEPTION 'image style denied' USING ERRCODE='42501';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::text||':'||p_command::text,0));
  v_fingerprint := encode(sha256(convert_to(jsonb_build_array(
    p_book_id,p_page_id,p_expected_page_version,p_element_id,p_opacity,
    upper(p_border_color),p_border_width,p_confirmed
  )::text,'UTF8')),'hex');
  SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id=v_actor AND command_id=p_command;
  v_has_receipt := FOUND;
  IF v_has_receipt AND (v_prior.module<>'M01'
    OR v_prior.action<>'photobook.canvas_image.style'
    OR v_prior.request_hash<>v_fingerprint) THEN
    RAISE EXCEPTION 'image style command conflict' USING ERRCODE='22023';
  END IF;
  IF NOT v_has_receipt THEN
    SELECT expires_at INTO v_lease_expiry FROM photobooks.photobook_element_edit_leases
      WHERE page_id=p_page_id AND element_id=p_element_id AND actor_id=v_actor
        AND session_id=v_session AND lease_token_hash=p_lease_token_hash
        AND expires_at>clock_timestamp() FOR UPDATE;
    IF v_lease_expiry IS NULL THEN
      RAISE EXCEPTION 'image style lease denied' USING ERRCODE='42501';
    END IF;
  END IF;

  SELECT * INTO v_book_resource FROM account_platform.resources
    WHERE id=p_book_id AND module='M01' AND kind='photobook'
      AND deleted_at IS NULL AND access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'image style denied' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_book FROM photobooks.photobooks
    WHERE id=p_book_id AND status='draft' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'image style denied' USING ERRCODE='42501'; END IF;
  IF v_book_resource.owner_id<>v_actor AND NOT EXISTS (
    SELECT 1 FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_book_id AND g.grantee_id=v_actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'image style denied' USING ERRCODE='42501'; END IF;

  PERFORM 1 FROM account_platform.resources
    WHERE id=p_page_id AND module='M01' AND kind='page'
      AND deleted_at IS NULL AND access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'image style denied' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_page FROM photobooks.pages
    WHERE id=p_page_id AND book_id=p_book_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'image style denied' USING ERRCODE='42501'; END IF;
  IF v_book_resource.owner_id<>v_actor AND v_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_page_id AND g.grantee_id=v_actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
  ) THEN RAISE EXCEPTION 'image style denied' USING ERRCODE='42501'; END IF;
  IF v_session_expiry<=clock_timestamp() THEN
    RAISE EXCEPTION 'image style session expired' USING ERRCODE='42501';
  END IF;
  IF v_has_receipt THEN RETURN v_prior.result_ref; END IF;
  IF v_page.version<>p_expected_page_version THEN
    RAISE EXCEPTION 'stale image style page version' USING ERRCODE='40001';
  END IF;

  v_elements := coalesce(v_page.content->'elements','[]'::jsonb);
  IF jsonb_typeof(v_elements)<>'array' THEN
    RAISE EXCEPTION 'invalid page elements' USING ERRCODE='22023';
  END IF;
  SELECT count(*)::integer INTO v_targets FROM jsonb_array_elements(v_elements) item(value)
    WHERE value->>'id'=p_element_id::text;
  IF v_targets<>1 THEN
    RAISE EXCEPTION 'ambiguous image style target' USING ERRCODE='22023';
  END IF;
  SELECT count(*)::integer INTO v_targets FROM jsonb_array_elements(v_elements) item(value)
    WHERE value->>'id'=p_element_id::text AND value->>'type'='image'
      AND coalesce(value->>'locked','false')<>'true';
  IF v_targets<>1 THEN RAISE EXCEPTION 'image style target unavailable' USING ERRCODE='42501'; END IF;
  SELECT jsonb_agg(CASE WHEN value->>'id'=p_element_id::text THEN
    value || jsonb_build_object('opacity',p_opacity,'borderColor',upper(p_border_color),
      'borderWidth',p_border_width) ELSE value END ORDER BY ord)
    INTO v_updated FROM jsonb_array_elements(v_elements) WITH ORDINALITY item(value,ord);

  UPDATE photobooks.pages SET content=jsonb_set(v_page.content,'{elements}',v_updated,true),
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_page_id;
  UPDATE photobooks.photobooks SET updated_at=clock_timestamp(),version=version+1
    WHERE id=p_book_id RETURNING version INTO v_revision;
  UPDATE account_platform.resources SET version=version+1 WHERE id IN (p_book_id,p_page_id);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(v_actor,p_command,'M01','photobook.canvas_image.style',v_fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),v_actor,p_command,'M01','photobook.canvas_image.style',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),v_actor,p_command,'M01',p_book_id,v_revision,'photobook.canvas.image_styled');
  IF v_lease_expiry<=clock_timestamp() OR v_session_expiry<=clock_timestamp() THEN
    RAISE EXCEPTION 'image style lease or session expired' USING ERRCODE='42501';
  END IF;
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.set_photobook_canvas_image_style(
  text,uuid,uuid,uuid,bigint,uuid,double precision,text,integer,boolean,text
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.set_photobook_canvas_image_style(
  text,uuid,uuid,uuid,bigint,uuid,double precision,text,integer,boolean,text
) TO ourspace_owner,ourspace_runtime;
