-- M10 permits reads during the disconnect window. A grant is insufficient
-- for edits during that window, even when the caller owns the shared object.
CREATE FUNCTION app_internal.calendar_space_writable(p_resource uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT NOT EXISTS (
    SELECT FROM account_platform.resource_grants g
    JOIN account_platform.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_resource AND g.revoked_at IS NULL AND s.state<>'active'
  )
$fn$;

CREATE FUNCTION app_internal.lock_calendar_write(p_hash text,p_event uuid,p_source uuid DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE space uuid;
BEGIN
  FOR space IN SELECT DISTINCT g.space_id FROM account_platform.resource_grants g
    WHERE g.resource_id IN (p_event,p_source) AND g.revoked_at IS NULL ORDER BY g.space_id
  LOOP
    PERFORM app_internal.lock_active_space_write(p_hash,space);
  END LOOP;
END
$fn$;
REVOKE ALL ON FUNCTION app_internal.calendar_space_writable(uuid),
  app_internal.lock_calendar_write(text,uuid,uuid) FROM PUBLIC,ourspace_runtime;

CREATE OR REPLACE FUNCTION app_internal.can_manage_calendar_event(p_session_hash text,p_event uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT EXISTS (
    SELECT FROM couple_calendar.events e WHERE e.id=p_event
      AND app_internal.can_read_resource(p_session_hash,e.id)
      AND app_internal.calendar_space_writable(e.id)
      AND (e.owner_id=app_internal.session_actor(p_session_hash) OR EXISTS (
        SELECT FROM account_platform.resource_grants g WHERE g.resource_id=e.id
          AND g.grantee_id=app_internal.session_actor(p_session_hash)
          AND g.role='editor' AND g.revoked_at IS NULL))
  )
$fn$;

-- Preserve existing signatures, validation, receipt fingerprints and grants.
-- Every command below takes the session hash first and the Event ID third.
DO $guard$
DECLARE
  target regprocedure;
  definition text;
  guard text;
  result text;
BEGIN
  FOREACH target IN ARRAY ARRAY[
    'app_internal.cancel_calendar_event(text,uuid,uuid,bigint,text,boolean)'::regprocedure,
    'app_internal.trash_calendar_event(text,uuid,uuid,bigint,text,boolean)'::regprocedure,
    'app_internal.edit_calendar_event(text,uuid,uuid,bigint,text,text,text,boolean,date,date,text,timestamp,timestamptz,smallint,timestamp,timestamptz,smallint)'::regprocedure,
    'app_internal.edit_calendar_event(text,uuid,uuid,bigint,text,text,text,boolean,date,date,text,timestamp,timestamptz,smallint,timestamp,timestamptz,smallint,jsonb)'::regprocedure,
    'app_internal.set_calendar_event_exception(text,uuid,uuid,date,date,boolean)'::regprocedure,
    'app_internal.set_calendar_event_occurrence_scope(text,uuid,uuid,date,text,date,boolean)'::regprocedure,
    'app_internal.set_calendar_event_occurrence_edit(text,uuid,uuid,date,text,jsonb)'::regprocedure,
    'app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint)'::regprocedure,
    'app_internal.unlink_calendar_source(text,uuid,uuid,uuid,bigint)'::regprocedure
  ] LOOP
    definition:=pg_get_functiondef(target);
    guard:=CASE target
      WHEN 'app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint)'::regprocedure
        THEN 'PERFORM app_internal.lock_calendar_write($1,$3,$4);'
      WHEN 'app_internal.unlink_calendar_source(text,uuid,uuid,uuid,bigint)'::regprocedure
        THEN 'PERFORM app_internal.lock_calendar_write($1,$3,(SELECT source_resource_id FROM couple_calendar.event_source_links WHERE event_id=$3 AND id=$4));'
      ELSE 'PERFORM app_internal.lock_calendar_write($1,$3);'
    END;
    result:=regexp_replace(definition,E'\nBEGIN\r?\n',E'\nBEGIN\n  '||guard||E'\n');
    IF result=definition THEN RAISE EXCEPTION 'Missing calendar write guard for %',target; END IF;
    EXECUTE result;
  END LOOP;
END
$guard$;

CREATE OR REPLACE FUNCTION app_internal.can_unlink_event_source(p_hash text,p_event uuid,p_link uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT EXISTS (
    SELECT FROM couple_calendar.event_source_links l
    JOIN account_platform.resources s ON s.id=l.source_resource_id
    JOIN account_platform.resources e ON e.id=l.event_id
    WHERE l.event_id=p_event AND l.id=p_link AND e.deleted_at IS NULL AND s.deleted_at IS NULL
      AND app_internal.calendar_space_writable(e.id) AND app_internal.calendar_space_writable(s.id)
      AND app_internal.can_read_resource(p_hash,e.id)
      AND app_internal.can_read_resource(p_hash,s.id)
      AND (s.owner_id=app_internal.session_actor(p_hash) OR EXISTS (
        SELECT FROM account_platform.resource_grants g WHERE g.resource_id=s.id
          AND g.grantee_id=app_internal.session_actor(p_hash) AND g.role='editor' AND g.revoked_at IS NULL))
      AND (l.source_module<>'M01' OR EXISTS (
        SELECT FROM app_internal.browse_diary(p_hash,jsonb_build_object('entryId',s.id,'status','active')) AS visible(entry)
        WHERE visible.entry->>'id'=s.id::text))
  )
$fn$;

CREATE OR REPLACE FUNCTION app_internal.list_calendar_event_diary_links(p_hash text,p_event uuid)
RETURNS TABLE(
  link_id uuid,entry_id uuid,title text,event_date date,source_version bigint,
  link_version bigint,can_unlink boolean
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT l.id,l.source_resource_id,visible.entry->>'title',
    (visible.entry->>'eventDate')::date,r.version,l.version,
    app_internal.can_unlink_event_source(p_hash,p_event,l.id)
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

CREATE OR REPLACE FUNCTION app_internal.list_calendar_linkable_diary_entries(p_hash text,p_event uuid)
RETURNS TABLE(entry_id uuid,title text,event_date date,source_version bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT (visible.entry->>'id')::uuid,visible.entry->>'title',
    (visible.entry->>'eventDate')::date,r.version
  FROM app_internal.browse_diary(p_hash,'{"status":"active"}'::jsonb) AS visible(entry)
  JOIN account_platform.resources r ON r.id=(visible.entry->>'id')::uuid
    AND r.module='M01' AND r.kind='diary_entry' AND r.deleted_at IS NULL
  WHERE app_internal.can_read_resource(p_hash,p_event)
    AND app_internal.can_manage_calendar_event(p_hash,p_event)
    AND app_internal.calendar_space_writable(r.id)
    AND (r.owner_id=app_internal.session_actor(p_hash) OR EXISTS(
      SELECT FROM account_platform.resource_grants g WHERE g.resource_id=r.id
        AND g.grantee_id=app_internal.session_actor(p_hash) AND g.role='editor' AND g.revoked_at IS NULL))
    AND NOT EXISTS(SELECT FROM couple_calendar.event_source_links l
      WHERE l.source_resource_id=r.id AND l.purpose='calendar'
        AND l.state IN ('linked','pending_sync','conflict'))
  ORDER BY (visible.entry->>'eventDate')::date DESC,r.id DESC
$fn$;
