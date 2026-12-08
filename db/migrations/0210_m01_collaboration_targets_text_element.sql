DO $migration$
DECLARE
  function_name regprocedure :=
    'app_internal.apply_photobook_collaboration_update(text,uuid,uuid,text,bytea,text,text)'::regprocedure;
  function_source text;
  old_target text := $$WHERE e.value->>'type'='text' ORDER BY e.ordinality LIMIT 1;$$;
  new_target text := $$WHERE e.value->>'type'='text' AND e.value->>'id'=document_row.text_element_id ORDER BY e.ordinality LIMIT 1;$$;
BEGIN
  SELECT pg_get_functiondef(function_name) INTO function_source;
  IF position(old_target IN function_source)=0 THEN
    RAISE EXCEPTION 'Expected M01 collaboration text-element selector was not found';
  END IF;
  EXECUTE replace(function_source,old_target,new_target);
END;
$migration$;
