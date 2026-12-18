-- M01: recheck actual session expiry after waiting for an element lease lock.
-- Preserve the current canvas-type/recovery predicates, ACLs, ownership and grants.
DO $migration$
DECLARE
  v_function regprocedure;
  v_definition text;
  v_predicate text := 's.expires_at>statement_timestamp()';
  v_occurrences integer;
BEGIN
  FOREACH v_function IN ARRAY ARRAY[
    'app_internal.acquire_photobook_element_edit_lease(text,uuid,uuid,uuid,text)'::regprocedure,
    'app_internal.renew_photobook_element_edit_lease(text,uuid,uuid,uuid,text)'::regprocedure,
    'app_internal.release_photobook_element_edit_lease(text,uuid,uuid,uuid,text)'::regprocedure
  ] LOOP
    v_definition:=pg_get_functiondef(v_function);
    v_occurrences:=(length(v_definition)-length(replace(v_definition,v_predicate,'')))/length(v_predicate);
    IF v_occurrences<>2 THEN
      RAISE EXCEPTION 'expected pre/post-lock session expiry predicates missing for %',v_function;
    END IF;
    v_definition:=replace(v_definition,v_predicate,'s.expires_at>clock_timestamp()');
    EXECUTE v_definition;
  END LOOP;
END;
$migration$;
