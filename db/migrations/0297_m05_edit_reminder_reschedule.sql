-- Reminder rescheduling after an Event edit must retain each recipient's
-- timezone without joining from the UPDATE target into its FROM clause.
CREATE FUNCTION app_internal.calendar_edit_recipient_timezone(p_recipient uuid)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT coalesce((SELECT pref.timezone FROM account_platform.personal_preferences pref
    WHERE pref.user_id=p_recipient),'Asia/Ho_Chi_Minh')
$fn$;
REVOKE ALL ON FUNCTION app_internal.calendar_edit_recipient_timezone(uuid) FROM PUBLIC;

DO $fix$
DECLARE definition text;
BEGIN
  SELECT pg_get_functiondef(
    'app_internal.edit_calendar_event(text,uuid,uuid,bigint,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint)'::regprocedure
  ) INTO definition;
  definition:=replace(definition,
    'coalesce(pref.timezone,''Asia/Ho_Chi_Minh'')',
    'app_internal.calendar_edit_recipient_timezone(c.recipient_id)');
  definition:=replace(definition,
    E'\n  LEFT JOIN account_platform.personal_preferences pref ON pref.user_id=c.recipient_id',
    '');
  IF position('pref.timezone' IN definition)>0 OR position('LEFT JOIN account_platform.personal_preferences pref' IN definition)>0 THEN
    RAISE EXCEPTION 'unable to repair calendar reminder edit projection';
  END IF;
  EXECUTE definition;
END
$fix$;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.edit_calendar_event(
      text,uuid,uuid,bigint,text,text,text,boolean,date,date,text,
      timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint
    ) TO ourspace_runtime;
  END IF;
END
$runtime$;
