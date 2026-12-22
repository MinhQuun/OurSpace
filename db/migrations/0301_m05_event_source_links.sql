-- M05 keeps source references without owning or deleting M03/M04 resources.
CREATE TABLE couple_calendar.event_source_links (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id uuid NOT NULL REFERENCES couple_calendar.events(id) ON DELETE RESTRICT,
  source_resource_id uuid NOT NULL REFERENCES account_platform.resources(id) ON DELETE RESTRICT,
  source_module text NOT NULL CHECK (source_module IN ('M03','M04')),
  purpose text NOT NULL CHECK (purpose IN ('calendar')),
  scope text NOT NULL CHECK (scope IN ('event','series','occurrence')),
  occurrence_key date,
  state text NOT NULL DEFAULT 'linked' CHECK (state IN ('linked','pending_sync','conflict','unavailable','unlinked')),
  version bigint NOT NULL DEFAULT 1 CHECK (version>0),
  created_by uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  updated_by uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK ((scope='occurrence')=(occurrence_key IS NOT NULL))
);
CREATE UNIQUE INDEX event_source_links_active_purpose_uq
  ON couple_calendar.event_source_links(source_resource_id,purpose)
  WHERE state IN ('linked','pending_sync','conflict');
CREATE INDEX event_source_links_event_idx
  ON couple_calendar.event_source_links(event_id,state,created_at);
ALTER TABLE couple_calendar.event_source_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE couple_calendar.event_source_links FORCE ROW LEVEL SECURITY;
REVOKE ALL ON couple_calendar.event_source_links FROM PUBLIC,ourspace_runtime;

CREATE FUNCTION app_internal.link_calendar_source(
  p_hash text,p_command uuid,p_event uuid,p_source uuid,p_purpose text,p_scope text,
  p_occurrence date,p_event_version bigint,p_source_version bigint
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  e couple_calendar.events%ROWTYPE;
  er account_platform.resources%ROWTYPE;
  sr account_platform.resources%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  link_id uuid;
  fingerprint text;
BEGIN
  IF actor IS NULL OR p_command IS NULL OR p_event IS NULL OR p_source IS NULL
    OR p_purpose<>'calendar' OR p_scope NOT IN ('event','series','occurrence')
    OR (p_scope='occurrence')<>(p_occurrence IS NOT NULL)
    OR p_event_version<1 OR p_source_version<1 THEN
    RAISE EXCEPTION 'invalid calendar source link' USING ERRCODE='22023';
  END IF;
  SELECT * INTO e FROM couple_calendar.events WHERE id=p_event FOR UPDATE;
  SELECT * INTO er FROM account_platform.resources WHERE id=p_event FOR UPDATE;
  SELECT * INTO sr FROM account_platform.resources WHERE id=p_source FOR UPDATE;
  IF e.id IS NULL OR er.id IS NULL OR er.module<>'M05' OR er.kind<>'event' OR er.deleted_at IS NOT NULL
    OR e.version<>p_event_version THEN
    RAISE EXCEPTION 'calendar source link conflict' USING ERRCODE='40001';
  END IF;
  IF NOT (e.owner_id=actor OR EXISTS(SELECT FROM account_platform.resource_grants g
      WHERE g.resource_id=p_event AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL))
    OR NOT app_internal.can_read_resource(p_hash,p_event) THEN
    RAISE EXCEPTION 'calendar source link denied' USING ERRCODE='42501';
  END IF;
  IF sr.id IS NULL OR NOT ((sr.module='M03' AND sr.kind='date_plan') OR (sr.module='M04' AND sr.kind='activity'))
    OR sr.deleted_at IS NOT NULL
    OR sr.version<>p_source_version OR NOT (sr.owner_id=actor OR EXISTS(
      SELECT FROM account_platform.resource_grants g WHERE g.resource_id=p_source
        AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL))
    OR NOT app_internal.can_read_resource(p_hash,p_source) THEN
    RAISE EXCEPTION 'calendar source link denied' USING ERRCODE='42501';
  END IF;
  IF p_scope IN ('series','occurrence') AND NOT EXISTS(
    SELECT FROM couple_calendar.event_series s WHERE s.event_id=p_event) THEN
    RAISE EXCEPTION 'calendar source recurrence scope mismatch' USING ERRCODE='22023';
  END IF;
  IF p_scope='occurrence' AND (p_occurrence<e.start_date OR EXISTS(
    SELECT FROM couple_calendar.event_series s WHERE s.event_id=p_event
      AND s.recurrence_rule ? 'endDate'
      AND p_occurrence>(s.recurrence_rule->>'endDate')::date)) THEN
    RAISE EXCEPTION 'calendar occurrence unavailable' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_event,p_source,p_purpose,p_scope,p_occurrence,p_event_version,p_source_version)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.source.link' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar source link command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT id INTO link_id FROM couple_calendar.event_source_links
    WHERE source_resource_id=p_source AND purpose=p_purpose AND state IN ('linked','pending_sync','conflict');
  IF link_id IS NOT NULL THEN RAISE EXCEPTION 'calendar source already linked' USING ERRCODE='40001'; END IF;
  INSERT INTO couple_calendar.event_source_links(event_id,source_resource_id,source_module,purpose,scope,occurrence_key,created_by,updated_by)
    VALUES(p_event,p_source,sr.module,p_purpose,p_scope,p_occurrence,actor,actor) RETURNING id INTO link_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.source.link',fingerprint,link_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.source.link',p_event);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',p_event,e.version,'calendar.source.linked');
  RETURN link_id;
