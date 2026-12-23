-- M05 references M01 Diary entries and keeps M01's live access projection authoritative.
ALTER TABLE couple_calendar.event_source_links
  DROP CONSTRAINT event_source_links_source_module_check;
ALTER TABLE couple_calendar.event_source_links
  ADD CONSTRAINT event_source_links_source_module_check CHECK (source_module IN ('M01','M03','M04'));

CREATE OR REPLACE FUNCTION app_internal.link_calendar_source(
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
  IF sr.id IS NULL OR NOT ((sr.module='M01' AND sr.kind='diary_entry')
      OR (sr.module='M03' AND sr.kind='date_plan') OR (sr.module='M04' AND sr.kind='activity'))
    OR sr.deleted_at IS NOT NULL OR sr.version<>p_source_version
    OR NOT (sr.owner_id=actor OR EXISTS(SELECT FROM account_platform.resource_grants g
      WHERE g.resource_id=p_source AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL))
    OR NOT app_internal.can_read_resource(p_hash,p_source)
    OR (sr.module='M01' AND NOT EXISTS(
      SELECT FROM app_internal.browse_diary(p_hash,jsonb_build_object(
        'entryId',p_source,'status','active')) AS visible(entry)
      WHERE visible.entry->>'id'=p_source::text)) THEN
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

CREATE OR REPLACE FUNCTION app_internal.list_calendar_event_sources(p_hash text,p_event uuid)
RETURNS TABLE(link_id uuid,source_module text,scope text,occurrence_key date,state text,version bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT l.id,l.source_module,l.scope,l.occurrence_key,l.state,l.version
  FROM couple_calendar.event_source_links l
  WHERE l.event_id=p_event AND l.state IN ('linked','pending_sync','conflict')
    AND app_internal.can_read_resource(p_hash,p_event)
    AND app_internal.can_read_resource(p_hash,l.source_resource_id)
    AND EXISTS(SELECT FROM account_platform.resources r WHERE r.id=l.source_resource_id AND r.deleted_at IS NULL)
    AND (l.source_module<>'M01' OR EXISTS(
      SELECT FROM app_internal.browse_diary(p_hash,jsonb_build_object(
        'entryId',l.source_resource_id,'status','active')) AS visible(entry)
      WHERE visible.entry->>'id'=l.source_resource_id::text))
  ORDER BY l.created_at,l.id
$fn$;

CREATE FUNCTION app_internal.list_calendar_event_diary_links(p_hash text,p_event uuid)
RETURNS TABLE(
  link_id uuid,entry_id uuid,title text,event_date date,source_version bigint,
  link_version bigint,can_unlink boolean
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT l.id,l.source_resource_id,visible.entry->>'title',
    (visible.entry->>'eventDate')::date,r.version,l.version,
    (r.owner_id=app_internal.session_actor(p_hash) OR EXISTS(
      SELECT FROM account_platform.resource_grants g WHERE g.resource_id=r.id
        AND g.grantee_id=app_internal.session_actor(p_hash) AND g.role='editor' AND g.revoked_at IS NULL))
  FROM couple_calendar.event_source_links l
  JOIN account_platform.resources r ON r.id=l.source_resource_id AND r.module='M01'
    AND r.kind='diary_entry' AND r.deleted_at IS NULL AND r.access_mode='standard'
  CROSS JOIN LATERAL app_internal.browse_diary(p_hash,jsonb_build_object(
    'entryId',l.source_resource_id,'status','active')) AS visible(entry)
  WHERE l.event_id=p_event AND l.source_module='M01'
    AND l.state IN ('linked','pending_sync','conflict')
    AND app_internal.can_read_resource(p_hash,p_event)
    AND visible.entry->>'id'=l.source_resource_id::text
  ORDER BY l.created_at,l.id
$fn$;

CREATE FUNCTION app_internal.list_calendar_linkable_diary_entries(p_hash text,p_event uuid)
RETURNS TABLE(entry_id uuid,title text,event_date date,source_version bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT (visible.entry->>'id')::uuid,visible.entry->>'title',
    (visible.entry->>'eventDate')::date,r.version
  FROM app_internal.browse_diary(p_hash,'{"status":"active"}'::jsonb) AS visible(entry)
  JOIN account_platform.resources r ON r.id=(visible.entry->>'id')::uuid
    AND r.module='M01' AND r.kind='diary_entry' AND r.deleted_at IS NULL
  WHERE app_internal.can_read_resource(p_hash,p_event)
    AND app_internal.can_manage_calendar_event(p_hash,p_event)
    AND (r.owner_id=app_internal.session_actor(p_hash) OR EXISTS(
      SELECT FROM account_platform.resource_grants g WHERE g.resource_id=r.id
        AND g.grantee_id=app_internal.session_actor(p_hash) AND g.role='editor' AND g.revoked_at IS NULL))
    AND NOT EXISTS(SELECT FROM couple_calendar.event_source_links l
      WHERE l.source_resource_id=r.id AND l.purpose='calendar'
        AND l.state IN ('linked','pending_sync','conflict'))
  ORDER BY (visible.entry->>'eventDate')::date DESC,r.id DESC
$fn$;

REVOKE ALL ON FUNCTION app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.list_calendar_event_sources(text,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.list_calendar_event_diary_links(text,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.list_calendar_linkable_diary_entries(text,uuid) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.list_calendar_event_sources(text,uuid) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.list_calendar_event_diary_links(text,uuid) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.list_calendar_linkable_diary_entries(text,uuid) TO ourspace_runtime;
  END IF;
END
$runtime$;
