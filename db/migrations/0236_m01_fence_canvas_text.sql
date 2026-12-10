CREATE FUNCTION app_internal.edit_photobook_canvas_text(
  p_session_hash text,p_command uuid,p_book_id uuid,p_page_id uuid,
  p_expected_page_version bigint,p_element_id uuid,p_text text,
  p_confirmed boolean,p_lease_token_hash text
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  v_actor uuid;
  v_session uuid;
  v_expiry timestamptz;
BEGIN
  IF p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid canvas lease' USING ERRCODE='22023';
  END IF;
  v_actor:=app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN RAISE EXCEPTION 'canvas lease denied' USING ERRCODE='42501'; END IF;
  SELECT id INTO v_session FROM m10.sessions WHERE token_hash=p_session_hash
    AND account_id=v_actor AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
  IF v_session IS NULL THEN RAISE EXCEPTION 'canvas lease denied' USING ERRCODE='42501'; END IF;
  IF EXISTS (SELECT 1 FROM app_internal.command_receipts
    WHERE actor_id=v_actor AND command_id=p_command) THEN
    RETURN app_internal.edit_photobook_canvas_text(
      p_session_hash,p_command,p_book_id,p_page_id,p_expected_page_version,
      p_element_id,p_text,p_confirmed
    );
  END IF;
  SELECT expires_at INTO v_expiry FROM m01.photobook_element_edit_leases
    WHERE page_id=p_page_id AND element_id=p_element_id AND actor_id=v_actor
      AND session_id=v_session AND lease_token_hash=p_lease_token_hash
      AND expires_at>clock_timestamp() FOR UPDATE;
  IF v_expiry IS NULL THEN RAISE EXCEPTION 'canvas lease denied' USING ERRCODE='42501'; END IF;
  PERFORM app_internal.edit_photobook_canvas_text(
    p_session_hash,p_command,p_book_id,p_page_id,p_expected_page_version,
    p_element_id,p_text,p_confirmed
  );
  IF v_expiry<=clock_timestamp() THEN RAISE EXCEPTION 'canvas lease expired' USING ERRCODE='42501'; END IF;
  RETURN p_page_id;
END;
$function$;

CREATE FUNCTION app_internal.edit_photobook_canvas_typography(
  p_session_hash text,p_command uuid,p_book_id uuid,p_page_id uuid,
  p_expected_page_version bigint,p_element_id uuid,p_font_family text,
  p_font_size integer,p_color text,p_text_align text,p_confirmed boolean,
  p_lease_token_hash text
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  v_actor uuid;
  v_session uuid;
  v_expiry timestamptz;
BEGIN
  IF p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid canvas lease' USING ERRCODE='22023';
  END IF;
  v_actor:=app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN RAISE EXCEPTION 'canvas lease denied' USING ERRCODE='42501'; END IF;
  SELECT id INTO v_session FROM m10.sessions WHERE token_hash=p_session_hash
    AND account_id=v_actor AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
  IF v_session IS NULL THEN RAISE EXCEPTION 'canvas lease denied' USING ERRCODE='42501'; END IF;
  IF EXISTS (SELECT 1 FROM app_internal.command_receipts
    WHERE actor_id=v_actor AND command_id=p_command) THEN
    RETURN app_internal.edit_photobook_canvas_typography(
      p_session_hash,p_command,p_book_id,p_page_id,p_expected_page_version,
      p_element_id,p_font_family,p_font_size,p_color,p_text_align,p_confirmed
    );
  END IF;
  SELECT expires_at INTO v_expiry FROM m01.photobook_element_edit_leases
    WHERE page_id=p_page_id AND element_id=p_element_id AND actor_id=v_actor
      AND session_id=v_session AND lease_token_hash=p_lease_token_hash
      AND expires_at>clock_timestamp() FOR UPDATE;
  IF v_expiry IS NULL THEN RAISE EXCEPTION 'canvas lease denied' USING ERRCODE='42501'; END IF;
  PERFORM app_internal.edit_photobook_canvas_typography(
    p_session_hash,p_command,p_book_id,p_page_id,p_expected_page_version,
    p_element_id,p_font_family,p_font_size,p_color,p_text_align,p_confirmed
  );
  IF v_expiry<=clock_timestamp() THEN RAISE EXCEPTION 'canvas lease expired' USING ERRCODE='42501'; END IF;
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.edit_photobook_canvas_text(text,uuid,uuid,uuid,bigint,uuid,text,boolean,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.edit_photobook_canvas_text(text,uuid,uuid,uuid,bigint,uuid,text,boolean,text) TO ourspace_runtime,ourspace_owner;
REVOKE EXECUTE ON FUNCTION app_internal.edit_photobook_canvas_text(text,uuid,uuid,uuid,bigint,uuid,text,boolean) FROM ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.edit_photobook_canvas_typography(text,uuid,uuid,uuid,bigint,uuid,text,integer,text,text,boolean,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.edit_photobook_canvas_typography(text,uuid,uuid,uuid,bigint,uuid,text,integer,text,text,boolean,text) TO ourspace_runtime,ourspace_owner;
REVOKE EXECUTE ON FUNCTION app_internal.edit_photobook_canvas_typography(text,uuid,uuid,uuid,bigint,uuid,text,integer,text,text,boolean) FROM ourspace_runtime;
