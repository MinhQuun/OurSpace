-- Extend the existing versioned canvas commands to the new canonical shape kind.
-- Guard each replacement so future drift fails the migration instead of silently
-- leaving shapes without geometry, rotation, or lock/visibility support.
DO $migration$
DECLARE
  function_name regprocedure;
  function_source text;
  previous_filter text := $$IN ('text','image','sticker')$$;
  shape_filter text := $$IN ('text','image','sticker','shape')$$;
BEGIN
  FOREACH function_name IN ARRAY ARRAY[
    'app_internal.update_photobook_page_element_layout(text,uuid,uuid,uuid,bigint,uuid,jsonb,boolean)'::regprocedure,
    'app_internal.update_photobook_page_element_transform(text,uuid,uuid,uuid,bigint,uuid,numeric,text,boolean)'::regprocedure,
    'app_internal.set_photobook_page_element_state(text,uuid,uuid,uuid,bigint,uuid,boolean,boolean,boolean)'::regprocedure
  ] LOOP
    SELECT pg_get_functiondef(function_name) INTO function_source;
    IF position(shape_filter IN function_source)>0 THEN
      CONTINUE;
    END IF;
    IF position(previous_filter IN function_source)=0 THEN
      RAISE EXCEPTION 'Expected Photobook sticker element type guard was not found in %', function_name;
    END IF;
    EXECUTE replace(function_source,previous_filter,shape_filter);
  END LOOP;
END;
$migration$;
