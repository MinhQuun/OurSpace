-- Require an active, session-bound element lease for every new layout write.
-- Keep the earlier command implementation for its ACL, version and receipt logic,
-- but remove the runtime role's ability to call that unfenced signature directly.
CREATE FUNCTION app_internal.update_photobook_page_element_layout(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_element_id uuid,
  p_layout jsonb,
  p_confirmed boolean,
  p_lease_token_hash text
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
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'photobook layout lease denied' USING ERRCODE='42501';
  END IF;
  SELECT s.id INTO v_session_id FROM m10.sessions s
    WHERE s.token_hash=p_session_hash AND s.account_id=v_actor
      AND s.revoked_at IS NULL AND s.expires_at>clock_timestamp()
    FOR SHARE;
  IF v_session_id IS NULL THEN
    RAISE EXCEPTION 'photobook layout lease denied' USING ERRCODE='42501';
  END IF;

  -- A confirmed command may be retried after its lease was released. The
  -- original function checks the receipt fingerprint and returns only that
  -- prior result; it never performs a second write for this branch.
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
      AND lease.expires_at>clock_timestamp()
    FOR UPDATE;
  IF v_lease_expires IS NULL THEN
    RAISE EXCEPTION 'photobook layout lease denied' USING ERRCODE='42501';
  END IF;
  v_result:=app_internal.update_photobook_page_element_layout(
    p_session_hash,p_command,p_book_id,p_page_id,p_expected_page_version,
    p_element_id,p_layout,p_confirmed
  );
  IF v_lease_expires<=clock_timestamp() THEN
    RAISE EXCEPTION 'photobook layout lease expired during write' USING ERRCODE='42501';
  END IF;
  RETURN v_result;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.update_photobook_page_element_layout(
  text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean,text
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.update_photobook_page_element_layout(
  text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean,text
) TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.update_photobook_page_element_layout(
      text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean
    ) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.update_photobook_page_element_layout(
      text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean,text
    ) TO ourspace_runtime;
  END IF;
END $$;
