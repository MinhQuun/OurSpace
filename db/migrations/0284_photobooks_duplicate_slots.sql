-- Duplicate Page and Duplicate Book allocate a new ID for every layer in
-- source order. Translate only the recorded slot bindings, including holes.
CREATE FUNCTION app_internal.rebind_photobook_slots(p_source jsonb,p_copy jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT CASE WHEN jsonb_typeof(p_source->'templateSlotIds')='array'
    THEN jsonb_set(p_copy,'{templateSlotIds}',(
      SELECT coalesce(jsonb_agg((
        SELECT CASE WHEN count(*)=1 THEN (p_copy->'elements'->(min(layer.n)::integer-1))->'id' END
        FROM jsonb_array_elements(p_source->'elements') WITH ORDINALITY layer(item,n)
        WHERE layer.item->'id'=slot.item AND jsonb_typeof(slot.item)='string'
      ) ORDER BY slot.n),'[]'::jsonb)
      FROM jsonb_array_elements(p_source->'templateSlotIds') WITH ORDINALITY slot(item,n)
    )) ELSE p_copy END
$fn$;
REVOKE ALL ON FUNCTION app_internal.rebind_photobook_slots(jsonb,jsonb) FROM PUBLIC,ourspace_runtime;

-- The Book copy command already registers its own usage links. A Page
-- copy also needs a distinct link for each filled slot before replacement.
CREATE FUNCTION app_internal.link_copied_photobook_slots(
  p_session_hash text,p_book uuid,p_page uuid,p_content jsonb
) RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  item jsonb;
  media uuid;
  variant uuid;
  source_owner uuid;
  audience uuid;
BEGIN
  FOR item IN SELECT layer FROM jsonb_array_elements(p_content->'elements') layer
    WHERE layer->>'type'='image' AND (p_content->'templateSlotIds') ? (layer->>'id')
  LOOP
    media:=(item->>'mediaId')::uuid;
    variant:=(item->>'variantId')::uuid;
    SELECT r.owner_id INTO source_owner FROM account_platform.resources r
      JOIN media_library.media_variants v ON v.media_id=r.id AND v.id=variant
      WHERE r.id=media AND r.module='M02' AND r.kind='media' AND r.deleted_at IS NULL
        AND r.access_mode='standard' AND v.state='ready' AND v.mime_type LIKE 'image/%'
        AND app_internal.can_read_resource(p_session_hash,r.id) FOR SHARE OF r,v;
    IF NOT FOUND THEN RAISE EXCEPTION 'Copied photo denied' USING ERRCODE='42501'; END IF;
    FOR audience IN SELECT owner_id FROM photobooks.photobooks WHERE id=p_book UNION
      SELECT g.grantee_id FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id
        JOIN photobooks.pages p ON p.id=p_page
        WHERE g.resource_id=CASE WHEN p.access_mode='private' THEN p.id ELSE p_book END
          AND g.role IN ('viewer','commenter','editor') AND g.revoked_at IS NULL AND s.state='active'
    LOOP
      IF audience<>source_owner THEN
        PERFORM 1 FROM account_platform.resource_grants g
          JOIN account_platform.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=media AND g.grantee_id=audience AND g.revoked_at IS NULL
            AND g.role IN ('viewer','commenter','editor') AND s.state='active' FOR SHARE OF g,s;
        IF NOT FOUND THEN RAISE EXCEPTION 'Copied photo audience denied' USING ERRCODE='42501'; END IF;
      END IF;
    END LOOP;
    PERFORM app_internal.register_media_usage_link(
      p_session_hash,gen_random_uuid(),media,variant,'M01',p_page,(item->>'id')::uuid,'photobook_page',true);
  END LOOP;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.link_copied_photobook_slots(text,uuid,uuid,jsonb) FROM PUBLIC,ourspace_runtime;

DO $migration$
DECLARE
  definition text;
  marker text;
BEGIN
  definition:=pg_get_functiondef('app_internal.duplicate_photobook(text,uuid,uuid,bigint)'::regprocedure);
  marker:='v_page_id:=gen_random_uuid();';
  IF length(definition)-length(replace(definition,marker,''))<>length(marker) THEN
    RAISE EXCEPTION 'Book duplicate allocation changed';
  END IF;
  EXECUTE replace(definition,marker,
    'v_page_content:=app_internal.rebind_photobook_slots(v_page.content,v_page_content); '||marker);

  definition:=pg_get_functiondef('app_internal.create_photobook_page(text,uuid,uuid,bigint,uuid,bigint)'::regprocedure);
  marker:='VALUES(page_id,p_book_id,owner_id,page_position,page_title,page_content,page_access);';
  IF length(definition)-length(replace(definition,marker,''))<>length(marker) THEN
    RAISE EXCEPTION 'Page duplicate allocation changed';
  END IF;
  EXECUTE replace(definition,marker,$new$VALUES(page_id,p_book_id,owner_id,page_position,page_title,
      CASE WHEN p_source_page_id IS NULL THEN page_content
        ELSE app_internal.rebind_photobook_slots(source_page.content,page_content) END,page_access);
  IF p_source_page_id IS NOT NULL AND page_content ? 'templateSlotIds' THEN
    PERFORM app_internal.link_copied_photobook_slots(p_session_hash,p_book_id,page_id,
      app_internal.rebind_photobook_slots(source_page.content,page_content));
  END IF;$new$);
END;
$migration$;
