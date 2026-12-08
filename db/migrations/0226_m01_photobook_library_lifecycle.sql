-- Expose archived Photobooks to their owner without extending lifecycle rights
-- to editors or readers who can otherwise see active/shared books.
CREATE FUNCTION app_internal.list_photobook_library(p_session_hash text)
RETURNS TABLE(
  id uuid,title text,description text,orientation text,status text,created_at timestamptz,
  updated_at timestamptz,version bigint,opening_page_id uuid,can_manage_lifecycle boolean
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT b.id,
    CASE WHEN owner_or_editor.allowed THEN b.title ELSE publication.title END,
    CASE WHEN owner_or_editor.allowed THEN b.description ELSE publication.description END,
    CASE WHEN owner_or_editor.allowed THEN b.orientation ELSE publication.orientation END,
    CASE WHEN owner_or_editor.allowed THEN b.status ELSE 'published' END,
    CASE WHEN owner_or_editor.allowed THEN b.created_at ELSE publication.published_at END,
    CASE WHEN owner_or_editor.allowed THEN b.updated_at ELSE publication.published_at END,
    CASE WHEN owner_or_editor.allowed THEN b.version ELSE publication.publication_version END,
    (SELECT (item.page->>'id')::uuid
       FROM jsonb_array_elements(CASE WHEN owner_or_editor.allowed THEN
         coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'pageOrder',p.page_order)
           ORDER BY p.page_order,p.id) FROM m01.pages p WHERE p.book_id=b.id
             AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)),'[]'::jsonb)
         ELSE publication.pages END) WITH ORDINALITY AS item(page,ordinal)
       WHERE EXISTS (SELECT 1 FROM m01.pages p WHERE p.id=(item.page->>'id')::uuid
         AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id))
       ORDER BY item.ordinal LIMIT 1),
    r.owner_id=caller.actor AND b.status IN ('draft','published','archived')
  FROM m01.photobooks b JOIN m10.resources r ON r.id=b.id
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
  LEFT JOIN LATERAL (
    SELECT true AS allowed WHERE r.owner_id=caller.actor OR EXISTS (
      SELECT 1 FROM m10.resource_grants g WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
        AND g.role='editor' AND g.revoked_at IS NULL)
  ) owner_or_editor ON true
  LEFT JOIN m01.photobook_publications publication
    ON publication.id=b.published_publication_id AND publication.book_id=b.id
  WHERE caller.actor IS NOT NULL AND r.deleted_at IS NULL
    AND app_internal.can_read_resource(p_session_hash,b.id)
    AND ((owner_or_editor.allowed AND b.status NOT IN ('archived','trashed')) OR
      (r.owner_id=caller.actor AND b.status='archived') OR
      (b.status<>'trashed' AND publication.id IS NOT NULL AND EXISTS (SELECT 1 FROM m10.resource_grants g
        WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
          AND g.role IN ('viewer','commenter') AND g.revoked_at IS NULL)))
  ORDER BY b.updated_at DESC,b.id DESC;
$function$;

REVOKE ALL ON FUNCTION app_internal.list_photobook_library(text) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.list_photobook_library(text) TO ourspace_runtime;
  END IF;
END;
$runtime$;
