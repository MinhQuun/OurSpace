-- A successful canvas layout save is a one-shot write. Release its validated
-- lease in the same transaction so a refresh cannot race the next editor action.
CREATE OR REPLACE FUNCTION app_internal.update_photobook_page_element_layout(
  p_session_hash text,p_command uuid,p_book_id uuid,p_page_id uuid,
  p_expected_page_version bigint,p_element_id uuid,p_layout jsonb,
  p_confirmed boolean,p_lease_token_hash text
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  v_actor uuid;
  v_session_id uuid;
  v_receipt app_internal.command_receipts%ROWTYPE;
  v_lease_expires timestamptz;
  v_result uuid;
BEGIN
  IF p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$'
    OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_element_id IS NULL THEN
    RAISE EXCEPTION 'invalid photobook layout lease request' USING ERRCODE='22023';
  END IF;
  v_actor:=app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN RAISE EXCEPTION 'photobook layout lease denied' USING ERRCODE='42501'; END IF;
  SELECT s.id INTO v_session_id FROM m10.sessions s
    WHERE s.token_hash=p_session_hash AND s.account_id=v_actor
      AND s.revoked_at IS NULL AND s.expires_at>clock_timestamp() FOR SHARE;
  IF v_session_id IS NULL THEN RAISE EXCEPTION 'photobook layout lease denied' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_receipt FROM app_internal.command_receipts
    WHERE actor_id=v_actor AND command_id=p_command;
  IF FOUND THEN
    RETURN app_internal.update_photobook_page_element_layout(
      p_session_hash,p_command,p_book_id,p_page_id,p_expected_page_version,
      p_element_id,p_layout,p_confirmed
    );
  END IF;
  SELECT lease.expires_at INTO v_lease_expires
    FROM m01.photobook_element_edit_leases lease
    WHERE lease.page_id=p_page_id AND lease.element_id=p_element_id
      AND lease.actor_id=v_actor AND lease.session_id=v_session_id
      AND lease.lease_token_hash=p_lease_token_hash
      AND lease.expires_at>clock_timestamp() FOR UPDATE;
  IF v_lease_expires IS NULL THEN RAISE EXCEPTION 'photobook layout lease denied' USING ERRCODE='42501'; END IF;
  v_result:=app_internal.update_photobook_page_element_layout(
    p_session_hash,p_command,p_book_id,p_page_id,p_expected_page_version,
    p_element_id,p_layout,p_confirmed
  );
  IF v_lease_expires<=clock_timestamp() THEN
    RAISE EXCEPTION 'photobook layout lease expired during write' USING ERRCODE='42501';
  END IF;
  DELETE FROM m01.photobook_element_edit_leases
    WHERE page_id=p_page_id AND element_id=p_element_id AND actor_id=v_actor
      AND session_id=v_session_id AND lease_token_hash=p_lease_token_hash;
  RETURN v_result;
END;
$function$;
