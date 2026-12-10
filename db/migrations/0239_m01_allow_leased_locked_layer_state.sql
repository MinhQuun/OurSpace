-- A locked layer still needs an object lease so its owner can safely unhide or unlock it.
-- The existing Page trigger continues to reject content/layout edits while locked.
DO $migration$
DECLARE
  v_function regprocedure;
  v_definition text;
  v_locked_predicate text := 'AND item.value->>''locked'' IS DISTINCT FROM ''true''';
BEGIN
  FOREACH v_function IN ARRAY ARRAY[
    'app_internal.acquire_photobook_element_edit_lease(text,uuid,uuid,uuid,text)'::regprocedure,
    'app_internal.renew_photobook_element_edit_lease(text,uuid,uuid,uuid,text)'::regprocedure
  ] LOOP
    v_definition:=pg_get_functiondef(v_function);
    IF position(v_locked_predicate IN v_definition)=0 THEN
      RAISE EXCEPTION 'expected locked-layer lease predicate missing for %',v_function;
    END IF;
    v_definition:=replace(v_definition,v_locked_predicate,'');
    EXECUTE v_definition;
  END LOOP;
END;
$migration$;
