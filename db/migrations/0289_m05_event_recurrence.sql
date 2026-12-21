CREATE TABLE couple_calendar.event_series (
  event_id uuid PRIMARY KEY REFERENCES couple_calendar.events(id) ON DELETE CASCADE,
  recurrence_rule jsonb NOT NULL CHECK (jsonb_typeof(recurrence_rule)='object'),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  version bigint NOT NULL DEFAULT 1 CHECK (version>0),
  CHECK (updated_at>=created_at),
  CHECK (recurrence_rule->>'frequency' IN ('daily','weekly','monthly','yearly','custom')),
  CHECK ((recurrence_rule->>'interval') ~ '^[1-9][0-9]?$'),
  CHECK (NOT (recurrence_rule ? 'count' AND recurrence_rule ? 'endDate'))
);

CREATE TABLE couple_calendar.event_occurrence_exceptions (
  series_event_id uuid NOT NULL REFERENCES couple_calendar.event_series(event_id) ON DELETE CASCADE,
  original_date date NOT NULL,
  override_start_date date,
  is_cancelled boolean NOT NULL DEFAULT false,
  created_by uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  version bigint NOT NULL DEFAULT 1 CHECK (version>0),
  PRIMARY KEY(series_event_id,original_date),
  CHECK (NOT is_cancelled OR override_start_date IS NULL)
);
ALTER TABLE couple_calendar.event_series ENABLE ROW LEVEL SECURITY;
ALTER TABLE couple_calendar.event_series FORCE ROW LEVEL SECURITY;
ALTER TABLE couple_calendar.event_occurrence_exceptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE couple_calendar.event_occurrence_exceptions FORCE ROW LEVEL SECURITY;
REVOKE ALL ON couple_calendar.event_series,couple_calendar.event_occurrence_exceptions FROM PUBLIC;
CREATE INDEX m05_event_series_rule_frequency ON couple_calendar.event_series((recurrence_rule->>'frequency'));
CREATE TABLE couple_calendar.event_recurrence_commands (
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  command_id uuid NOT NULL,
  request_hash text NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
  event_id uuid NOT NULL REFERENCES account_platform.resources(id) ON DELETE RESTRICT,
  PRIMARY KEY(actor_id,command_id)
);
ALTER TABLE couple_calendar.event_recurrence_commands ENABLE ROW LEVEL SECURITY;
ALTER TABLE couple_calendar.event_recurrence_commands FORCE ROW LEVEL SECURITY;
REVOKE ALL ON couple_calendar.event_recurrence_commands FROM PUBLIC;

