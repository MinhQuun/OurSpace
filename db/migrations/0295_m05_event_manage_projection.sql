-- M05: project the same owner/editor cancellation capability used by the
-- versioned cancellation command into authorized Event detail responses.
CREATE FUNCTION app_internal.can_manage_calendar_event(p_session_hash text,p_event uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT EXISTS (
    SELECT 1
    FROM couple_calendar.events e
    WHERE e.id=p_event
      AND app_internal.can_read_resource(p_session_hash,e.id)
      AND (
        e.owner_id=app_internal.session_actor(p_session_hash)
        OR EXISTS (
          SELECT 1 FROM account_platform.resource_grants g
          WHERE g.resource_id=e.id
            AND g.grantee_id=app_internal.session_actor(p_session_hash)
            AND g.role='editor'
            AND g.revoked_at IS NULL
        )
      )
  )
$fn$;
REVOKE ALL ON FUNCTION app_internal.can_manage_calendar_event(text,uuid) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.can_manage_calendar_event(text,uuid) TO ourspace_runtime;
  END IF;
END
$runtime$;
