-- Schema / Bootstrap

REVOKE CREATE ON SCHEMA public FROM PUBLIC;

DO $role$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
        CREATE ROLE ourspace_runtime LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE
            NOINHERIT NOBYPASSRLS;
    END IF;
END;
$role$;

CREATE SCHEMA account_platform;

CREATE SCHEMA app_internal;

CREATE SCHEMA bucket_list;

CREATE SCHEMA budget_savings;

CREATE SCHEMA couple_calendar;

CREATE SCHEMA couple_interaction;

CREATE SCHEMA food_places;

CREATE SCHEMA media_library;

CREATE SCHEMA photobooks;

CREATE SCHEMA special_moments;

CREATE SCHEMA travel_planner;

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA app_internal;

COMMENT ON EXTENSION pgcrypto IS 'cryptographic functions';

CREATE FUNCTION app_internal.m09_now()
RETURNS TIMESTAMP WITH TIME ZONE
LANGUAGE sql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT clock_timestamp();
$$;

CREATE FUNCTION app_internal.valid_home_widgets(p_widgets JSONB)
RETURNS BOOLEAN
LANGUAGE plpgsql IMMUTABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    seen TEXT[] := ARRAY[]::TEXT[];
    elem JSONB;
    wid TEXT;
    allowed CONSTANT TEXT[] := ARRAY[
        'couple_summary',
        'upcoming_events',
        'recent_memories',
        'goals_progress',
        'unread_notifications'
    ];
BEGIN
    IF p_widgets IS NULL OR jsonb_typeof(p_widgets) <> 'array' THEN
        RETURN FALSE;
    END IF;
    IF jsonb_array_length(p_widgets) < 1 OR jsonb_array_length(p_widgets) > 5 THEN
        RETURN FALSE;
    END IF;
    FOR elem IN SELECT value FROM jsonb_array_elements(p_widgets) LOOP
        IF jsonb_typeof(elem) <> 'object' THEN
            RETURN FALSE;
        END IF;
        IF (SELECT count(*) FROM jsonb_object_keys(elem)) <> 2
            OR NOT (elem ? 'id') OR NOT (elem ? 'enabled') THEN
            RETURN FALSE;
        END IF;
        IF jsonb_typeof(elem->'id') <> 'string' OR jsonb_typeof(elem->'enabled') <> 'boolean' THEN
            RETURN FALSE;
        END IF;
        wid := elem->>'id';
        IF NOT (wid = ANY(allowed)) OR wid = ANY(seen) THEN
            RETURN FALSE;
        END IF;
        seen := array_append(seen, wid);
    END LOOP;
    -- Must specify the full canonical allowlist (reordered + toggled) so no widget silently vanishes.
    RETURN array_length(seen, 1) = array_length(allowed, 1);
END;
$$;
