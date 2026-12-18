CREATE FUNCTION app_internal.list_owned_photobook_draft_revisions(
  p_session_hash text,
  p_book_id uuid,
  p_before_revision bigint DEFAULT NULL
)
RETURNS TABLE (
  id uuid,
  revision_number bigint,
  reason text,
  created_at timestamptz,
  created_by uuid,
  source_publication_id uuid
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $function$
  SELECT revision.id, revision.revision_number, revision.reason,
    revision.created_at, revision.created_by, revision.source_publication_id
  FROM photobooks.photobook_draft_revisions revision
  JOIN photobooks.photobooks book ON book.id = revision.book_id
  JOIN account_platform.resources resource ON resource.id = book.id
  WHERE book.id = p_book_id
    AND resource.owner_id = app_internal.session_actor(p_session_hash)
    AND resource.module = 'M01' AND resource.kind = 'photobook'
    AND resource.deleted_at IS NULL AND resource.access_mode = 'standard'
    AND book.status NOT IN ('archived','trashed')
    AND app_internal.can_read_resource(p_session_hash, resource.id)
    AND (p_before_revision IS NULL OR revision.revision_number < p_before_revision)
  ORDER BY revision.revision_number DESC
  LIMIT 25
$function$;

CREATE FUNCTION app_internal.read_owned_photobook_draft_revision(
  p_session_hash text,
  p_book_id uuid,
  p_revision_id uuid
)
RETURNS TABLE (
  id uuid,
  revision_number bigint,
  reason text,
  created_at timestamptz,
  created_by uuid,
  source_publication_id uuid,
  title text,
  description text,
  orientation text,
  pages jsonb
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $function$
  SELECT revision.id, revision.revision_number, revision.reason,
    revision.created_at, revision.created_by, revision.source_publication_id,
    revision.snapshot->>'title', revision.snapshot->>'description',
    revision.snapshot->>'orientation', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', snapshot.value->'id',
        'title', snapshot.value->'title',
        'pageOrder', snapshot.value->'pageOrder',
        'version', snapshot.value->'version',
        'accessMode', snapshot.value->'accessMode',
        'content', jsonb_build_object(
          'background', snapshot.value#>'{content,background}',
          'elements', visible.elements
        )
      ) ORDER BY snapshot.ordinal)
      FROM jsonb_array_elements(revision.snapshot->'pages')
        WITH ORDINALITY AS snapshot(value, ordinal)
      JOIN photobooks.pages page ON page.book_id = revision.book_id
        AND page.id = CASE WHEN pg_input_is_valid(snapshot.value->>'id','uuid')
          THEN (snapshot.value->>'id')::uuid END
      CROSS JOIN LATERAL (
        SELECT coalesce(jsonb_agg(element.value ORDER BY element.ordinal), '[]'::jsonb) AS elements
        FROM jsonb_array_elements(CASE
          WHEN jsonb_typeof(snapshot.value#>'{content,elements}') = 'array'
            THEN snapshot.value#>'{content,elements}' ELSE '[]'::jsonb END)
          WITH ORDINALITY AS element(value, ordinal)
        WHERE element.value->'hidden' IS DISTINCT FROM 'true'::jsonb
          AND (element.value->>'type' IN ('text','shape','sticker')
            OR (element.value->>'type' = 'image' AND EXISTS (
              SELECT 1 FROM media_library.media media
              WHERE media.id = CASE WHEN pg_input_is_valid(element.value->>'mediaId','uuid')
                THEN (element.value->>'mediaId')::uuid END
                AND app_internal.can_read_resource(p_session_hash, media.id)
                AND (element.value->>'variantId' IS NULL OR EXISTS (
                  SELECT 1 FROM media_library.media_variants variant
                  WHERE variant.id = CASE WHEN pg_input_is_valid(element.value->>'variantId','uuid')
                    THEN (element.value->>'variantId')::uuid END
                    AND variant.media_id = media.id AND variant.state = 'ready'
                ))
            )))
      ) visible
      WHERE app_internal.can_read_photobook_page(p_session_hash, p_book_id, page.id)
        OR app_internal.can_read_published_photobook_page(p_session_hash, p_book_id, page.id)
    ), '[]'::jsonb)
  FROM photobooks.photobook_draft_revisions revision
  JOIN photobooks.photobooks book ON book.id = revision.book_id
  JOIN account_platform.resources resource ON resource.id = book.id
  WHERE revision.id = p_revision_id AND revision.book_id = p_book_id
    AND resource.owner_id = app_internal.session_actor(p_session_hash)
    AND resource.module = 'M01' AND resource.kind = 'photobook'
    AND resource.deleted_at IS NULL AND resource.access_mode = 'standard'
    AND book.status NOT IN ('archived','trashed')
    AND app_internal.can_read_resource(p_session_hash, resource.id)
