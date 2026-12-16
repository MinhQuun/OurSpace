CREATE FUNCTION app_internal.read_photobook_presence_selection(
  p_session_hash text,p_book_id uuid,p_page_id uuid,p_element_id uuid
)
RETURNS TABLE(element_type text,element_position integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT visible.element_type,visible.position
  FROM (
    SELECT element.value->>'id' AS element_id,
      element.value->>'type' AS element_type,
      row_number() OVER (ORDER BY element.ordinality)::int AS position
    FROM photobooks.pages page
    CROSS JOIN LATERAL jsonb_array_elements(coalesce(page.content->'elements','[]'::jsonb))
      WITH ORDINALITY AS element(value,ordinality)
    WHERE page.id=p_page_id AND page.book_id=p_book_id
      AND element.value->>'hidden' IS DISTINCT FROM 'true'
  ) visible
  CROSS JOIN LATERAL app_internal.photobook_collaboration_access(
    p_session_hash,p_book_id,p_page_id
  ) access
  WHERE access.can_write
    AND visible.element_id=p_element_id::text
    AND visible.element_type IN ('image','text','shape','sticker')
  LIMIT 1
$function$;

REVOKE ALL ON FUNCTION
  app_internal.read_photobook_presence_selection(text,uuid,uuid,uuid)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION
  app_internal.read_photobook_presence_selection(text,uuid,uuid,uuid)
  TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION
      app_internal.read_photobook_presence_selection(text,uuid,uuid,uuid)
      TO ourspace_runtime;
  END IF;
END $$;
