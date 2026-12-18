DO $migration$
DECLARE
  function_signature text;
  function_definition text;
  original_definition text;
  membership_join text := 'JOIN account_platform.accounts a ON a.id=m.account_id';
  editor_check text := 'AND g.revoked_at IS NULL AND a.state=''active''';
BEGIN
  FOREACH function_signature IN ARRAY ARRAY[
    'app_internal.set_photobook_orientation(text,uuid,uuid,bigint,text,boolean)',
    'app_internal.restore_photobook_orientation(text,uuid,uuid,bigint,uuid,boolean)',
    'app_internal.list_photobook_orientation_recoveries(text,uuid)'
  ] LOOP
    SELECT pg_get_functiondef(function_signature::regprocedure)
      INTO function_definition;
    original_definition := function_definition;

    function_definition := replace(
      function_definition,
      membership_join,
      'JOIN account_platform.couple_spaces s ON s.id=m.space_id' || E'\n      ' || membership_join
    );
    function_definition := replace(
      function_definition,
      editor_check,
      'AND g.revoked_at IS NULL AND m.space_state=''active''' || E'\n          AND s.state=''active'' AND a.state=''active'''
    );

    IF function_definition = original_definition
      OR position('m.space_state=''active''' IN function_definition) = 0
      OR position('s.state=''active''' IN function_definition) = 0 THEN
      RAISE EXCEPTION 'could not add active Couple Space checks to %', function_signature;
    END IF;

    EXECUTE function_definition;
  END LOOP;
END;
$migration$;
