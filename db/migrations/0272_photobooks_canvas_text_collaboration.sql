-- M01 UC-05. One Yjs snapshot per live freeform text layer.
CREATE TABLE photobooks.canvas_text_documents (
  page_id uuid NOT NULL REFERENCES photobooks.pages(id) ON DELETE CASCADE,
  element_id uuid NOT NULL,
  epoch uuid NOT NULL DEFAULT gen_random_uuid(),
  revision bigint NOT NULL DEFAULT 0,
  materialized text NOT NULL,
  state_bytes bytea,
  PRIMARY KEY (page_id,element_id)
);
ALTER TABLE photobooks.canvas_text_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE photobooks.canvas_text_documents FORCE ROW LEVEL SECURITY;
REVOKE ALL ON photobooks.canvas_text_documents FROM PUBLIC;

-- Expire sessions on restore, deletion, locking or an out-of-band text edit.
-- A normal merge sets materialized before changing the Page in the same transaction.
CREATE FUNCTION app_internal.invalidate_canvas_text()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  DELETE FROM photobooks.canvas_text_documents d
  WHERE d.page_id=NEW.id AND (
    NEW.collaboration_generation<>OLD.collaboration_generation OR NOT EXISTS (
      SELECT FROM jsonb_array_elements(NEW.content->'elements') e
      WHERE e->>'id'=d.element_id::text AND e->>'type'='text' AND e->>'role'='canvas'
        AND e->>'locked' IS DISTINCT FROM 'true' AND e->>'text'=d.materialized
    )
  );
  RETURN NEW;
END;
$function$;
CREATE TRIGGER invalidate_canvas_text AFTER UPDATE OF content,collaboration_generation
  ON photobooks.pages FOR EACH ROW EXECUTE FUNCTION app_internal.invalidate_canvas_text();

CREATE FUNCTION app_internal.open_canvas_text(
  p_session text,p_book uuid,p_page uuid,p_generation bigint,p_element uuid
) RETURNS TABLE(epoch uuid,revision bigint,materialized text,state_bytes bytea,page_version bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE v_text text;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended(p_book::text||':'||p_page::text,0));
  IF p_generation IS NULL OR p_generation IS DISTINCT FROM
    app_internal.read_photobook_collaboration_generation(p_session,p_book,p_page) THEN
    RAISE EXCEPTION 'canvas unavailable' USING ERRCODE='42501';
  END IF;
  SELECT p.version,e->>'text' INTO page_version,v_text
    FROM photobooks.pages p CROSS JOIN LATERAL jsonb_array_elements(p.content->'elements') e
    WHERE p.id=p_page AND p.book_id=p_book AND p.collaboration_generation=p_generation
      AND e->>'id'=p_element::text AND e->>'type'='text' AND e->>'role'='canvas'
      AND e->>'locked' IS DISTINCT FROM 'true' AND jsonb_typeof(e->'text')='string'
    FOR SHARE OF p;
  IF NOT FOUND THEN RAISE EXCEPTION 'canvas unavailable' USING ERRCODE='42501'; END IF;
  INSERT INTO photobooks.canvas_text_documents(page_id,element_id,materialized)
    VALUES(p_page,p_element,v_text) ON CONFLICT DO NOTHING;
  RETURN QUERY SELECT d.epoch,d.revision,d.materialized,d.state_bytes,page_version
    FROM photobooks.canvas_text_documents d WHERE d.page_id=p_page AND d.element_id=p_element
      AND d.materialized=v_text;
END;
$function$;

CREATE FUNCTION app_internal.save_canvas_text(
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
  IF p_state IS NULL OR octet_length(p_state)=0 OR p_text IS NULL THEN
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

REVOKE ALL ON FUNCTION app_internal.invalidate_canvas_text(),
  app_internal.open_canvas_text(text,uuid,uuid,bigint,uuid),
  app_internal.save_canvas_text(text,uuid,uuid,bigint,uuid,uuid,bigint,bytea,text) FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.open_canvas_text(text,uuid,uuid,bigint,uuid),
      app_internal.save_canvas_text(text,uuid,uuid,bigint,uuid,uuid,bigint,bytea,text) TO ourspace_runtime;
  END IF;
END;
$grant$;
