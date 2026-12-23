-- Only source owners/editors can disconnect a source. The Event route also
-- requires current access to both resources, including on command replay.
CREATE FUNCTION app_internal.can_unlink_event_source(p_hash text,p_event uuid,p_link uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT EXISTS (
    SELECT FROM couple_calendar.event_source_links l
    JOIN account_platform.resources s ON s.id=l.source_resource_id
    JOIN account_platform.resources e ON e.id=l.event_id
    WHERE l.event_id=p_event AND l.id=p_link AND e.deleted_at IS NULL AND s.deleted_at IS NULL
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

CREATE FUNCTION app_internal.unlink_calendar_source(
  p_hash text,p_command uuid,p_event uuid,p_link uuid,p_expected_version bigint
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  PERFORM FROM account_platform.resources WHERE id=p_event FOR UPDATE;
  PERFORM FROM couple_calendar.event_source_links l JOIN account_platform.resources s ON s.id=l.source_resource_id
    WHERE l.event_id=p_event AND l.id=p_link FOR UPDATE OF l,s;
  IF NOT FOUND OR NOT app_internal.can_unlink_event_source(p_hash,p_event,p_link) THEN
    RAISE EXCEPTION 'calendar unlink denied' USING ERRCODE='42501';
  END IF;
  RETURN app_internal.unlink_calendar_source(p_hash,p_command,p_link,p_expected_version);
END
$fn$;
REVOKE ALL ON FUNCTION app_internal.unlink_calendar_source(text,uuid,uuid,bigint) FROM ourspace_runtime;
REVOKE ALL ON FUNCTION app_internal.can_unlink_event_source(text,uuid,uuid),
  app_internal.unlink_calendar_source(text,uuid,uuid,uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.can_unlink_event_source(text,uuid,uuid),
  app_internal.unlink_calendar_source(text,uuid,uuid,uuid,bigint) TO ourspace_runtime;