$function$;

REVOKE ALL ON FUNCTION app_internal.list_owned_photobook_draft_revisions(text,uuid,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_owned_photobook_draft_revision(text,uuid,uuid) FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.list_owned_photobook_draft_revisions(text,uuid,bigint)
      TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.read_owned_photobook_draft_revision(text,uuid,uuid)
      TO ourspace_runtime;
  END IF;
END;
$grant$;

DO $migration$
DECLARE
  function_definition text;
  original_definition text;
  publication_target text := $target$
  SELECT * INTO target FROM photobooks.photobook_publications
    WHERE id=p_revision_id AND book_id=p_book_id FOR SHARE;
  IF NOT FOUND OR jsonb_array_length(target.pages)=0 THEN
    RAISE EXCEPTION 'photobook publication unavailable' USING ERRCODE='42501';
  END IF;$target$;
  revision_target text := $target$
  SELECT * INTO target_revision FROM photobooks.photobook_draft_revisions
    WHERE id=p_revision_id AND book_id=p_book_id FOR SHARE;
  IF NOT FOUND OR jsonb_typeof(target_revision.snapshot->'pages') IS DISTINCT FROM 'array'
    OR jsonb_array_length(target_revision.snapshot->'pages')=0 THEN
    RAISE EXCEPTION 'photobook draft revision unavailable' USING ERRCODE='42501';
  END IF;
  SELECT * INTO target FROM photobooks.photobook_publications
    WHERE id=target_revision.source_publication_id AND book_id=p_book_id FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'photobook draft revision unavailable' USING ERRCODE='42501';
  END IF;
  target.title := target_revision.snapshot->>'title';
  target.description := target_revision.snapshot->>'description';
  target.orientation := target_revision.snapshot->>'orientation';
  target.pages := target_revision.snapshot->'pages';$target$;
BEGIN
  SELECT pg_get_functiondef(
    'app_internal.restore_photobook_publication(text,uuid,uuid,uuid,bigint,boolean)'::regprocedure
  ) INTO function_definition;
  original_definition := function_definition;
  function_definition := replace(function_definition,
    'app_internal.restore_photobook_publication(',
    'app_internal.restore_photobook_draft_revision(');
  function_definition := replace(function_definition,
    'p_publication_id uuid', 'p_revision_id uuid');
  function_definition := replace(function_definition,
    'p_publication_id', 'p_revision_id');
  function_definition := replace(function_definition,
    '  target photobooks.photobook_publications%ROWTYPE;',
    '  target photobooks.photobook_publications%ROWTYPE;' || E'\n' ||
      '  target_revision photobooks.photobook_draft_revisions%ROWTYPE;');
  function_definition := replace(function_definition, publication_target, revision_target);
  function_definition := replace(function_definition,
    'photobook.publication.restore', 'photobook.draft_revision.restore');
  function_definition := replace(function_definition,
    'photobook publication restore', 'photobook draft revision restore');
  function_definition := replace(function_definition,
    '    p_revision_id,jsonb_build_object(',
    '    target_revision.source_publication_id,jsonb_build_object(');
  function_definition := replace(function_definition,
    '''restore'',p_revision_id,',
    '''restore'',target_revision.source_publication_id,');

  IF function_definition = original_definition
    OR position('target_revision photobooks.photobook_draft_revisions%ROWTYPE' IN function_definition) = 0
    OR position('target_revision.source_publication_id' IN function_definition) = 0
    OR position('photobook.draft_revision.restore' IN function_definition) = 0
    OR position(revision_target IN function_definition) = 0 THEN
    RAISE EXCEPTION 'could not derive draft revision restore from publication restore';
  END IF;

  EXECUTE function_definition;
END;
$migration$;

REVOKE ALL ON FUNCTION app_internal.restore_photobook_draft_revision(text,uuid,uuid,uuid,bigint,boolean) FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.restore_photobook_draft_revision(text,uuid,uuid,uuid,bigint,boolean)
      TO ourspace_runtime;
  END IF;
END;
$grant$;
