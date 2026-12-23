CREATE TABLE couple_calendar.personal_settings (
  account_id uuid PRIMARY KEY REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  week_start text NOT NULL DEFAULT 'monday' CHECK (week_start IN ('monday','sunday')),
  default_view text NOT NULL DEFAULT 'month' CHECK (default_view IN ('month','week','day','agenda')),
  show_personal boolean NOT NULL DEFAULT true,
  show_shared boolean NOT NULL DEFAULT true,
  show_counter boolean NOT NULL DEFAULT true,
  default_reminder_offsets integer[] NOT NULL DEFAULT '{}'
    CHECK (cardinality(default_reminder_offsets)<=4 AND
      default_reminder_offsets <@ ARRAY[0,10,30,60,1440]::integer[]),
  version bigint NOT NULL DEFAULT 1 CHECK (version>0),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE couple_calendar.personal_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE couple_calendar.personal_settings FORCE ROW LEVEL SECURITY;
REVOKE ALL ON couple_calendar.personal_settings FROM PUBLIC;

CREATE FUNCTION app_internal.read_calendar_preferences(p_hash text)
RETURNS TABLE(week_start text,default_view text,show_personal boolean,
  show_shared boolean,show_counter boolean,default_reminder_offsets integer[],version bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT coalesce(s.week_start,'monday'),coalesce(s.default_view,'month'),
    coalesce(s.show_personal,true),coalesce(s.show_shared,true),coalesce(s.show_counter,true),
    coalesce(s.default_reminder_offsets,'{}'::integer[]),coalesce(s.version,0)
  FROM account_platform.accounts a
  LEFT JOIN couple_calendar.personal_settings s ON s.account_id=a.id
  WHERE a.id=app_internal.session_actor(p_hash) AND a.state='active'
    AND EXISTS (SELECT FROM account_platform.sessions x WHERE x.account_id=a.id
      AND x.token_hash=p_hash AND x.revoked_at IS NULL AND x.expires_at>clock_timestamp())
$fn$;

CREATE FUNCTION app_internal.update_calendar_preferences(
  p_hash text,p_command uuid,p_expected bigint,p_week_start text,p_default_view text,
  p_show_personal boolean,p_show_shared boolean,p_show_counter boolean,p_offsets integer[]
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid:=app_internal.session_actor(p_hash); current_version bigint; next_version bigint;
  fingerprint text; prior app_internal.command_receipts%ROWTYPE;
BEGIN
  IF actor IS NULL OR p_command IS NULL OR p_expected IS NULL OR p_expected<0
    OR p_week_start NOT IN ('monday','sunday') OR p_default_view NOT IN ('month','week','day','agenda')
    OR p_show_personal IS NULL OR p_show_shared IS NULL OR p_show_counter IS NULL
    OR p_offsets IS NULL OR cardinality(p_offsets)>4 OR NOT (p_offsets <@ ARRAY[0,10,30,60,1440]::integer[]) THEN
    RAISE EXCEPTION 'invalid calendar preferences' USING ERRCODE='22023';
  END IF;
  PERFORM 1 FROM account_platform.accounts WHERE id=actor AND state='active' FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (SELECT FROM account_platform.sessions WHERE account_id=actor
    AND token_hash=p_hash AND revoked_at IS NULL AND expires_at>clock_timestamp()) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_expected,p_week_start,p_default_view,
    p_show_personal,p_show_shared,p_show_counter,p_offsets)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.preferences.update' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar preferences command conflict' USING ERRCODE='40001';
    END IF;
    RETURN (SELECT version FROM couple_calendar.personal_settings WHERE account_id=actor);
  END IF;
  SELECT version INTO current_version FROM couple_calendar.personal_settings WHERE account_id=actor FOR UPDATE;
  IF coalesce(current_version,0)<>p_expected THEN
    RAISE EXCEPTION 'calendar preferences version conflict' USING ERRCODE='40001';
  END IF;
  INSERT INTO couple_calendar.personal_settings(account_id,week_start,default_view,show_personal,
    show_shared,show_counter,default_reminder_offsets)
  VALUES(actor,p_week_start,p_default_view,p_show_personal,p_show_shared,p_show_counter,p_offsets)
  ON CONFLICT(account_id) DO UPDATE SET week_start=excluded.week_start,default_view=excluded.default_view,
    show_personal=excluded.show_personal,show_shared=excluded.show_shared,
    show_counter=excluded.show_counter,default_reminder_offsets=excluded.default_reminder_offsets,
    version=couple_calendar.personal_settings.version+1,updated_at=clock_timestamp()
  RETURNING version INTO next_version;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.preferences.update',fingerprint,actor);
  RETURN next_version;
END
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_calendar_preferences(text),
  app_internal.update_calendar_preferences(text,uuid,bigint,text,text,boolean,boolean,boolean,integer[]) FROM PUBLIC;
DO $runtime$
BEGIN
 IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
  GRANT EXECUTE ON FUNCTION app_internal.read_calendar_preferences(text),
    app_internal.update_calendar_preferences(text,uuid,bigint,text,text,boolean,boolean,boolean,integer[])
    TO ourspace_runtime;
 END IF;
END
$runtime$;
