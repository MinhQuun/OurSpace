-- M05 D02/D03/D04/D05: canonical private Calendar Events with explicit time semantics.
CREATE TABLE m05.events (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  title text NOT NULL CHECK (length(btrim(title)) > 0),
  category text NOT NULL CHECK (category IN (
    'couple_date','anniversary','birthday','trip','personal','appointment','custom'
  )),
  description text,
  status text NOT NULL DEFAULT 'tentative' CHECK (status IN (
    'tentative','confirmed','completed','cancelled'
  )),
  is_all_day boolean NOT NULL,
  start_date date NOT NULL,
  end_date date,
  time_zone text,
  start_local timestamp without time zone,
  start_at timestamptz,
  start_offset_minutes smallint,
  end_local timestamp without time zone,
  end_at timestamptz,
  end_offset_minutes smallint,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  FOREIGN KEY (id,owner_id) REFERENCES m10.resources(id,owner_id) ON DELETE RESTRICT,
  CHECK (updated_at >= created_at),
  CHECK (end_date IS NULL OR end_date >= start_date),
  CHECK (
    (is_all_day AND time_zone IS NULL AND start_local IS NULL AND start_at IS NULL
      AND start_offset_minutes IS NULL AND end_local IS NULL AND end_at IS NULL
      AND end_offset_minutes IS NULL)
    OR
    (NOT is_all_day AND end_date IS NULL AND time_zone IS NOT NULL
      AND start_local IS NOT NULL AND start_at IS NOT NULL
      AND start_offset_minutes BETWEEN -840 AND 840
      AND start_date = start_local::date
      AND start_at = (start_local AT TIME ZONE 'UTC') - make_interval(mins => start_offset_minutes)
      AND ((end_local IS NULL AND end_at IS NULL AND end_offset_minutes IS NULL)
        OR (end_local IS NOT NULL AND end_at IS NOT NULL
          AND end_offset_minutes BETWEEN -840 AND 840
          AND end_at = (end_local AT TIME ZONE 'UTC') - make_interval(mins => end_offset_minutes)
          AND end_at > start_at))
    )
  )
);

ALTER TABLE m05.events ENABLE ROW LEVEL SECURITY;
ALTER TABLE m05.events FORCE ROW LEVEL SECURITY;
REVOKE ALL ON m05.events FROM PUBLIC;
CREATE INDEX m05_events_owner_date ON m05.events(owner_id,start_date,id);
CREATE INDEX m05_events_start_at ON m05.events(start_at,id) WHERE start_at IS NOT NULL;

INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES ('M05','event','viewer'),('M05','event','editor')
ON CONFLICT DO NOTHING;

