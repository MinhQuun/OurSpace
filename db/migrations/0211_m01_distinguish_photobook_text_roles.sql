DO $migration$
DECLARE
  function_name regprocedure;
  function_source text;
  old_fragment text;
  new_fragment text;
BEGIN
  function_name := 'app_internal.add_photobook_page_text_element(text,uuid,uuid,uuid,bigint,uuid,text,boolean)'::regprocedure;
  old_fragment := $$'id',p_element_id,'type','text','text',p_text,$$;
  new_fragment := $$'id',p_element_id,'type','text','text',p_text,'role','canvas',$$;
  SELECT pg_get_functiondef(function_name) INTO function_source;
  IF position(old_fragment IN function_source)=0 THEN
    RAISE EXCEPTION 'Expected M01 freeform text layer payload was not found';
  END IF;
  EXECUTE replace(function_source,old_fragment,new_fragment);

  function_name := 'app_internal.read_photobook_collaboration_document(text,uuid,uuid)'::regprocedure;
  old_fragment := $$WHERE e.value->>'type'='text' ORDER BY e.ordinality LIMIT 1$$;
  new_fragment := $$WHERE e.value->>'type'='text' AND e.value->>'role' IS DISTINCT FROM 'canvas' ORDER BY e.ordinality LIMIT 1$$;
  SELECT pg_get_functiondef(function_name) INTO function_source;
  IF position(old_fragment IN function_source)=0 THEN
    RAISE EXCEPTION 'Expected M01 collaboration body selector was not found';
  END IF;
  EXECUTE replace(function_source,old_fragment,new_fragment);

  function_name := 'app_internal.apply_photobook_collaboration_update(text,uuid,uuid,text,bytea,text,text)'::regprocedure;
  old_fragment := $$'id',document_row.text_element_id,'type','text','text',p_text$$;
  new_fragment := $$'id',document_row.text_element_id,'type','text','text',p_text,'role','body'$$;
  SELECT pg_get_functiondef(function_name) INTO function_source;
  IF position(old_fragment IN function_source)=0 THEN
    RAISE EXCEPTION 'Expected M01 collaboration body payload was not found';
  END IF;
  EXECUTE replace(function_source,old_fragment,new_fragment);
END;
$migration$;
