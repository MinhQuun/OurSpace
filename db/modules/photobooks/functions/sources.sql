-- Photobooks / Sources

CREATE FUNCTION app_internal.list_calendar_linkable_diary_entries(p_hash TEXT, p_event UUID)
RETURNS TABLE(entry_id UUID, title TEXT, event_date DATE, source_version BIGINT)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT (visible.entry->>'id')::UUID, visible.entry->>'title',
        (visible.entry->>'eventDate')::DATE, r.version
    FROM app_internal.browse_diary(p_hash, '{"status":"active"}'::JSONB) AS visible(entry)
    JOIN account_platform.resources r ON r.id = (visible.entry->>'id')::UUID
        AND r.module = 'M01' AND r.kind = 'diary_entry' AND r.deleted_at IS NULL
    WHERE app_internal.can_read_resource(p_hash, p_event)
        AND app_internal.can_manage_calendar_event(p_hash, p_event)
        AND app_internal.calendar_space_writable(r.id)
        AND (r.owner_id = app_internal.session_actor(p_hash) OR EXISTS (
        SELECT FROM account_platform.resource_grants g WHERE g.resource_id = r.id
        AND g.grantee_id = app_internal.session_actor(p_hash) AND g.role = 'editor'
        AND g.revoked_at IS NULL))
        AND NOT EXISTS (SELECT FROM couple_calendar.event_source_links l
        WHERE l.source_resource_id = r.id AND l.purpose = 'calendar'
        AND l.state IN ('linked', 'pending_sync', 'conflict'))
    ORDER BY (visible.entry->>'eventDate')::DATE DESC, r.id DESC
$$;
