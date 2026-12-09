-- M01: every draggable canvas element requires the same edit lease.
CREATE OR REPLACE FUNCTION app_internal.acquire_photobook_element_edit_lease(
  p_session_hash text,
  p_book_id uuid,
  p_page_id uuid,
  p_element_id uuid,
  p_lease_token_hash text
)
RETURNS TABLE(acquired boolean, expires_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  access_row record;
  current_session_id uuid;
  v_expires_at timestamptz;
BEGIN
  IF p_session_hash IS NULL OR p_book_id IS NULL OR p_page_id IS NULL OR p_element_id IS NULL
    OR p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid photobook element lease request' USING ERRCODE='22023';
  END IF;

  SELECT * INTO access_row
    FROM app_internal.photobook_collaboration_access(p_session_hash,p_book_id,p_page_id);
  IF NOT FOUND OR NOT access_row.can_write THEN
    RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE='42501';
  END IF;

  SELECT s.id INTO current_session_id
    FROM m10.sessions s
    WHERE s.token_hash=p_session_hash AND s.account_id=access_row.actor_id
      AND s.revoked_at IS NULL AND s.created_at<=statement_timestamp()
      AND s.expires_at>statement_timestamp();
  IF current_session_id IS NULL THEN
    RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE='42501';
  END IF;

  -- Serialize even the first insert, when no row exists yet to lock.
  PERFORM pg_advisory_xact_lock(hashtextextended(
    'm01:element-lease:'||p_page_id::text||':'||p_element_id::text,0));

  -- Recheck after waiting so a grant or session revoked during contention cannot acquire.
  SELECT * INTO access_row
    FROM app_internal.photobook_collaboration_access(p_session_hash,p_book_id,p_page_id);
  IF NOT FOUND OR NOT access_row.can_write THEN
    RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE='42501';
  END IF;
  SELECT s.id INTO current_session_id
    FROM m10.sessions s
    WHERE s.token_hash=p_session_hash AND s.account_id=access_row.actor_id
      AND s.revoked_at IS NULL AND s.created_at<=statement_timestamp()
      AND s.expires_at>statement_timestamp();
  IF current_session_id IS NULL THEN
    RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE='42501';
  END IF;

  -- Keep cleanup bounded while reclaiming expired rows left by deleted elements.
  WITH stale AS (
    SELECT lease.page_id,lease.element_id
      FROM m01.photobook_element_edit_leases lease
      WHERE lease.expires_at<=clock_timestamp()
      ORDER BY lease.expires_at
      LIMIT 32
      FOR UPDATE SKIP LOCKED
  )
  DELETE FROM m01.photobook_element_edit_leases lease
    USING stale
    WHERE lease.page_id=stale.page_id AND lease.element_id=stale.element_id;

  IF NOT EXISTS (
    SELECT 1
      FROM m01.pages page
      CROSS JOIN LATERAL jsonb_array_elements(coalesce(page.content->'elements','[]'::jsonb)) item(value)
      WHERE page.id=p_page_id AND page.book_id=p_book_id
        AND item.value->>'id'=p_element_id::text
        AND item.value->>'type' IN ('image','text','sticker','shape')
        AND item.value->>'locked' IS DISTINCT FROM 'true'
  ) THEN
    RAISE EXCEPTION 'photobook element lease denied' USING ERRCODE='42501';
  END IF;

  DELETE FROM m01.photobook_element_edit_leases lease
    WHERE lease.page_id=p_page_id AND lease.element_id=p_element_id
      AND lease.expires_at<=clock_timestamp();

  INSERT INTO m01.photobook_element_edit_leases(
    page_id,element_id,actor_id,session_id,lease_token_hash,expires_at
  ) VALUES (
    p_page_id,p_element_id,access_row.actor_id,current_session_id,p_lease_token_hash,
    clock_timestamp()+interval '15 seconds'
  )
  ON CONFLICT (page_id,element_id) DO UPDATE
    SET expires_at=clock_timestamp()+interval '15 seconds'
    WHERE m01.photobook_element_edit_leases.actor_id=EXCLUDED.actor_id
      AND m01.photobook_element_edit_leases.session_id=EXCLUDED.session_id
      AND m01.photobook_element_edit_leases.lease_token_hash=EXCLUDED.lease_token_hash
      AND m01.photobook_element_edit_leases.expires_at>clock_timestamp()
  RETURNING m01.photobook_element_edit_leases.expires_at INTO v_expires_at;

  IF FOUND THEN
    RETURN QUERY SELECT true,v_expires_at;
    RETURN;
  END IF;

  SELECT lease.expires_at INTO v_expires_at
    FROM m01.photobook_element_edit_leases lease
    WHERE lease.page_id=p_page_id AND lease.element_id=p_element_id;
  IF v_expires_at IS NULL OR v_expires_at<=clock_timestamp() THEN
    RAISE EXCEPTION 'photobook element lease changed unexpectedly' USING ERRCODE='40001';
  END IF;
  RETURN QUERY SELECT false,v_expires_at;
END;
$function$;