CREATE FUNCTION app_internal.register_calendar_event_with_recurrence(
  p_session_hash text,p_command uuid,p_title text,p_category text,p_description text,
  p_status text,p_is_all_day boolean,p_start_date date,p_end_date date,p_time_zone text,
  p_start_local timestamp without time zone,p_start_at timestamptz,p_start_offset_minutes smallint,
  p_end_local timestamp without time zone,p_end_at timestamptz,p_end_offset_minutes smallint,
  p_recurrence_rule jsonb
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  v_event_id uuid;
  existing_rule jsonb;
  actor uuid;
  rule_hash text;
  prior_hash text;
BEGIN
  IF p_recurrence_rule IS NOT NULL THEN
    IF jsonb_typeof(p_recurrence_rule)<>'object'
      OR p_recurrence_rule->>'frequency' NOT IN ('daily','weekly','monthly','yearly','custom')
      OR coalesce((p_recurrence_rule->>'interval')::integer,0) NOT BETWEEN 1 AND 52
      OR (p_recurrence_rule ? 'count' AND p_recurrence_rule ? 'endDate')
      OR (p_recurrence_rule ? 'count' AND coalesce((p_recurrence_rule->>'count')::integer,0) NOT BETWEEN 1 AND 1000)
      OR (p_recurrence_rule ? 'endDate' AND (p_recurrence_rule->>'endDate') !~ '^\d{4}-\d{2}-\d{2}$')
      OR (p_recurrence_rule->>'frequency'='custom' AND p_recurrence_rule->>'unit' NOT IN ('day','week','month','year')) THEN
      RAISE EXCEPTION 'invalid recurrence rule' USING ERRCODE='22023';
    END IF;
  END IF;
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501'; END IF;
  rule_hash:=encode(sha256(convert_to(coalesce(p_recurrence_rule,'null'::jsonb)::text,'UTF8')),'hex');
  SELECT request_hash INTO prior_hash FROM couple_calendar.event_recurrence_commands
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND AND prior_hash<>rule_hash THEN
    RAISE EXCEPTION 'recurrence command conflict' USING ERRCODE='40001';
  END IF;
  v_event_id:=app_internal.register_calendar_event(
    p_session_hash,p_command,p_title,p_category,p_description,p_status,p_is_all_day,
    p_start_date,p_end_date,p_time_zone,p_start_local,p_start_at,p_start_offset_minutes,
    p_end_local,p_end_at,p_end_offset_minutes
  );
  INSERT INTO couple_calendar.event_recurrence_commands(actor_id,command_id,request_hash,event_id)
    VALUES(actor,p_command,rule_hash,v_event_id) ON CONFLICT(actor_id,command_id) DO NOTHING;
  SELECT request_hash INTO prior_hash FROM couple_calendar.event_recurrence_commands
    WHERE actor_id=actor AND command_id=p_command;
  IF prior_hash<>rule_hash THEN RAISE EXCEPTION 'recurrence command conflict' USING ERRCODE='40001'; END IF;
  IF p_recurrence_rule IS NOT NULL THEN
    SELECT recurrence_rule INTO existing_rule FROM couple_calendar.event_series WHERE event_series.event_id=v_event_id;
    IF FOUND AND existing_rule<>p_recurrence_rule THEN RAISE EXCEPTION 'recurrence command conflict' USING ERRCODE='40001'; END IF;
    INSERT INTO couple_calendar.event_series(event_id,recurrence_rule)
      VALUES(v_event_id,p_recurrence_rule) ON CONFLICT(event_id) DO NOTHING;
  END IF;
  RETURN v_event_id;
END;
$function$;

CREATE FUNCTION app_internal.list_calendar_event_recurrence(p_session_hash text,p_from date,p_through date)
RETURNS TABLE(
  event_id uuid,id uuid,title text,category text,description text,status text,is_all_day boolean,
  start_date date,end_date date,time_zone text,start_local timestamp without time zone,
  start_at timestamptz,start_offset_minutes smallint,end_local timestamp without time zone,
  end_at timestamptz,end_offset_minutes smallint,created_at timestamptz,updated_at timestamptz,
  version bigint,recurrence_rule jsonb,exceptions jsonb
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT s.event_id,e.id,e.title,e.category,e.description,e.status,e.is_all_day,e.start_date,e.end_date,
    e.time_zone,e.start_local,e.start_at,e.start_offset_minutes,e.end_local,e.end_at,e.end_offset_minutes,
    e.created_at,e.updated_at,e.version,s.recurrence_rule,coalesce(x.exceptions,'{}'::jsonb)
  FROM couple_calendar.event_series s
  JOIN couple_calendar.events e ON e.id=s.event_id
  JOIN account_platform.resources r ON r.id=e.id AND r.module='M05' AND r.kind='event'
  LEFT JOIN LATERAL (
    SELECT jsonb_object_agg(to_char(exception.original_date,'YYYY-MM-DD'),
      jsonb_build_object('startDate',coalesce(exception.override_start_date,exception.original_date), 'cancelled',exception.is_cancelled)) AS exceptions
    FROM couple_calendar.event_occurrence_exceptions exception
    WHERE exception.series_event_id=s.event_id AND exception.original_date BETWEEN p_from-366 AND p_through+366
  ) x ON true
  WHERE app_internal.can_read_resource(p_session_hash,s.event_id)
    AND p_from IS NOT NULL AND p_through IS NOT NULL AND p_through>=p_from AND p_through<=p_from+366
    AND e.start_date<=p_through
$function$;

CREATE FUNCTION app_internal.set_calendar_event_exception(
  p_session_hash text,p_command uuid,p_series_event_id uuid,p_original_date date,
  p_override_start_date date,p_is_cancelled boolean
)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_series_event_id IS NULL OR p_original_date IS NULL
    OR p_is_cancelled IS NULL OR (p_is_cancelled AND p_override_start_date IS NOT NULL) THEN
    RAISE EXCEPTION 'invalid recurrence exception' USING ERRCODE='22023';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM account_platform.resources resource
    WHERE resource.id=p_series_event_id AND resource.deleted_at IS NULL
      AND (resource.owner_id=actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants grant_row
        JOIN account_platform.couple_spaces space_row ON space_row.id=grant_row.space_id
        WHERE grant_row.resource_id=resource.id AND grant_row.grantee_id=actor
          AND grant_row.role='editor' AND grant_row.revoked_at IS NULL AND space_row.state='active'
      ))
  ) OR NOT EXISTS (SELECT 1 FROM couple_calendar.event_series WHERE event_id=p_series_event_id) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_series_event_id,p_original_date,p_override_start_date,p_is_cancelled)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.event.exception' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar exception command conflict' USING ERRCODE='22023';
    END IF;
    RETURN true;
  END IF;
  INSERT INTO couple_calendar.event_occurrence_exceptions(series_event_id,original_date,override_start_date,is_cancelled,created_by)
    VALUES(p_series_event_id,p_original_date,p_override_start_date,p_is_cancelled,actor)
    ON CONFLICT(series_event_id,original_date) DO UPDATE SET
      override_start_date=excluded.override_start_date,is_cancelled=excluded.is_cancelled,
      updated_at=clock_timestamp(),version=couple_calendar.event_occurrence_exceptions.version+1;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.event.exception',fingerprint,p_series_event_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.event.exception',p_series_event_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    SELECT gen_random_uuid(),actor,p_command,'M05',s.event_id,s.version+1,'calendar.event.exception'
      FROM couple_calendar.event_series s WHERE s.event_id=p_series_event_id;
  UPDATE couple_calendar.event_series SET updated_at=clock_timestamp(),version=version+1 WHERE event_id=p_series_event_id;
  RETURN true;
