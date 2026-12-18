-- UC-05 text edits retain the established M01 10,000-character canvas bound.
CREATE OR REPLACE FUNCTION app_internal.save_canvas_text(
  p_session text,p_book uuid,p_page uuid,p_generation bigint,p_element uuid,
  p_epoch uuid,p_revision bigint,p_state bytea,p_text text
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  current_doc record;
  lease_hash text := encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
BEGIN
  SELECT * INTO current_doc FROM app_internal.open_canvas_text(
    p_session,p_book,p_page,p_generation,p_element);
  IF NOT FOUND OR current_doc.epoch IS DISTINCT FROM p_epoch OR
     current_doc.revision IS DISTINCT FROM p_revision THEN
    RAISE EXCEPTION 'canvas changed' USING ERRCODE='40001';
  END IF;
  IF p_state IS NULL OR octet_length(p_state)=0 OR p_text IS NULL OR char_length(p_text)>10000 THEN
    RAISE EXCEPTION 'invalid canvas state' USING ERRCODE='22023';
  END IF;
  IF NOT EXISTS (SELECT FROM app_internal.acquire_photobook_element_edit_lease(
    p_session,p_book,p_page,p_element,lease_hash) WHERE acquired) THEN
    RAISE EXCEPTION 'canvas busy' USING ERRCODE='55P03';
  END IF;
  UPDATE photobooks.canvas_text_documents SET state_bytes=p_state,materialized=p_text,
    revision=revision+1 WHERE page_id=p_page AND element_id=p_element;
  PERFORM app_internal.edit_photobook_canvas_text(p_session,gen_random_uuid(),p_book,p_page,
    current_doc.page_version,p_element,p_text,true,lease_hash);
  PERFORM app_internal.release_photobook_element_edit_lease(p_session,p_book,p_page,p_element,lease_hash);
  RETURN current_doc.revision+1;
END;
$function$;
