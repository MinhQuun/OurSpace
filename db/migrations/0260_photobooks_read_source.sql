-- Let an authorized reader explicitly choose the live Draft or current immutable Published snapshot.
CREATE FUNCTION app_internal.read_photobook_source(
  p_session_hash text,
  p_book_id uuid,
  p_source text
)
RETURNS TABLE(
  id uuid,
  title text,
  description text,
  orientation text,
  status text,
  created_at timestamptz,
  updated_at timestamptz,
  version bigint,
  pages jsonb,
  can_edit boolean,
  source text,
  publication_id uuid,
  has_draft boolean,
  has_published boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  current_book record;
  current_publication photobooks.photobook_publications%ROWTYPE;
  actor uuid;
  readable_draft boolean := false;
  readable_published boolean := false;

  safe_pages jsonb := '[]'::jsonb;
BEGIN
  IF p_session_hash IS NULL OR p_book_id IS NULL OR p_source IS NULL
    OR p_source NOT IN ('current','draft','published') THEN
    RAISE EXCEPTION 'invalid photobook read source' USING ERRCODE='22023';
  END IF;

  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN RETURN; END IF;

  SELECT * INTO current_book
  FROM app_internal.read_photobook(p_session_hash,p_book_id);
  IF NOT FOUND THEN RETURN; END IF;

  readable_draft := coalesce(current_book.can_edit,false);
  SELECT publication.* INTO current_publication
  FROM photobooks.photobooks book
  JOIN photobooks.photobook_publications publication
    ON publication.id=book.published_publication_id AND publication.book_id=book.id
  WHERE book.id=p_book_id AND book.status<>'trashed'
    AND app_internal.can_read_resource(p_session_hash,book.id);
  readable_published := FOUND;

  IF p_source='draft' AND NOT readable_draft THEN RETURN; END IF;
  IF p_source='published' AND NOT readable_published THEN RETURN; END IF;

  IF p_source IN ('current','draft') AND readable_draft THEN


    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id',snapshot.value->'id',
      'pageOrder',snapshot.value->'pageOrder',
      'title',snapshot.value->'title',
      'version',snapshot.value->'version',
      'accessMode',snapshot.value->'accessMode',
      'canManage',snapshot.value->'canManage',
      'content',jsonb_build_object(
        'background',snapshot.value#>'{content,background}',
        'elements',visible.elements
      )
    ) ORDER BY snapshot.ordinal),'[]'::jsonb)
    INTO safe_pages
    FROM jsonb_array_elements(current_book.pages) WITH ORDINALITY AS snapshot(value,ordinal)
    CROSS JOIN LATERAL (
      SELECT coalesce(jsonb_agg(element.value ORDER BY element.ordinal),'[]'::jsonb) AS elements
      FROM jsonb_array_elements(CASE
        WHEN jsonb_typeof(snapshot.value#>'{content,elements}')='array'
        THEN snapshot.value#>'{content,elements}' ELSE '[]'::jsonb END)
        WITH ORDINALITY AS element(value,ordinal)
      WHERE (element.value->>'type' IS DISTINCT FROM 'image' OR EXISTS (
          SELECT 1 FROM media_library.media media
          WHERE media.id=CASE WHEN pg_input_is_valid(element.value->>'mediaId','uuid')
            THEN (element.value->>'mediaId')::uuid END
            AND app_internal.can_read_resource(p_session_hash,media.id)
            AND (element.value->>'variantId' IS NULL OR EXISTS (
              SELECT 1 FROM media_library.media_variants variant
              WHERE variant.id=CASE WHEN pg_input_is_valid(element.value->>'variantId','uuid')
                THEN (element.value->>'variantId')::uuid END
                AND variant.media_id=media.id AND variant.state='ready'
            ))
        ))
    ) visible;

    RETURN QUERY SELECT
      current_book.id,current_book.title,current_book.description,current_book.orientation,
      current_book.status,current_book.created_at,current_book.updated_at,current_book.version,
      safe_pages,current_book.can_edit,
      CASE WHEN readable_draft THEN 'draft'::text ELSE 'published'::text END,
      CASE WHEN readable_published THEN current_publication.id ELSE NULL::uuid END,
      readable_draft,readable_published;
    RETURN;
  END IF;



  RETURN QUERY SELECT
    current_publication.book_id,
    current_publication.title,
    current_publication.description,
    current_publication.orientation,
    'published'::text,
    current_publication.published_at,
    current_publication.published_at,
    current_publication.publication_version,
    coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id',page.id,
        'pageOrder',snapshot.value->'pageOrder',
        'title',snapshot.value->'title',
        'version',snapshot.value->'version',
        'accessMode',page.access_mode,
        'canManage',false,
        'content',jsonb_build_object(
          'background',snapshot.value#>'{content,background}',
          'elements',visible.elements
        )
      ) ORDER BY snapshot.ordinal)
      FROM jsonb_array_elements(current_publication.pages) WITH ORDINALITY AS snapshot(value,ordinal)
      JOIN photobooks.pages page ON page.book_id=p_book_id AND page.id=(snapshot.value->>'id')::uuid
      CROSS JOIN LATERAL (
        SELECT coalesce(jsonb_agg(element.value ORDER BY element.ordinal),'[]'::jsonb) AS elements
        FROM jsonb_array_elements(CASE
          WHEN jsonb_typeof(snapshot.value#>'{content,elements}')='array'
          THEN snapshot.value#>'{content,elements}' ELSE '[]'::jsonb END)
          WITH ORDINALITY AS element(value,ordinal)
        WHERE element.value->'hidden' IS DISTINCT FROM 'true'::jsonb
          AND (
            element.value->>'type' IN ('text','shape','sticker')
            OR (element.value->>'type'='image' AND EXISTS (
              SELECT 1 FROM media_library.media media
              WHERE media.id=CASE WHEN pg_input_is_valid(element.value->>'mediaId','uuid')
                THEN (element.value->>'mediaId')::uuid END
                AND app_internal.can_read_resource(p_session_hash,media.id)
                AND (element.value->>'variantId' IS NULL OR EXISTS (
                  SELECT 1 FROM media_library.media_variants variant
                  WHERE variant.id=CASE WHEN pg_input_is_valid(element.value->>'variantId','uuid')
                    THEN (element.value->>'variantId')::uuid END
                    AND variant.media_id=media.id AND variant.state='ready'
                ))
            ))
          )
      ) visible
      WHERE app_internal.can_read_photobook_page(p_session_hash,p_book_id,page.id)
        OR app_internal.can_read_published_photobook_page(p_session_hash,p_book_id,page.id)
    ),'[]'::jsonb),
    false,
    'published'::text,
    current_publication.id,
    readable_draft,
    readable_published;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.read_photobook_source(text,uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.read_photobook_source(text,uuid,text) TO ourspace_runtime;
