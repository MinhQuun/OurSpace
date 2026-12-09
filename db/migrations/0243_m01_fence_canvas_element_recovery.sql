-- Restoring a just-deleted canvas element is the only lease acquisition allowed
-- for an absent element; the recovery record scopes it to its original actor.
DO $migration$
DECLARE
  v_function regprocedure;
  v_definition text;
  v_current_element_check text := $old$IF NOT EXISTS (
    SELECT 1
      FROM m01.pages page
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(page.content->'elements','[]'::jsonb)) item(value)
      WHERE page.id=p_page_id AND page.book_id=p_book_id
        AND item.value->>'id'=p_element_id::text
        AND item.value->>'type' IN ('image','text','sticker','shape')$old$ || chr(13)||chr(10)||repeat(' ',8)||chr(13)||chr(10)||'  ) THEN';
  v_recovery_element_check text := $new$IF NOT EXISTS (
    SELECT 1 FROM m01.pages page
      WHERE page.id=p_page_id AND page.book_id=p_book_id
        AND (
          EXISTS (
            SELECT 1 FROM jsonb_array_elements(coalesce(page.content->'elements','[]'::jsonb)) item(value)
              WHERE item.value->>'id'=p_element_id::text
                AND item.value->>'type' IN ('image','text','sticker','shape')
          )
          OR EXISTS (
            SELECT 1 FROM app_internal.photobook_canvas_element_recovery recovery
              WHERE recovery.book_id=p_book_id AND recovery.page_id=p_page_id
                AND recovery.element_id=p_element_id AND recovery.actor_id=access_row.actor_id
                AND recovery.expires_at>clock_timestamp()
          )
        )
  ) THEN$new$;
  v_renew_element_check text := $old$AND EXISTS (
        SELECT 1
          FROM m01.pages page
          CROSS JOIN LATERAL jsonb_array_elements(coalesce(page.content->'elements','[]'::jsonb)) item(value)
          WHERE page.id=p_page_id AND page.book_id=p_book_id
            AND item.value->>'id'=p_element_id::text
            AND item.value->>'type' IN ('image','text')$old$ || chr(13)||chr(10)||repeat(' ',12)||chr(13)||chr(10)||'      )';
  v_renew_recovery_check text := $new$AND EXISTS (
        SELECT 1
          FROM m01.pages page
          WHERE page.id=p_page_id AND page.book_id=p_book_id
            AND (
              EXISTS (
                SELECT 1 FROM jsonb_array_elements(coalesce(page.content->'elements','[]'::jsonb)) item(value)
                  WHERE item.value->>'id'=p_element_id::text
                    AND item.value->>'type' IN ('image','text','sticker','shape')
              )
              OR EXISTS (
                SELECT 1 FROM app_internal.photobook_canvas_element_recovery recovery
                  WHERE recovery.book_id=p_book_id AND recovery.page_id=p_page_id
                    AND recovery.element_id=p_element_id AND recovery.actor_id=access_row.actor_id
                    AND recovery.expires_at>clock_timestamp()
              )
            )
      )$new$;
BEGIN
  FOREACH v_function IN ARRAY ARRAY[
    'app_internal.acquire_photobook_element_edit_lease(text,uuid,uuid,uuid,text)'::regprocedure,
    'app_internal.renew_photobook_element_edit_lease(text,uuid,uuid,uuid,text)'::regprocedure
  ] LOOP
    v_definition:=pg_get_functiondef(v_function);
    IF v_function='app_internal.acquire_photobook_element_edit_lease(text,uuid,uuid,uuid,text)'::regprocedure THEN
      IF position(v_current_element_check IN v_definition)=0 THEN
        RAISE EXCEPTION 'expected canvas element lease check missing for %',v_function;
      END IF;
      v_definition:=replace(v_definition,v_current_element_check,v_recovery_element_check);
    ELSE
      IF position(v_renew_element_check IN v_definition)=0 THEN
        RAISE EXCEPTION 'expected canvas element renewal check missing for %',v_function;
      END IF;
      v_definition:=replace(v_definition,v_renew_element_check,v_renew_recovery_check);
    END IF;
    EXECUTE v_definition;
  END LOOP;
END;
$migration$;

-- Delete requires the current element lease and releases it transactionally.
CREATE FUNCTION app_internal.delete_photobook_canvas_element(
  p_session_hash text,p_command uuid,p_book_id uuid,p_page_id uuid,
  p_expected_page_version bigint,p_element_id uuid,p_confirmed boolean,p_lease_token_hash text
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
    OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL OR p_element_id IS NULL THEN
    RAISE EXCEPTION 'invalid photobook canvas delete lease request' USING ERRCODE='22023';
  END IF;
  v_actor:=app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN RAISE EXCEPTION 'photobook canvas delete lease denied' USING ERRCODE='42501'; END IF;
  SELECT s.id INTO v_session_id FROM m10.sessions s
    WHERE s.token_hash=p_session_hash AND s.account_id=v_actor
      AND s.revoked_at IS NULL AND s.expires_at>clock_timestamp() FOR SHARE;
  IF v_session_id IS NULL THEN RAISE EXCEPTION 'photobook canvas delete lease denied' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_receipt FROM app_internal.command_receipts
    WHERE actor_id=v_actor AND command_id=p_command;
  IF FOUND THEN
    RETURN app_internal.delete_photobook_canvas_element(
      p_session_hash,p_command,p_book_id,p_page_id,p_expected_page_version,p_element_id,p_confirmed
    );
  END IF;
  SELECT lease.expires_at INTO v_lease_expires FROM m01.photobook_element_edit_leases lease
    WHERE lease.page_id=p_page_id AND lease.element_id=p_element_id
      AND lease.actor_id=v_actor AND lease.session_id=v_session_id
      AND lease.lease_token_hash=p_lease_token_hash AND lease.expires_at>clock_timestamp()
    FOR UPDATE;
  IF v_lease_expires IS NULL THEN RAISE EXCEPTION 'photobook canvas delete lease denied' USING ERRCODE='42501'; END IF;
  v_result:=app_internal.delete_photobook_canvas_element(
    p_session_hash,p_command,p_book_id,p_page_id,p_expected_page_version,p_element_id,p_confirmed
  );
  IF v_lease_expires<=clock_timestamp() THEN
    RAISE EXCEPTION 'photobook canvas delete lease expired during write' USING ERRCODE='42501';
  END IF;
  DELETE FROM m01.photobook_element_edit_leases lease
    WHERE lease.page_id=p_page_id AND lease.element_id=p_element_id
      AND lease.actor_id=v_actor AND lease.session_id=v_session_id
      AND lease.lease_token_hash=p_lease_token_hash;
  RETURN v_result;
END;
$function$;

-- Restore validates the recovered element ID, its owning actor, and that exact
-- element's lease before replaying the established recovery transaction.
CREATE FUNCTION app_internal.restore_photobook_canvas_element(
  p_session_hash text,p_command uuid,p_book_id uuid,p_page_id uuid,
  p_expected_page_version bigint,p_delete_command_id uuid,p_confirmed boolean,
  p_element_id uuid,p_lease_token_hash text
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  v_actor uuid;
  v_session_id uuid;
  v_receipt app_internal.command_receipts%ROWTYPE;
  v_recovery_element_id uuid;
  v_lease_expires timestamptz;
  v_result uuid;
BEGIN
  IF p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$'
    OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_delete_command_id IS NULL OR p_element_id IS NULL THEN
    RAISE EXCEPTION 'invalid photobook canvas restore lease request' USING ERRCODE='22023';
  END IF;
  v_actor:=app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN RAISE EXCEPTION 'photobook canvas restore lease denied' USING ERRCODE='42501'; END IF;
  SELECT s.id INTO v_session_id FROM m10.sessions s
    WHERE s.token_hash=p_session_hash AND s.account_id=v_actor
      AND s.revoked_at IS NULL AND s.expires_at>clock_timestamp() FOR SHARE;
  IF v_session_id IS NULL THEN RAISE EXCEPTION 'photobook canvas restore lease denied' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_receipt FROM app_internal.command_receipts
    WHERE actor_id=v_actor AND command_id=p_command;
  IF FOUND THEN
    RETURN app_internal.restore_photobook_canvas_element(
      p_session_hash,p_command,p_book_id,p_page_id,p_expected_page_version,
      p_delete_command_id,p_confirmed
    );
  END IF;
  SELECT recovery.element_id INTO v_recovery_element_id
    FROM app_internal.photobook_canvas_element_recovery recovery
    WHERE recovery.delete_command_id=p_delete_command_id AND recovery.actor_id=v_actor
      AND recovery.book_id=p_book_id AND recovery.page_id=p_page_id
      AND recovery.expires_at>clock_timestamp() FOR UPDATE;
  IF v_recovery_element_id IS NULL OR v_recovery_element_id<>p_element_id THEN
    RAISE EXCEPTION 'photobook canvas restore recovery denied' USING ERRCODE='42501';
  END IF;
  SELECT lease.expires_at INTO v_lease_expires FROM m01.photobook_element_edit_leases lease
    WHERE lease.page_id=p_page_id AND lease.element_id=p_element_id
      AND lease.actor_id=v_actor AND lease.session_id=v_session_id
      AND lease.lease_token_hash=p_lease_token_hash AND lease.expires_at>clock_timestamp()
    FOR UPDATE;
  IF v_lease_expires IS NULL THEN RAISE EXCEPTION 'photobook canvas restore lease denied' USING ERRCODE='42501'; END IF;
  v_result:=app_internal.restore_photobook_canvas_element(
    p_session_hash,p_command,p_book_id,p_page_id,p_expected_page_version,
    p_delete_command_id,p_confirmed
  );
  IF v_lease_expires<=clock_timestamp() THEN
    RAISE EXCEPTION 'photobook canvas restore lease expired during write' USING ERRCODE='42501';
  END IF;
  DELETE FROM m01.photobook_element_edit_leases lease
    WHERE lease.page_id=p_page_id AND lease.element_id=p_element_id
      AND lease.actor_id=v_actor AND lease.session_id=v_session_id
      AND lease.lease_token_hash=p_lease_token_hash;
  RETURN v_result;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.delete_photobook_canvas_element(
  text,uuid,uuid,uuid,bigint,uuid,boolean,text
),app_internal.restore_photobook_canvas_element(
  text,uuid,uuid,uuid,bigint,uuid,boolean,uuid,text
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.delete_photobook_canvas_element(
  text,uuid,uuid,uuid,bigint,uuid,boolean,text
),app_internal.restore_photobook_canvas_element(
  text,uuid,uuid,uuid,bigint,uuid,boolean,uuid,text
) TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.delete_photobook_canvas_element(
      text,uuid,uuid,uuid,bigint,uuid,boolean
    ),app_internal.restore_photobook_canvas_element(
      text,uuid,uuid,uuid,bigint,uuid,boolean
    ) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.delete_photobook_canvas_element(
      text,uuid,uuid,uuid,bigint,uuid,boolean,text
    ),app_internal.restore_photobook_canvas_element(
      text,uuid,uuid,uuid,bigint,uuid,boolean,uuid,text
    ) TO ourspace_runtime;
  END IF;
END $$;
