-- PB-11 reads the historical layout, but evaluates visibility at read time.
CREATE FUNCTION app_internal.read_owned_photobook_publication(
  p_session_hash text, p_book_id uuid, p_publication_id uuid
)
RETURNS TABLE (
  id uuid, publication_version bigint, title text, description text, orientation text, pages jsonb
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $function$
  SELECT publication.id, publication.publication_version, publication.title,
    publication.description, publication.orientation,
    coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', page.id, 'title', snapshot.value->'title', 'pageOrder', snapshot.value->'pageOrder',
        'version', snapshot.value->'version',
        'content', jsonb_build_object('background', snapshot.value#>'{content,background}',
          'elements', visible.elements)
      ) ORDER BY snapshot.ordinal)
      FROM jsonb_array_elements(publication.pages) WITH ORDINALITY AS snapshot(value, ordinal)
      JOIN m01.pages page ON page.book_id = publication.book_id AND page.id = (snapshot.value->>'id')::uuid
      CROSS JOIN LATERAL (
        SELECT coalesce(jsonb_agg(element.value ORDER BY element.ordinal), '[]'::jsonb) AS elements
        FROM jsonb_array_elements(CASE WHEN jsonb_typeof(snapshot.value#>'{content,elements}') = 'array'
          THEN snapshot.value#>'{content,elements}' ELSE '[]'::jsonb END)
          WITH ORDINALITY AS element(value, ordinal)
        WHERE element.value->'hidden' IS DISTINCT FROM 'true'::jsonb
          AND (element.value->>'type' IN ('text','shape','sticker')
            OR (element.value->>'type' = 'image' AND EXISTS (
              SELECT 1 FROM m02.media media
              WHERE media.id = CASE WHEN pg_input_is_valid(element.value->>'mediaId','uuid')
                THEN (element.value->>'mediaId')::uuid END
                AND app_internal.can_read_resource(p_session_hash, media.id)
                AND (element.value->>'variantId' IS NULL OR EXISTS (
                  SELECT 1 FROM m02.media_variants variant
                  WHERE variant.id = CASE WHEN pg_input_is_valid(element.value->>'variantId','uuid')
                    THEN (element.value->>'variantId')::uuid END
                    AND variant.media_id = media.id AND variant.state = 'ready'
                ))
            )))
      ) visible
      WHERE app_internal.can_read_photobook_page(p_session_hash, p_book_id, page.id)
        OR app_internal.can_read_published_photobook_page(p_session_hash, p_book_id, page.id)
    ), '[]'::jsonb)
  FROM m01.photobook_publications publication
  JOIN m01.photobooks book ON book.id = publication.book_id
  JOIN m10.resources resource ON resource.id = book.id
  WHERE publication.id = p_publication_id AND book.id = p_book_id
    AND resource.owner_id = app_internal.session_actor(p_session_hash)
    AND resource.module = 'M01' AND resource.kind = 'photobook' AND resource.deleted_at IS NULL
    AND book.status <> 'trashed' AND app_internal.can_read_resource(p_session_hash, book.id)
$function$;

REVOKE ALL ON FUNCTION app_internal.read_owned_photobook_publication(text,uuid,uuid) FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.read_owned_photobook_publication(text,uuid,uuid)
      TO ourspace_runtime;
  END IF;
END;
$grant$;
