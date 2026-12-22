-- M05: edit command replay still requires current event management access.
DO $fix$
DECLARE
  definition text;
  old_block text := $old$
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.event.edit' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar edit command conflict' USING ERRCODE='40001';
    END IF;
    RETURN p_expected_version+1;
  END IF;

  SELECT * INTO e FROM couple_calendar.events WHERE id=p_event FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash,p_event) OR NOT (
    e.owner_id=actor OR EXISTS(SELECT FROM account_platform.resource_grants g
      WHERE g.resource_id=p_event AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL)
  ) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
$old$;
  new_block text := $new$
  SELECT * INTO e FROM couple_calendar.events WHERE id=p_event FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(p_hash,p_event) OR NOT (
    e.owner_id=actor OR EXISTS(SELECT FROM account_platform.resource_grants g
      WHERE g.resource_id=p_event AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL)
  ) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;

  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.event.edit' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar edit command conflict' USING ERRCODE='40001';
    END IF;
    RETURN p_expected_version+1;
  END IF;
$new$;
BEGIN
  SELECT pg_get_functiondef(
    'app_internal.edit_calendar_event(text,uuid,uuid,bigint,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint)'::regprocedure
  ) INTO definition;
  IF position(old_block IN definition)=0 THEN
    RAISE EXCEPTION 'unable to locate calendar edit replay block';
  END IF;
  EXECUTE replace(definition,old_block,new_block);
END
$fix$;