END;
$function$;

CREATE FUNCTION app_internal.set_calendar_event_occurrence_scope(
  p_session_hash text,p_command uuid,p_series_event_id uuid,p_original_date date,
  p_scope text,p_override_start_date date,p_is_cancelled boolean
)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  series_row couple_calendar.event_series%ROWTYPE;
  event_start_date date;
  event_revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_series_event_id IS NULL OR p_original_date IS NULL
    OR p_scope IS NULL OR p_scope NOT IN ('this_occurrence','this_and_following','entire_series')
    OR p_is_cancelled IS NULL OR (p_is_cancelled AND p_override_start_date IS NOT NULL)
    OR (NOT p_is_cancelled AND (p_scope<>'this_occurrence' OR p_override_start_date IS NULL)) THEN
    RAISE EXCEPTION 'invalid recurrence scope' USING ERRCODE='22023';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM account_platform.resources resource
    WHERE resource.id=p_series_event_id AND resource.deleted_at IS NULL
      AND (resource.owner_id=actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants grant_row
        JOIN account_platform.couple_spaces space_row ON space_row.id=grant_row.space_id
        WHERE grant_row.resource_id=resource.id AND grant_row.grantee_id=actor
          AND grant_row.role='editor' AND grant_row.revoked_at IS NULL AND space_row.state='active'
      ))
  ) THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;
  SELECT * INTO series_row FROM couple_calendar.event_series WHERE event_id=p_series_event_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'calendar series unavailable' USING ERRCODE='42501'; END IF;
  SELECT start_date INTO event_start_date FROM couple_calendar.events WHERE id=p_series_event_id;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_series_event_id,p_original_date,p_scope,p_override_start_date,p_is_cancelled)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.event.occurrence_scope' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar occurrence scope command conflict' USING ERRCODE='22023';
    END IF;
    RETURN true;
  END IF;
  IF p_scope='this_occurrence' THEN
    INSERT INTO couple_calendar.event_occurrence_exceptions(series_event_id,original_date,override_start_date,is_cancelled,created_by)
      VALUES(p_series_event_id,p_original_date,p_override_start_date,p_is_cancelled,actor)
      ON CONFLICT(series_event_id,original_date) DO UPDATE SET
        override_start_date=excluded.override_start_date,is_cancelled=excluded.is_cancelled,
        updated_at=clock_timestamp(),version=couple_calendar.event_occurrence_exceptions.version+1;
    UPDATE couple_calendar.event_series SET updated_at=clock_timestamp(),version=version+1 WHERE event_id=p_series_event_id;
    SELECT version INTO event_revision FROM couple_calendar.event_series WHERE event_id=p_series_event_id;
  ELSIF p_scope='this_and_following' THEN
    IF NOT p_is_cancelled OR p_original_date<=event_start_date THEN
      RAISE EXCEPTION 'invalid recurrence truncation date' USING ERRCODE='22023';
    END IF;
    UPDATE couple_calendar.event_series
      SET recurrence_rule=(recurrence_rule-'count')||jsonb_build_object('endDate',to_char(p_original_date-1,'YYYY-MM-DD')),
          updated_at=clock_timestamp(),version=version+1
      WHERE event_id=p_series_event_id;
    SELECT version INTO event_revision FROM couple_calendar.event_series WHERE event_id=p_series_event_id;
  ELSE
    UPDATE couple_calendar.events SET status='cancelled',updated_at=clock_timestamp(),version=version+1
      WHERE id=p_series_event_id AND status<>'cancelled' RETURNING version INTO event_revision;
    IF event_revision IS NULL THEN
      RAISE EXCEPTION 'calendar series already cancelled' USING ERRCODE='40001';
    END IF;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.event.occurrence_scope',fingerprint,p_series_event_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.event.occurrence_scope',p_series_event_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',p_series_event_id,event_revision,'calendar.event.occurrence_scope');
  RETURN true;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.register_calendar_event_with_recurrence(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint,jsonb),
  app_internal.list_calendar_event_recurrence(text,date,date),
  app_internal.set_calendar_event_exception(text,uuid,uuid,date,date,boolean),
  app_internal.set_calendar_event_occurrence_scope(text,uuid,uuid,date,text,date,boolean) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event_with_recurrence(text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,timestamptz,smallint,timestamp without time zone,timestamptz,smallint,jsonb),
      app_internal.list_calendar_event_recurrence(text,date,date),
      app_internal.set_calendar_event_exception(text,uuid,uuid,date,date,boolean),
      app_internal.set_calendar_event_occurrence_scope(text,uuid,uuid,date,text,date,boolean) TO ourspace_runtime;
  END IF;
END;
$runtime$;
