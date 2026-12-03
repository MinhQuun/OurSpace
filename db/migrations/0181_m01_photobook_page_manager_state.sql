CREATE FUNCTION app_internal.photobook_page_manager_state(
  p_session_hash text,
  p_book_id uuid
)
RETURNS TABLE(can_manage_pages boolean, page_access_modes jsonb)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  owner_access boolean := false;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_book_id IS NULL THEN
    RETURN QUERY SELECT false,'[]'::jsonb;
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM m01.photobooks b
    JOIN m10.resources r ON r.id=b.id
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed')
      AND r.owner_id=actor AND r.deleted_at IS NULL
  ) INTO owner_access;

  RETURN QUERY SELECT owner_access,
    CASE WHEN owner_access THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id',p.id,'accessMode',p.access_mode))
      FROM m01.pages p WHERE p.book_id=p_book_id
    ),'[]'::jsonb) ELSE '[]'::jsonb END;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.photobook_page_manager_state(text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.photobook_page_manager_state(text,uuid) TO ourspace_runtime;
