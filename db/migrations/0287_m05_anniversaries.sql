-- M05 D08 / CC-09: an Anniversary is a canonical source date, not an Event.
CREATE TABLE couple_calendar.anniversaries (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  name text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 120),
  anniversary_type text NOT NULL CHECK (length(btrim(anniversary_type)) BETWEEN 1 AND 60),
  original_date date NOT NULL,
  reference_timezone text NOT NULL,
  yearly boolean NOT NULL DEFAULT true,
  feb_29_policy text NOT NULL DEFAULT 'feb_28'
    CHECK (feb_29_policy IN ('feb_28','mar_1')),
  counter_mode text NOT NULL DEFAULT 'elapsed'
    CHECK (counter_mode IN ('elapsed','ordinal')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  FOREIGN KEY (id,owner_id) REFERENCES account_platform.resources(id,owner_id) ON DELETE RESTRICT,
  CHECK (updated_at >= created_at)
);
ALTER TABLE couple_calendar.anniversaries ENABLE ROW LEVEL SECURITY;
ALTER TABLE couple_calendar.anniversaries FORCE ROW LEVEL SECURITY;
REVOKE ALL ON couple_calendar.anniversaries FROM PUBLIC;
CREATE INDEX m05_anniversaries_owner_date ON couple_calendar.anniversaries(owner_id,original_date,id);
INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES ('M05','anniversary','viewer'),('M05','anniversary','editor')
ON CONFLICT DO NOTHING;

CREATE FUNCTION app_internal.register_anniversary(
  p_session_hash text,p_command uuid,p_name text,p_type text,p_original_date date,
  p_reference_timezone text,p_yearly boolean,p_feb_29_policy text,p_counter_mode text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  anniversary_id uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_name IS NULL OR p_type IS NULL
    OR p_original_date IS NULL OR p_reference_timezone IS NULL OR p_yearly IS NULL
    OR p_feb_29_policy IS NULL OR p_counter_mode IS NULL THEN
    RAISE EXCEPTION 'invalid anniversary' USING ERRCODE='22023';
  END IF;
  IF length(btrim(p_name)) NOT BETWEEN 1 AND 120
    OR length(btrim(p_type)) NOT BETWEEN 1 AND 60
    OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=p_reference_timezone)
    OR p_feb_29_policy NOT IN ('feb_28','mar_1')
    OR p_counter_mode NOT IN ('elapsed','ordinal') THEN
    RAISE EXCEPTION 'invalid anniversary fields' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    btrim(p_name),btrim(p_type),p_original_date,p_reference_timezone,p_yearly,
    p_feb_29_policy,p_counter_mode
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'anniversary.register' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'anniversary command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;
  anniversary_id:=gen_random_uuid();
  INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
    VALUES(anniversary_id,'M05','anniversary',actor,'standard');
  INSERT INTO couple_calendar.anniversaries(
    id,owner_id,name,anniversary_type,original_date,reference_timezone,yearly,feb_29_policy,counter_mode
  ) VALUES (
    anniversary_id,actor,btrim(p_name),btrim(p_type),p_original_date,p_reference_timezone,
    p_yearly,p_feb_29_policy,p_counter_mode
  );
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','anniversary.register',fingerprint,anniversary_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','anniversary.register',anniversary_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',anniversary_id,1,'anniversary.registered');
  RETURN anniversary_id;
END;
$function$;

CREATE FUNCTION app_internal.list_anniversaries(p_session_hash text)
RETURNS TABLE(
  id uuid,name text,anniversary_type text,original_date date,reference_timezone text,
  yearly boolean,feb_29_policy text,counter_mode text,local_today date,days_elapsed integer,
  created_at timestamptz,updated_at timestamptz,version bigint
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT a.id,a.name,a.anniversary_type,a.original_date,a.reference_timezone,a.yearly,
    a.feb_29_policy,a.counter_mode,(statement_timestamp() AT TIME ZONE a.reference_timezone)::date,
    greatest(((statement_timestamp() AT TIME ZONE a.reference_timezone)::date-a.original_date),0)::integer,
    a.created_at,a.updated_at,a.version
  FROM couple_calendar.anniversaries a JOIN account_platform.resources r ON r.id=a.id
  WHERE r.module='M05' AND r.kind='anniversary' AND app_internal.can_read_resource(p_session_hash,a.id)
  ORDER BY a.original_date,a.id
$function$;

REVOKE ALL ON FUNCTION app_internal.register_anniversary(text,uuid,text,text,date,text,boolean,text,text),
  app_internal.list_anniversaries(text) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.register_anniversary(text,uuid,text,text,date,text,boolean,text,text),
      app_internal.list_anniversaries(text) TO ourspace_runtime;
  END IF;
END
$runtime$;
