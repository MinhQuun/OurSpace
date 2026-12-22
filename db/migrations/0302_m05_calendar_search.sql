-- Include both the original date (to suppress the old slot) and the occupied dates.
CREATE OR REPLACE FUNCTION app_internal.list_calendar_event_recurrence(p_session_hash text,p_from date,p_through date)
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
  CROSS JOIN LATERAL (
    SELECT p_from-(coalesce(e.end_date,e.end_local::date,e.start_date)-e.start_date) AS earliest
  ) bounds
  LEFT JOIN LATERAL (
    SELECT jsonb_object_agg(to_char(exception.original_date,'YYYY-MM-DD'),
      jsonb_build_object('startDate',coalesce(exception.override_start_date,exception.original_date), 'cancelled',exception.is_cancelled)) AS exceptions
    FROM couple_calendar.event_occurrence_exceptions exception
    WHERE exception.series_event_id=s.event_id AND (
      exception.original_date BETWEEN bounds.earliest AND p_through
      OR exception.override_start_date BETWEEN bounds.earliest AND p_through
    )
  ) x ON true
  WHERE app_internal.can_read_resource(p_session_hash,s.event_id)
    AND p_from IS NOT NULL AND p_through IS NOT NULL AND p_through>=p_from AND p_through<=p_from+366
    AND (e.start_date<=p_through OR x.exceptions IS NOT NULL)
$function$;

-- M05 CC-14/17. Only return metadata for currently readable resources.
CREATE FUNCTION app_internal.calendar_search_context(
  p_hash text, p_ids uuid[], p_from date, p_through date
) RETURNS TABLE (
  id uuid, is_owner boolean, shared boolean, attendees jsonb, links jsonb,
  reminder_dates date[], recurrence_rule jsonb, series_start date, exceptions jsonb
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  WITH readable AS MATERIALIZED (
    SELECT r.id, r.owner_id, r.kind, app_internal.session_actor(p_hash) AS actor
    FROM account_platform.resources r
    WHERE r.id=ANY(p_ids) AND r.module='M05' AND r.kind IN ('event','anniversary')
      AND r.deleted_at IS NULL AND app_internal.can_read_resource(p_hash,r.id)
      AND p_through BETWEEN p_from AND p_from+366
  )
  SELECT r.id, r.owner_id=r.actor,
    r.owner_id<>r.actor OR EXISTS (
      SELECT FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
      WHERE g.resource_id=r.id AND g.revoked_at IS NULL AND g.grantee_id<>r.actor
    ),
    coalesce(d.attendees,'[]'::jsonb),
    coalesce((SELECT jsonb_agg(to_jsonb(link) ORDER BY link.link_id)
      FROM app_internal.list_calendar_event_sources(p_hash,r.id) link
      WHERE link.scope<>'occurrence' OR (link.occurrence_key BETWEEN bounds.earliest AND p_through
          OR EXISTS (SELECT FROM couple_calendar.event_occurrence_exceptions moved
            WHERE moved.series_event_id=r.id AND moved.original_date=link.occurrence_key
              AND moved.override_start_date BETWEEN bounds.earliest AND p_through))
    ),'[]'::jsonb),
    ARRAY(SELECT DISTINCT c.occurrence_date
      FROM couple_calendar.event_reminder_configs c
      LEFT JOIN account_platform.resource_grants g ON g.id=c.grant_id
      WHERE c.event_id=r.id AND c.recipient_id=r.actor AND c.enabled
        AND c.state NOT IN ('cancelled','skipped')
        AND (c.grant_id IS NULL OR (g.id IS NOT NULL AND g.revoked_at IS NULL))
        AND (c.occurrence_date BETWEEN bounds.earliest AND p_through
          OR EXISTS (SELECT FROM couple_calendar.event_occurrence_exceptions moved
            WHERE moved.series_event_id=r.id AND moved.original_date=c.occurrence_date
              AND moved.override_start_date BETWEEN bounds.earliest AND p_through))
      ORDER BY c.occurrence_date),
    s.recurrence_rule, CASE WHEN s.event_id IS NOT NULL THEN d.start_date END,
    coalesce((SELECT jsonb_object_agg(x.original_date::text,
        jsonb_build_object('cancelled',x.is_cancelled,'startDate',coalesce(x.override_start_date,x.original_date)))
      FROM couple_calendar.event_occurrence_exceptions x
      WHERE x.series_event_id=s.event_id AND (x.original_date BETWEEN bounds.earliest AND p_through
        OR x.override_start_date BETWEEN bounds.earliest AND p_through)
    ),'{}'::jsonb)
  FROM readable r
  LEFT JOIN LATERAL app_internal.read_calendar_event_detail(p_hash,r.id) d ON r.kind='event'
  LEFT JOIN couple_calendar.event_series s ON s.event_id=r.id
  CROSS JOIN LATERAL (
    SELECT p_from-(coalesce(d.end_date,d.end_local::date,d.start_date)-d.start_date) AS earliest
  ) bounds
  WHERE r.kind='anniversary' OR d.id IS NOT NULL
$fn$;
REVOKE ALL ON FUNCTION app_internal.calendar_search_context(text,uuid[],date,date) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.calendar_search_context(text,uuid[],date,date) TO ourspace_runtime;
  END IF;
END
$runtime$;

-- Search and calendar views must resolve the same edits on continuation days.
CREATE OR REPLACE FUNCTION app_internal.list_calendar_event_occurrence_edits(
  p_session_hash text,p_series_event_id uuid,p_from date,p_through date
) RETURNS TABLE(scope text,original_date date,changes jsonb,created_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT edit.scope,edit.original_date,edit.changes,edit.created_at
  FROM couple_calendar.event_occurrence_edits edit
  JOIN couple_calendar.events e ON e.id=edit.series_event_id
  LEFT JOIN couple_calendar.event_occurrence_exceptions x
    ON x.series_event_id=edit.series_event_id AND x.original_date=edit.original_date
  WHERE edit.series_event_id=p_series_event_id
    AND app_internal.can_read_resource(p_session_hash,e.id)
    AND p_through BETWEEN p_from AND p_from+366
    AND (edit.scope='entire_series'
      OR (edit.scope='this_and_following' AND (edit.original_date<=p_through OR EXISTS (
        SELECT FROM couple_calendar.event_occurrence_exceptions moved
        WHERE moved.series_event_id=e.id AND moved.original_date>=edit.original_date
          AND moved.override_start_date<=p_through)))
      OR (edit.scope='this_occurrence' AND coalesce(x.override_start_date,edit.original_date)
        BETWEEN p_from-(coalesce(e.end_date,e.end_local::date,e.start_date)-e.start_date) AND p_through))
  ORDER BY edit.created_at,edit.command_id
$fn$;
