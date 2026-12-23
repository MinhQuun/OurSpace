-- Preserve occurrence scope and date independently of the current exception row.
CREATE TABLE couple_calendar.occurrence_history (
  actor_id uuid NOT NULL,
  command_id uuid NOT NULL,
  scope text NOT NULL CHECK (scope IN ('this_occurrence','this_and_following','entire_series')),
  original_date date NOT NULL,
  cancelled boolean NOT NULL,
  PRIMARY KEY(actor_id,command_id),
  FOREIGN KEY(actor_id,command_id) REFERENCES app_internal.command_receipts(actor_id,command_id)
);
ALTER TABLE couple_calendar.occurrence_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE couple_calendar.occurrence_history FORCE ROW LEVEL SECURITY;
REVOKE ALL ON couple_calendar.occurrence_history FROM PUBLIC,ourspace_runtime;

DO $context$
DECLARE
  target regprocedure;
  definition text;
  result text;
BEGIN
  FOREACH target IN ARRAY ARRAY[
    'app_internal.set_calendar_event_exception(text,uuid,uuid,date,date,boolean)'::regprocedure,
    'app_internal.set_calendar_event_occurrence_scope(text,uuid,uuid,date,text,date,boolean)'::regprocedure
  ] LOOP
    definition:=pg_get_functiondef(target);
    result:=replace(definition,'INSERT INTO app_internal.audit_events',
      'INSERT INTO couple_calendar.occurrence_history(actor_id,command_id,scope,original_date,cancelled)
       VALUES(actor,p_command,'||CASE WHEN target='app_internal.set_calendar_event_exception(text,uuid,uuid,date,date,boolean)'::regprocedure
          THEN '''this_occurrence''' ELSE 'p_scope' END||',p_original_date,p_is_cancelled);
       INSERT INTO app_internal.audit_events');
    IF definition=result THEN RAISE EXCEPTION 'Missing calendar audit for %',target; END IF;
    EXECUTE result;
  END LOOP;
END
$context$;

CREATE INDEX calendar_activity_by_resource ON app_internal.audit_events(resource_id,recorded_at DESC)
  WHERE module IN ('M05','M10');

CREATE FUNCTION app_internal.calendar_event_history(p_hash text,p_event uuid)
RETURNS TABLE(kind text,revision bigint,actor_role text,action text,occurred_at timestamptz,
  changed_fields text[],scope text,occurrence_date date)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_hash);
  owner_id uuid;
BEGIN
  SELECT e.owner_id INTO owner_id FROM couple_calendar.events e
    WHERE e.id=p_event AND app_internal.can_read_resource(p_hash,e.id);
  IF actor IS NULL OR owner_id IS NULL THEN
    RAISE EXCEPTION 'calendar access denied' USING ERRCODE='42501';
  END IF;

  RETURN QUERY
  WITH normalized AS (
    SELECT v.*,
      CASE WHEN v.snapshot ? 'location' THEN v.snapshot
        ELSE v.snapshot || jsonb_build_object('location',coalesce(previous.location_value,'null'::jsonb)) END AS current_snapshot
    FROM couple_calendar.event_revisions v
    LEFT JOIN LATERAL (
      SELECT prior.snapshot->'location' AS location_value
      FROM couple_calendar.event_revisions prior
      WHERE prior.event_id=v.event_id AND prior.revision<v.revision AND prior.snapshot ? 'location'
      ORDER BY prior.revision DESC LIMIT 1
    ) previous ON true
    WHERE v.event_id=p_event
  ), versions AS (
    SELECT v.*,lag(v.current_snapshot) OVER (ORDER BY v.revision) AS previous
    FROM normalized v
  ), feed AS (
    SELECT 'event'::text AS kind,v.revision,v.actor_id,v.action,v.occurred_at,
      ARRAY(
        SELECT field FROM unnest(ARRAY['title','description','category','location','status',
          'isAllDay','startDate','endDate','timeZone','startLocal','endLocal','startAt','endAt']) field
        WHERE v.action='updated' AND v.previous IS NOT NULL
          AND v.current_snapshot->field IS DISTINCT FROM v.previous->field
      ) AS changed_fields,NULL::text AS scope,NULL::date AS occurrence_date
    FROM versions v
    UNION ALL
    SELECT 'event'::text,NULL::bigint,a.actor_id,'created'::text,c.committed_at,ARRAY[]::text[],
      NULL::text,NULL::date
    FROM app_internal.audit_events a
    JOIN app_internal.command_receipts c ON c.actor_id=a.actor_id AND c.command_id=a.command_id
    WHERE a.resource_id=p_event AND a.module='M05' AND a.action='calendar.event.register'
      AND NOT EXISTS (
        SELECT FROM couple_calendar.event_revisions v
        WHERE v.event_id=p_event AND v.action='created'
      )
    UNION ALL
    SELECT CASE WHEN a.module='M10' THEN 'permission'
        WHEN a.action LIKE 'calendar.source.%' THEN 'source'
        WHEN a.action LIKE 'calendar.event.%' THEN 'series' ELSE 'attendance' END,
      o.source_revision,a.actor_id,
      CASE WHEN h.cancelled THEN 'calendar.series.cancelled'
           WHEN h.cancelled=false THEN 'calendar.series.moved' ELSE a.action END,
      a.recorded_at,ARRAY[]::text[],
      coalesce(h.scope,edit.scope,link.scope),coalesce(h.original_date,edit.original_date,link.occurrence_key)
    FROM app_internal.audit_events a
    JOIN app_internal.command_receipts c ON c.actor_id=a.actor_id AND c.command_id=a.command_id
    LEFT JOIN app_internal.outbox o ON o.actor_id=a.actor_id AND o.command_id=a.command_id
      AND o.source_module=a.module
    LEFT JOIN couple_calendar.occurrence_history h ON h.actor_id=a.actor_id AND h.command_id=a.command_id
    LEFT JOIN couple_calendar.event_occurrence_edits edit ON edit.series_event_id=p_event
      AND edit.created_by=a.actor_id AND edit.command_id=a.command_id
    LEFT JOIN couple_calendar.event_source_links link ON link.id=c.result_ref AND link.event_id=p_event
    WHERE a.resource_id=p_event AND a.module IN ('M05','M10') AND (
      (a.module='M10' AND a.action IN ('permission.grant','permission.revoke'))
      OR (a.module='M05' AND a.action IN ('calendar.participant.invited','calendar.attendance.responded',
        'calendar.event.exception','calendar.event.occurrence_edit','calendar.event.occurrence_scope'))
      OR (a.module='M05' AND a.action IN ('calendar.source.link','calendar.source.unlink')
        AND link.source_module IN ('M03','M04')
        AND app_internal.can_read_resource(p_hash,link.source_resource_id))
    )
  )
  SELECT f.kind,f.revision,CASE WHEN f.actor_id=actor THEN 'self' WHEN f.actor_id=owner_id THEN 'owner'
      ELSE 'partner' END,f.action,f.occurred_at,f.changed_fields,f.scope,f.occurrence_date
  FROM feed f ORDER BY f.occurred_at DESC,f.kind,f.revision DESC;
END
$fn$;
REVOKE ALL ON FUNCTION app_internal.calendar_event_history(text,uuid),
  app_internal.list_calendar_event_revisions(text,uuid) FROM PUBLIC,ourspace_runtime;
GRANT EXECUTE ON FUNCTION app_internal.calendar_event_history(text,uuid) TO ourspace_runtime;
