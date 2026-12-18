-- All domain schemas move together because stored routines cross their boundaries.
-- The runner accepts gaps. Both earlier routine revisions use the old schema names.
DO $prerequisites$
BEGIN
  IF (SELECT count(*) FROM app_migrations.history WHERE name IN (
    '0254_m05_event_participant_display_names.sql',
    '0255_m01_element_lease_wall_clock_expiry.sql'
  )) <> 2 THEN
    RAISE EXCEPTION 'Apply migrations 0254 and 0255 before renaming the domain schemas';
  END IF;
END;
$prerequisites$;

ALTER SCHEMA m01 RENAME TO photobooks;
ALTER SCHEMA m02 RENAME TO media_library;
ALTER SCHEMA m03 RENAME TO food_places;
ALTER SCHEMA m04 RENAME TO travel_planner;
ALTER SCHEMA m05 RENAME TO couple_calendar;
ALTER SCHEMA m06 RENAME TO bucket_list;
ALTER SCHEMA m07 RENAME TO budget_savings;
ALTER SCHEMA m08 RENAME TO special_moments;
ALTER SCHEMA m09 RENAME TO couple_interaction;
ALTER SCHEMA m10 RENAME TO account_platform;

ALTER TABLE media_library.album RENAME TO albums;
ALTER TABLE media_library.media_album RENAME TO album_items;
ALTER TABLE couple_calendar.event_attendance RENAME COLUMN invited_by TO invited_by_account_id;
ALTER TABLE couple_calendar.event_attendance
  RENAME CONSTRAINT event_attendance_invited_by_fkey TO event_attendance_invited_by_account_id_fkey;

ALTER TABLE media_library.albums RENAME CONSTRAINT album_title_check TO albums_title_check;
ALTER TABLE media_library.albums RENAME CONSTRAINT album_version_check TO albums_version_check;
ALTER TABLE media_library.albums RENAME CONSTRAINT album_pkey TO albums_pkey;
ALTER TABLE media_library.albums RENAME CONSTRAINT album_id_fkey TO albums_id_fkey;
ALTER TABLE media_library.albums RENAME CONSTRAINT album_created_by_fkey TO albums_created_by_fkey;
ALTER TABLE media_library.albums RENAME CONSTRAINT album_cover_media_id_fkey TO albums_cover_media_id_fkey;
ALTER TABLE media_library.album_items RENAME CONSTRAINT media_album_pkey TO album_items_pkey;
ALTER TABLE media_library.album_items RENAME CONSTRAINT media_album_media_id_fkey TO album_items_media_id_fkey;
ALTER TABLE media_library.album_items RENAME CONSTRAINT media_album_album_id_fkey TO album_items_album_id_fkey;
ALTER TABLE media_library.album_items RENAME CONSTRAINT media_album_position_positive TO album_items_position_positive;
ALTER TABLE media_library.album_items RENAME CONSTRAINT media_album_position_key TO album_items_position_key;
ALTER TRIGGER media_album_position_before_insert ON media_library.album_items
  RENAME TO album_items_position_before_insert;

ALTER INDEX photobooks.m01_diary_entries_owner_event_date RENAME TO diary_entries_owner_event_date;
ALTER INDEX media_library.m02_album_created_by RENAME TO albums_created_by;
ALTER INDEX media_library.m02_media_album_album RENAME TO album_items_album;
ALTER INDEX media_library.m02_media_album_media RENAME TO album_items_media;
ALTER INDEX media_library.m02_media_capture_local_page RENAME TO media_capture_local_page;
ALTER INDEX media_library.m02_media_capture_timeline_page RENAME TO media_capture_timeline_page;
ALTER INDEX media_library.m02_media_memory_timeline_page RENAME TO media_memory_timeline_page;
ALTER INDEX media_library.m02_media_uploaded_by RENAME TO media_uploaded_by;
ALTER INDEX media_library.m02_media_usage_active_identity RENAME TO media_usage_active_identity;
ALTER INDEX media_library.m02_media_usage_consumer_active RENAME TO media_usage_consumer_active;
ALTER INDEX media_library.m02_media_usage_media_active RENAME TO media_usage_media_active;
ALTER INDEX couple_calendar.m05_events_owner_date RENAME TO events_owner_date;
ALTER INDEX couple_calendar.m05_events_start_at RENAME TO events_start_at;

-- PostgreSQL tracks catalog dependencies by OID, but SQL/PLpgSQL source is text.
-- Rewrite qualified relation names, retaining export section IDs and receipt keys.
DO $rename_routines$
DECLARE
  routine record;
  domain record;
  definition text;
BEGIN
  FOR routine IN
    SELECT p.oid, p.proname, pg_get_functiondef(p.oid) AS original
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname IN ('app_internal', 'photobooks', 'media_library', 'food_places', 'travel_planner', 'couple_calendar', 'bucket_list', 'budget_savings', 'special_moments', 'couple_interaction', 'account_platform')
      AND p.prokind = 'f'
      AND (p.prosrc ~ '\mm(0[1-9]|10)\.' OR p.prosrc ~ '\minvited_by\M')
    ORDER BY p.oid
  LOOP
    definition := routine.original;
    FOR domain IN SELECT * FROM (VALUES
        ('m01', 'photobooks'),
        ('m02', 'media_library'),
        ('m03', 'food_places'),
        ('m04', 'travel_planner'),
        ('m05', 'couple_calendar'),
        ('m06', 'bucket_list'),
        ('m07', 'budget_savings'),
        ('m08', 'special_moments'),
        ('m09', 'couple_interaction'),
        ('m10', 'account_platform')
      ) AS mapping(old_schema, new_schema)
    LOOP
      definition := regexp_replace(definition,
        '\m' || domain.old_schema || '\.(?!account_profile_preferences\M)',
        domain.new_schema || '.', 'g');
    END LOOP;
    definition := regexp_replace(definition, '\mmedia_library\.album\M', 'media_library.albums', 'g');
    definition := regexp_replace(definition, '\mmedia_library\.media_album\M', 'media_library.album_items', 'g');
    IF routine.proname IN ('invite_calendar_participant', 'record_calendar_attendance_change') THEN
      definition := regexp_replace(definition, '\minvited_by\M', 'invited_by_account_id', 'g');
    END IF;
    IF definition <> routine.original THEN
      EXECUTE definition;
    END IF;
  END LOOP;
END;
$rename_routines$;
