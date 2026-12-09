-- PB-11: owner-visible publish milestones, without page or asset payloads.
CREATE FUNCTION app_internal.list_owned_photobook_publications(
  p_session_hash text, p_book_id uuid, p_before_version bigint DEFAULT NULL
)
RETURNS TABLE (
  id uuid, publication_version bigint, published_at timestamptz, published_by uuid
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $function$
  SELECT p.id, p.publication_version, p.published_at, p.published_by
  FROM m01.photobook_publications p
  JOIN m01.photobooks b ON b.id = p.book_id
  JOIN m10.resources r ON r.id = b.id
  WHERE b.id = p_book_id AND r.owner_id = app_internal.session_actor(p_session_hash)
    AND r.module = 'M01' AND r.kind = 'photobook' AND r.deleted_at IS NULL
    AND b.status <> 'trashed' AND app_internal.can_read_resource(p_session_hash, r.id)
    AND (p_before_version IS NULL OR p.publication_version < p_before_version)
  ORDER BY p.publication_version DESC
  LIMIT 25
$function$;

REVOKE ALL ON FUNCTION app_internal.list_owned_photobook_publications(text,uuid,bigint) FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.list_owned_photobook_publications(text,uuid,bigint)
      TO ourspace_runtime;
  END IF;
END;
$grant$;
