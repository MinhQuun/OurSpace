-- Both direct book reads and M02 usage/search must select the same visible
-- snapshot. A historical editor grant cannot promote a current Viewer to Draft.
CREATE OR REPLACE FUNCTION app_internal.read_photobook(p_session_hash text, p_book_id uuid)
 RETURNS TABLE(id uuid, title text, description text, orientation text, status text, created_at timestamp with time zone, updated_at timestamp with time zone, version bigint, pages jsonb, can_edit boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  SELECT b.id,
    CASE WHEN owner_or_editor.allowed THEN b.title ELSE publication.title END,
    CASE WHEN owner_or_editor.allowed THEN b.description ELSE publication.description END,
    CASE WHEN owner_or_editor.allowed THEN b.orientation ELSE publication.orientation END,
    CASE WHEN owner_or_editor.allowed THEN b.status ELSE 'published' END,
    CASE WHEN owner_or_editor.allowed THEN b.created_at ELSE publication.published_at END,
    CASE WHEN owner_or_editor.allowed THEN b.updated_at ELSE publication.published_at END,
    CASE WHEN owner_or_editor.allowed THEN b.version ELSE publication.publication_version END,
    CASE WHEN owner_or_editor.allowed THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id',p.id,'pageOrder',p.page_order,'title',p.title,'content',p.content,'version',p.version,
        'accessMode',p.access_mode,
        'canManage',r.owner_id=caller.actor OR p.access_mode='inherited' OR EXISTS (
          SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=p.id AND g.grantee_id=caller.actor AND g.role='editor'
            AND g.revoked_at IS NULL AND s.state='active'
        )
      ) ORDER BY p.page_order,p.id)
      FROM photobooks.pages p JOIN account_platform.resources r ON r.id=p.id
      WHERE p.book_id=b.id AND r.deleted_at IS NULL
        AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)
    ),'[]'::jsonb) ELSE coalesce((
      SELECT jsonb_agg(item.page ORDER BY item.ordinal)
      FROM jsonb_array_elements(publication.pages) WITH ORDINALITY AS item(page,ordinal)
      JOIN photobooks.pages p ON p.id=(item.page->>'id')::uuid
      WHERE p.book_id=b.id AND app_internal.can_read_published_photobook_page(p_session_hash,b.id,p.id)
    ),'[]'::jsonb) END,
    coalesce(owner_or_editor.allowed,false)
  FROM photobooks.photobooks b
  JOIN account_platform.resources r ON r.id=b.id
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
  LEFT JOIN LATERAL (
    SELECT true AS allowed WHERE r.owner_id=caller.actor OR EXISTS (
      SELECT FROM app_internal.media_effective_grants(caller.actor,b.id) g
      WHERE g.access_role='editor'
    )
  ) owner_or_editor ON true
  LEFT JOIN photobooks.photobook_publications publication
    ON publication.id=b.published_publication_id AND publication.book_id=b.id
  WHERE b.id=p_book_id AND caller.actor IS NOT NULL AND r.deleted_at IS NULL
    AND app_internal.can_read_resource(p_session_hash,b.id)
    AND ((owner_or_editor.allowed AND b.status NOT IN ('archived','trashed')) OR
      (publication.id IS NOT NULL AND b.status<>'trashed' AND EXISTS (
        SELECT FROM app_internal.media_effective_grants(caller.actor,b.id) g
        WHERE g.access_role IN ('viewer','commenter')
      )));
$function$;
