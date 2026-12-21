CREATE TABLE couple_calendar.event_occurrence_edits (
  series_event_id uuid NOT NULL REFERENCES couple_calendar.event_series(event_id) ON DELETE CASCADE,
  command_id uuid NOT NULL,
  scope text NOT NULL CHECK (scope IN ('this_occurrence','this_and_following','entire_series')),
  original_date date NOT NULL,
  changes jsonb NOT NULL CHECK (jsonb_typeof(changes)='object' AND changes<>'{}'::jsonb),
  created_by uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(series_event_id,command_id)
);
ALTER TABLE couple_calendar.event_occurrence_edits ENABLE ROW LEVEL SECURITY;
ALTER TABLE couple_calendar.event_occurrence_edits FORCE ROW LEVEL SECURITY;
REVOKE ALL ON couple_calendar.event_occurrence_edits FROM PUBLIC;
CREATE INDEX m05_occurrence_edits_lookup ON couple_calendar.event_occurrence_edits(series_event_id,original_date,created_at DESC);

CREATE FUNCTION app_internal.set_calendar_event_occurrence_edit(
  p_session_hash text,p_command uuid,p_series_event_id uuid,p_original_date date,p_scope text,p_changes jsonb
)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  root_date date;
  event_revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_series_event_id IS NULL OR p_original_date IS NULL
    OR p_scope IS NULL OR p_scope NOT IN ('this_occurrence','this_and_following','entire_series')
    OR jsonb_typeof(p_changes) IS DISTINCT FROM 'object' OR p_changes='{}'::jsonb
    OR EXISTS (SELECT 1 FROM jsonb_object_keys(p_changes) AS keys(key) WHERE key NOT IN ('title','category','description','status'))
    OR (p_changes ? 'title' AND (jsonb_typeof(p_changes->'title')<>'string' OR length(btrim(p_changes->>'title')) NOT BETWEEN 1 AND 160))
    OR (p_changes ? 'category' AND (jsonb_typeof(p_changes->'category')<>'string' OR p_changes->>'category' NOT IN ('couple_date','anniversary','birthday','trip','personal','appointment','custom')))
    OR (p_changes ? 'description' AND p_changes->'description'<>'null'::jsonb AND (jsonb_typeof(p_changes->'description')<>'string' OR length(p_changes->>'description')>4000))
    OR (p_changes ? 'status' AND (jsonb_typeof(p_changes->'status')<>'string' OR p_changes->>'status' NOT IN ('tentative','confirmed','completed','cancelled'))) THEN
    RAISE EXCEPTION 'invalid occurrence edit' USING ERRCODE='22023';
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
  ) THEN RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501'; END IF;
  SELECT e.start_date INTO root_date FROM couple_calendar.events e
    JOIN couple_calendar.event_series s ON s.event_id=e.id WHERE e.id=p_series_event_id FOR UPDATE OF s;
  IF root_date IS NULL OR p_original_date<root_date THEN RAISE EXCEPTION 'calendar series unavailable' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_series_event_id,p_original_date,p_scope,p_changes)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.event.occurrence_edit' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar occurrence edit command conflict' USING ERRCODE='22023';
    END IF;
    RETURN true;
  END IF;
  INSERT INTO couple_calendar.event_occurrence_edits(series_event_id,command_id,scope,original_date,changes,created_by)
    VALUES(p_series_event_id,p_command,p_scope,p_original_date,p_changes,actor);
  UPDATE couple_calendar.event_series SET updated_at=clock_timestamp(),version=version+1 WHERE event_id=p_series_event_id RETURNING version INTO event_revision;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.event.occurrence_edit',fingerprint,p_series_event_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.event.occurrence_edit',p_series_event_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',p_series_event_id,event_revision,'calendar.event.occurrence_edit');
  RETURN true;
END;
$function$;

CREATE FUNCTION app_internal.list_calendar_event_occurrence_edits(p_session_hash text,p_series_event_id uuid,p_from date,p_through date)
RETURNS TABLE(scope text,original_date date,changes jsonb,created_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT edit.scope,edit.original_date,edit.changes,edit.created_at
  FROM couple_calendar.event_occurrence_edits edit
  WHERE edit.series_event_id=p_series_event_id
    AND app_internal.can_read_resource(p_session_hash,p_series_event_id)
    AND p_from IS NOT NULL AND p_through IS NOT NULL AND p_through>=p_from AND p_through<=p_from+366
    AND ((edit.scope='this_occurrence' AND edit.original_date BETWEEN p_from AND p_through)
      OR (edit.scope<>'this_occurrence' AND edit.original_date<=p_through))
$function$;

REVOKE ALL ON FUNCTION app_internal.set_calendar_event_occurrence_edit(text,uuid,uuid,date,text,jsonb),
  app_internal.list_calendar_event_occurrence_edits(text,uuid,date,date) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.set_calendar_event_occurrence_edit(text,uuid,uuid,date,text,jsonb),
      app_internal.list_calendar_event_occurrence_edits(text,uuid,date,date) TO ourspace_runtime;
  END IF;
END;
$runtime$;