END
$fn$;

CREATE FUNCTION app_internal.unlink_calendar_source(
  p_hash text,p_command uuid,p_link uuid,p_expected_version bigint
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  l couple_calendar.event_source_links%ROWTYPE;
  source account_platform.resources%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  IF actor IS NULL OR p_command IS NULL OR p_link IS NULL OR p_expected_version<1 THEN
    RAISE EXCEPTION 'invalid calendar unlink' USING ERRCODE='22023';
  END IF;
  SELECT * INTO l FROM couple_calendar.event_source_links WHERE id=p_link FOR UPDATE;
  SELECT * INTO source FROM account_platform.resources WHERE id=l.source_resource_id FOR UPDATE;
  IF l.id IS NULL OR source.id IS NULL OR NOT (source.owner_id=actor OR EXISTS(
      SELECT FROM account_platform.resource_grants g WHERE g.resource_id=source.id
       AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL)) THEN
    RAISE EXCEPTION 'calendar unlink denied' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_link,p_expected_version)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.source.unlink' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar unlink command conflict' USING ERRCODE='40001';
    END IF;
    RETURN p_expected_version+1;
  END IF;
  IF l.version<>p_expected_version OR l.state='unlinked' THEN
    RAISE EXCEPTION 'calendar unlink conflict' USING ERRCODE='40001';
  END IF;
  UPDATE couple_calendar.event_source_links SET state='unlinked',version=version+1,updated_at=clock_timestamp(),updated_by=actor
    WHERE id=p_link RETURNING version INTO l.version;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.source.unlink',fingerprint,p_link);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.source.unlink',l.event_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',l.event_id,l.version,'calendar.source.unlinked');
  RETURN l.version;
END
$fn$;

CREATE FUNCTION app_internal.list_calendar_event_sources(p_hash text,p_event uuid)
RETURNS TABLE(link_id uuid,source_module text,scope text,occurrence_key date,state text,version bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT l.id,l.source_module,l.scope,l.occurrence_key,l.state,l.version
  FROM couple_calendar.event_source_links l
  WHERE l.event_id=p_event AND l.state IN ('linked','pending_sync','conflict')
    AND app_internal.can_read_resource(p_hash,p_event)
    AND app_internal.can_read_resource(p_hash,l.source_resource_id)
    AND EXISTS(SELECT FROM account_platform.resources r WHERE r.id=l.source_resource_id AND r.deleted_at IS NULL)
  ORDER BY l.created_at,l.id
$fn$;

REVOKE ALL ON FUNCTION app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.unlink_calendar_source(text,uuid,uuid,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.list_calendar_event_sources(text,uuid) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.unlink_calendar_source(text,uuid,uuid,bigint) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.list_calendar_event_sources(text,uuid) TO ourspace_runtime;
  END IF;
END
$runtime$;