CREATE FUNCTION app_internal.register_calendar_event(
  p_session_hash text,
  p_command uuid,
  p_title text,
  p_category text,
  p_description text,
  p_status text,
  p_is_all_day boolean,
  p_start_date date,
  p_end_date date,
  p_time_zone text,
  p_start_local timestamp without time zone,
  p_start_at timestamptz,
  p_start_offset_minutes smallint,
  p_end_local timestamp without time zone,
  p_end_at timestamptz,
  p_end_offset_minutes smallint
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  event_id uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_title IS NULL OR p_category IS NULL
    OR p_is_all_day IS NULL OR p_start_date IS NULL THEN
    RAISE EXCEPTION 'invalid calendar event' USING ERRCODE='22023';
  END IF;
  IF length(btrim(p_title))=0 OR p_category NOT IN (
    'couple_date','anniversary','birthday','trip','personal','appointment','custom'
  ) OR coalesce(p_status,'tentative') NOT IN ('tentative','confirmed','completed','cancelled') THEN
    RAISE EXCEPTION 'invalid calendar event fields' USING ERRCODE='22023';
  END IF;
  IF p_is_all_day THEN
    IF p_end_date IS NOT NULL AND p_end_date<p_start_date OR p_time_zone IS NOT NULL
      OR p_start_local IS NOT NULL OR p_start_at IS NOT NULL OR p_start_offset_minutes IS NOT NULL
      OR p_end_local IS NOT NULL OR p_end_at IS NOT NULL OR p_end_offset_minutes IS NOT NULL THEN
      RAISE EXCEPTION 'invalid all-day timing' USING ERRCODE='22023';
    END IF;
  ELSE
    IF p_end_date IS NOT NULL OR p_time_zone IS NULL OR length(p_time_zone)=0
      OR p_start_local IS NULL OR p_start_at IS NULL OR p_start_offset_minutes IS NULL
      OR (p_end_local IS NULL)<>(p_end_at IS NULL)
      OR (p_end_local IS NULL)<>(p_end_offset_minutes IS NULL)
      OR p_start_date<>p_start_local::date
      OR p_start_at<>(p_start_local AT TIME ZONE 'UTC')-make_interval(mins=>p_start_offset_minutes)
      OR (p_end_local IS NOT NULL AND p_end_at<>(p_end_local AT TIME ZONE 'UTC')-make_interval(mins=>p_end_offset_minutes))
      OR (p_end_at IS NOT NULL AND p_end_at<=p_start_at) THEN
      RAISE EXCEPTION 'invalid timed event' USING ERRCODE='22023';
    END IF;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    btrim(p_title),p_category,p_description,coalesce(p_status,'tentative'),p_is_all_day,
    p_start_date,p_end_date,p_time_zone,p_start_local,p_start_at,p_start_offset_minutes,
    p_end_local,p_end_at,p_end_offset_minutes
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M05' OR prior.action<>'calendar.event.register' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'calendar event command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  event_id:=gen_random_uuid();
  -- An M10 resource with no grant remains private by default.
  INSERT INTO m10.resources(id,module,kind,owner_id,access_mode)
    VALUES(event_id,'M05','event',actor,'standard');
  INSERT INTO m05.events(
    id,owner_id,title,category,description,status,is_all_day,start_date,end_date,time_zone,
    start_local,start_at,start_offset_minutes,end_local,end_at,end_offset_minutes
  ) VALUES (
    event_id,actor,btrim(p_title),p_category,p_description,coalesce(p_status,'tentative'),p_is_all_day,
    p_start_date,p_end_date,p_time_zone,p_start_local,p_start_at,p_start_offset_minutes,
    p_end_local,p_end_at,p_end_offset_minutes
  );
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M05','calendar.event.register',fingerprint,event_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M05','calendar.event.register',event_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M05',event_id,1,'calendar.event.registered');
  RETURN event_id;
END;
$function$;

CREATE FUNCTION app_internal.list_calendar_events(
  p_session_hash text,p_from date,p_through date
)
RETURNS TABLE(
  id uuid,title text,category text,description text,status text,is_all_day boolean,
  start_date date,end_date date,time_zone text,start_local timestamp without time zone,
  start_at timestamptz,start_offset_minutes smallint,end_local timestamp without time zone,
  end_at timestamptz,end_offset_minutes smallint,created_at timestamptz,updated_at timestamptz,version bigint
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT e.id,e.title,e.category,e.description,e.status,e.is_all_day,e.start_date,e.end_date,
    e.time_zone,e.start_local,e.start_at,e.start_offset_minutes,e.end_local,e.end_at,
    e.end_offset_minutes,e.created_at,e.updated_at,e.version
  FROM m05.events e JOIN m10.resources r ON r.id=e.id
  WHERE app_internal.can_read_resource(p_session_hash,e.id)
    AND r.module='M05' AND r.kind='event'
    AND p_from IS NOT NULL AND p_through IS NOT NULL
    AND p_through>=p_from AND p_through<=p_from+366
    AND e.start_date<=p_through
    AND coalesce(e.end_date,e.end_local::date,e.start_date)>=p_from
  ORDER BY e.start_date,e.start_at NULLS FIRST,e.id
$function$;

REVOKE ALL ON FUNCTION app_internal.register_calendar_event(
  text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,
  timestamptz,smallint,timestamp without time zone,timestamptz,smallint
),app_internal.list_calendar_events(text,date,date) FROM PUBLIC;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.register_calendar_event(
      text,uuid,text,text,text,text,boolean,date,date,text,timestamp without time zone,
      timestamptz,smallint,timestamp without time zone,timestamptz,smallint
    ),app_internal.list_calendar_events(text,date,date) TO ourspace_runtime;
  END IF;
END;
$runtime$;

ALTER TABLE app_internal.pairing_request_policies
  DROP CONSTRAINT pairing_request_policies_action_check;
ALTER TABLE app_internal.pairing_request_policies
  ADD CONSTRAINT pairing_request_policies_action_check CHECK (action IN (
    'list','create','inspect','accept','reject','revoke','confirm','spaces_list','disconnect',
    'permission_inspect','permission_list','permission_grant','permission_revoke','binary_download',
    'profile_read','profile_update','profile_partner','profile_grants','profile_share','profile_revoke',
    'profile_couple','profile_couple_history','profile_couple_update','profile_preferences',
    'profile_preferences_update','notifications_list','notifications_count','notifications_read',
    'notifications_hide','notifications_read_all','notifications_preferences',
    'notifications_preferences_update','trash_list','trash_restore','trash_purge','trash_purge_expired',
    'export_jobs_create','export_jobs_list','backup_jobs_create','backup_jobs_list','restore_jobs_create',
    'restore_jobs_list','export_account_create','export_account_download','media_share',
    'media_upload_begin','media_upload_status','media_upload_bytes','media_upload_cancel',
    'media_upload_reuse','media_list','media_preview','media_album_create','media_album_list',
    'media_album_add','media_album_remove','media_album_update','media_variant_save',
    'media_variant_list','media_variant_read','media_variant_source_dimensions',
    'media_original_download','media_storage_dashboard','media_picker_list',
    'media_album_export_metadata','media_export_request','media_export_list','media_register',
    'photobook_create','photobook_read','photobook_publish','photobook_edit',
    'calendar_event_create','calendar_event_read'
  ));
INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('calendar_event_create',30,60),('calendar_event_read',120,60)
ON CONFLICT (action) DO NOTHING;
