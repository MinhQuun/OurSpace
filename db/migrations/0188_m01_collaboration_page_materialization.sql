CREATE TABLE m01.photobook_collaboration_documents (
  book_id uuid NOT NULL REFERENCES m01.photobooks(id) ON DELETE CASCADE,
  page_id uuid PRIMARY KEY REFERENCES m01.pages(id) ON DELETE CASCADE,
  base_title text NOT NULL,
  base_text text NOT NULL,
  text_element_id text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (book_id,page_id)
);

REVOKE ALL ON m01.photobook_collaboration_documents FROM PUBLIC;

CREATE FUNCTION app_internal.read_photobook_collaboration_document(
  p_session_hash text,
  p_book_id uuid,
  p_page_id uuid
)
RETURNS TABLE(base_title text,base_text text,text_element_id text)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE access_row record; initial_title text; initial_text text; initial_element_id text;
BEGIN
  SELECT * INTO access_row FROM app_internal.photobook_collaboration_access(p_session_hash,p_book_id,p_page_id);
  IF NOT FOUND OR NOT access_row.can_write THEN
    RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_book_id::text||':'||p_page_id::text,0));
  SELECT p.title,
    coalesce((SELECT e.value->>'text' FROM jsonb_array_elements(p.content->'elements') WITH ORDINALITY e(value,ordinality)
      WHERE e.value->>'type'='text' ORDER BY e.ordinality LIMIT 1),''),
    coalesce((SELECT e.value->>'id' FROM jsonb_array_elements(p.content->'elements') WITH ORDINALITY e(value,ordinality)
      WHERE e.value->>'type'='text' ORDER BY e.ordinality LIMIT 1),gen_random_uuid()::text)
  INTO initial_title,initial_text,initial_element_id
  FROM m01.pages p JOIN m01.photobooks b ON b.id=p.book_id
  JOIN m10.resources r ON r.id=p.id AND r.deleted_at IS NULL
  WHERE p.id=p_page_id AND p.book_id=p_book_id AND b.status='draft';
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE='42501'; END IF;
  INSERT INTO m01.photobook_collaboration_documents(book_id,page_id,base_title,base_text,text_element_id)
    VALUES(p_book_id,p_page_id,initial_title,initial_text,initial_element_id)
    ON CONFLICT(page_id) DO NOTHING;
  RETURN QUERY SELECT d.base_title,d.base_text,d.text_element_id
    FROM m01.photobook_collaboration_documents d
    WHERE d.book_id=p_book_id AND d.page_id=p_page_id;
END;
$function$;

CREATE FUNCTION app_internal.apply_photobook_collaboration_update(
  p_session_hash text,
  p_book_id uuid,
  p_page_id uuid,
  p_update_hash text,
  p_update_bytes bytea,
  p_title text,
  p_text text
)
RETURNS TABLE(revision bigint,inserted boolean)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE access_row record; document_row m01.photobook_collaboration_documents%ROWTYPE;
  stored_revision bigint; did_insert boolean; page_content jsonb; target_ordinal bigint;
  updated_elements jsonb; changed integer;
BEGIN
  IF p_title IS NULL OR btrim(p_title)='' OR p_text IS NULL THEN
    RAISE EXCEPTION 'invalid collaboration page state' USING ERRCODE='22023';
  END IF;
  SELECT * INTO access_row FROM app_internal.photobook_collaboration_access(p_session_hash,p_book_id,p_page_id);
  IF NOT FOUND OR NOT access_row.can_write THEN
    RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_book_id::text||':'||p_page_id::text,0));
  SELECT * INTO document_row FROM m01.photobook_collaboration_documents d
    WHERE d.book_id=p_book_id AND d.page_id=p_page_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'collaboration document not initialized' USING ERRCODE='40001'; END IF;
  SELECT s.revision,s.inserted INTO stored_revision,did_insert
    FROM app_internal.store_photobook_collaboration_update(
      p_session_hash,p_book_id,p_page_id,p_update_hash,p_update_bytes
    ) s;
  IF NOT did_insert THEN RETURN QUERY SELECT stored_revision,false; RETURN; END IF;
  SELECT p.content INTO page_content FROM m01.pages p JOIN m01.photobooks b ON b.id=p.book_id
    JOIN m10.resources r ON r.id=p.id AND r.deleted_at IS NULL
    WHERE p.id=p_page_id AND p.book_id=p_book_id AND b.status='draft' FOR UPDATE OF p;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE='42501'; END IF;
  SELECT e.ordinality INTO target_ordinal
    FROM jsonb_array_elements(page_content->'elements') WITH ORDINALITY e(value,ordinality)
    WHERE e.value->>'type'='text' ORDER BY e.ordinality LIMIT 1;
  SELECT coalesce(jsonb_agg(
    CASE WHEN e.ordinality=target_ordinal
      THEN jsonb_set(e.value,'{text}',to_jsonb(p_text),true)
      ELSE e.value END ORDER BY e.ordinality
  ),'[]'::jsonb) INTO updated_elements
  FROM jsonb_array_elements(page_content->'elements') WITH ORDINALITY e(value,ordinality);
  IF target_ordinal IS NULL THEN
    updated_elements:=updated_elements||jsonb_build_array(jsonb_build_object(
      'id',document_row.text_element_id,'type','text','text',p_text
    ));
  END IF;
  UPDATE m01.pages p SET title=p_title,
    content=jsonb_set(page_content,'{elements}',updated_elements,true),version=p.version+1
    WHERE p.id=p_page_id AND p.book_id=p_book_id;
  GET DIAGNOSTICS changed=ROW_COUNT;
  IF changed<>1 THEN RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE='42501'; END IF;
  UPDATE m01.photobooks b SET version=b.version+1,updated_at=clock_timestamp()
    WHERE b.id=p_book_id AND b.status='draft';
  UPDATE m01.photobook_collaboration_documents d SET updated_at=clock_timestamp()
    WHERE d.book_id=p_book_id AND d.page_id=p_page_id;
  RETURN QUERY SELECT stored_revision,true;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.read_photobook_collaboration_document(text,uuid,uuid),
  app_internal.apply_photobook_collaboration_update(text,uuid,uuid,text,bytea,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.read_photobook_collaboration_document(text,uuid,uuid),
  app_internal.apply_photobook_collaboration_update(text,uuid,uuid,text,bytea,text,text) TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.read_photobook_collaboration_document(text,uuid,uuid),
      app_internal.apply_photobook_collaboration_update(text,uuid,uuid,text,bytea,text,text) TO ourspace_runtime;
  END IF;
END $$;
