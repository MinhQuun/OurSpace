-- M05 D06 / CC-07 / CC-15: attendance belongs to an individual participant.
CREATE TABLE m05.event_attendance (
  id uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
  event_id uuid NOT NULL REFERENCES m05.events(id) ON DELETE RESTRICT,
  participant_id uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  invited_by uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  grant_id uuid REFERENCES m10.resource_grants(id) ON DELETE RESTRICT,
  invited_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  version bigint NOT NULL DEFAULT 1 CHECK (version>0),
  response text NOT NULL DEFAULT 'no_response' CHECK (
    response IN ('going','maybe','not_going','no_response')
  ),
  responded_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (event_id,participant_id),
  CHECK ((response='no_response' AND responded_at IS NULL)
    OR (response<>'no_response' AND responded_at IS NOT NULL))
);

ALTER TABLE m05.event_attendance ENABLE ROW LEVEL SECURITY;
ALTER TABLE m05.event_attendance FORCE ROW LEVEL SECURITY;
REVOKE ALL ON m05.event_attendance FROM PUBLIC;

CREATE FUNCTION app_internal.read_calendar_event_detail(
  p_session_hash text,p_event uuid
)
RETURNS TABLE(
  id uuid,title text,category text,description text,status text,is_all_day boolean,
  start_date date,end_date date,time_zone text,start_local timestamp without time zone,
  start_at timestamptz,start_offset_minutes smallint,end_local timestamp without time zone,
  end_at timestamptz,end_offset_minutes smallint,created_at timestamptz,
  updated_at timestamptz,version bigint,attendees jsonb,is_owner boolean,invitation_options jsonb
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT e.id,e.title,e.category,e.description,e.status,e.is_all_day,e.start_date,e.end_date,
    e.time_zone,e.start_local,e.start_at,e.start_offset_minutes,e.end_local,e.end_at,
    e.end_offset_minutes,e.created_at,e.updated_at,e.version,
    (SELECT coalesce(jsonb_agg(jsonb_build_object(
      'participant_id',p.participant_id,
      'response',coalesce(a.response,'no_response'),
      'responded_at',a.responded_at,
      'is_self',p.participant_id=app_internal.session_actor(p_session_hash),
      'is_owner',p.participant_id=e.owner_id
    ) ORDER BY (p.participant_id=e.owner_id) DESC,p.participant_id),'[]'::jsonb)
      FROM (
        SELECT invited.participant_id
        FROM m05.event_attendance invited
        LEFT JOIN m10.resource_grants g ON g.id=invited.grant_id
        LEFT JOIN m10.couple_spaces s ON s.id=g.space_id
        LEFT JOIN m10.space_disconnects d ON d.space_id=s.id
        WHERE invited.event_id=e.id AND (invited.participant_id=e.owner_id OR (
          g.resource_id=e.id AND g.grantee_id=invited.participant_id AND g.revoked_at IS NULL
          AND g.role IN ('viewer','commenter','editor')
          AND (s.state='active' OR (s.state IN ('disconnecting','frozen')
            AND d.processing_until>statement_timestamp()))))
      ) p
      LEFT JOIN m05.event_attendance a
        ON a.event_id=e.id AND a.participant_id=p.participant_id
    ) AS attendees,
    e.owner_id=app_internal.session_actor(p_session_hash) AS is_owner,
    CASE WHEN e.owner_id=app_internal.session_actor(p_session_hash) THEN (
      SELECT coalesce(jsonb_agg(jsonb_build_object('participant_id',candidate.id,
        'is_self',candidate.id=e.owner_id) ORDER BY candidate.id),'[]'::jsonb)
      FROM (
        SELECT e.owner_id AS id
        UNION
        SELECT g.grantee_id FROM m10.resource_grants g
          JOIN m10.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=e.id AND g.revoked_at IS NULL AND s.state='active'
            AND g.role IN ('viewer','commenter','editor')
      ) candidate
    ) ELSE '[]'::jsonb END AS invitation_options
  FROM m05.events e JOIN m10.resources r ON r.id=e.id
  WHERE e.id=p_event AND r.module='M05' AND r.kind='event'
    AND app_internal.can_read_resource(p_session_hash,e.id)
$function$;

CREATE FUNCTION app_internal.set_calendar_event_attendance(
  p_session_hash text,p_event uuid,p_response text
)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; invitation m05.event_attendance%ROWTYPE; shared_space uuid;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_event IS NULL OR p_response IS NULL OR p_response NOT IN (
    'going','maybe','not_going','no_response'
  ) THEN
    RAISE EXCEPTION 'invalid attendance response' USING ERRCODE='22023';
  END IF;
  SELECT a.* INTO invitation FROM m05.event_attendance a
    WHERE a.event_id=p_event AND a.participant_id=actor;
  IF NOT FOUND THEN RAISE EXCEPTION 'invitation required' USING ERRCODE='42501'; END IF;
  SELECT space_id INTO shared_space FROM m10.resource_grants
    WHERE resource_id=p_event AND revoked_at IS NULL
      AND (invitation.grant_id IS NULL OR id=invitation.grant_id)
    ORDER BY id LIMIT 1;
  IF shared_space IS NOT NULL THEN
    PERFORM app_internal.lock_active_space_write(p_session_hash,shared_space);
  ELSE
    PERFORM 1 FROM m10.accounts WHERE id=actor AND state='active' FOR SHARE;
    PERFORM 1 FROM m10.sessions WHERE token_hash=p_session_hash
      AND account_id=actor AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'permission denied' USING ERRCODE='42501'; END IF;
  END IF;
  PERFORM 1 FROM m10.resources WHERE id=p_event FOR UPDATE;
  IF invitation.grant_id IS NOT NULL THEN
    PERFORM 1 FROM m10.resource_grants WHERE id=invitation.grant_id AND revoked_at IS NULL FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'permission denied' USING ERRCODE='42501'; END IF;
  END IF;
  IF NOT app_internal.can_read_resource(p_session_hash,p_event)
    OR NOT EXISTS (SELECT 1 FROM m05.events WHERE id=p_event) THEN
    RAISE EXCEPTION 'permission denied' USING ERRCODE='42501';
  END IF;
  UPDATE m05.event_attendance SET response=p_response,
    responded_at=CASE WHEN p_response='no_response' THEN NULL ELSE clock_timestamp() END,
    updated_at=clock_timestamp(),version=version+1
    WHERE event_id=p_event AND participant_id=actor
      AND grant_id IS NOT DISTINCT FROM invitation.grant_id AND response<>p_response;
  RETURN p_response;
END
$function$;

CREATE FUNCTION app_internal.invite_calendar_participant(
  p_session_hash text,p_event uuid,p_participant uuid,p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; invitation_grant uuid; shared_space uuid;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN RAISE EXCEPTION 'permission denied' USING ERRCODE='42501'; END IF;
  IF p_event IS NULL OR p_participant IS NULL OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'explicit invitation required' USING ERRCODE='22023';
  END IF;
  IF p_participant<>actor THEN
    SELECT g.id,g.space_id INTO invitation_grant,shared_space
      FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_event AND g.granted_by=actor AND g.grantee_id=p_participant
        AND g.revoked_at IS NULL AND s.state='active' AND g.role IN ('viewer','commenter','editor');
    IF NOT FOUND THEN RAISE EXCEPTION 'permission denied' USING ERRCODE='42501'; END IF;
    PERFORM app_internal.lock_active_space_write(p_session_hash,shared_space);
  ELSE
    PERFORM 1 FROM m10.accounts WHERE id=actor AND state='active' FOR SHARE;
    PERFORM 1 FROM m10.sessions WHERE token_hash=p_session_hash AND account_id=actor
      AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'permission denied' USING ERRCODE='42501'; END IF;
  END IF;
  PERFORM 1 FROM m10.resources r JOIN m05.events e ON e.id=r.id
    WHERE r.id=p_event AND r.owner_id=actor AND app_internal.can_read_resource(p_session_hash,r.id)
    FOR UPDATE OF r;
  IF NOT FOUND THEN RAISE EXCEPTION 'permission denied' USING ERRCODE='42501'; END IF;
  IF invitation_grant IS NOT NULL THEN
    PERFORM 1 FROM m10.resource_grants WHERE id=invitation_grant AND revoked_at IS NULL FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'permission denied' USING ERRCODE='42501'; END IF;
  END IF;
  INSERT INTO m05.event_attendance(event_id,participant_id,invited_by,grant_id)
    VALUES(p_event,p_participant,actor,invitation_grant)
  ON CONFLICT(event_id,participant_id) DO UPDATE SET
    grant_id=EXCLUDED.grant_id,invited_by=EXCLUDED.invited_by,invited_at=clock_timestamp(),
    response='no_response',responded_at=NULL,updated_at=clock_timestamp(),
    version=m05.event_attendance.version+1
    WHERE m05.event_attendance.grant_id IS DISTINCT FROM EXCLUDED.grant_id;
  RETURN p_participant;
END
$function$;

CREATE FUNCTION app_internal.record_calendar_attendance_change()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $function$
DECLARE change_actor uuid; change_action text; command uuid:=gen_random_uuid();
BEGIN
  IF TG_OP='INSERT' OR NEW.grant_id IS DISTINCT FROM OLD.grant_id THEN
    change_actor:=NEW.invited_by; change_action:='calendar.participant.invited';
  ELSE
    change_actor:=NEW.participant_id; change_action:='calendar.attendance.responded';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(change_actor,command,'M05',change_action,
      encode(sha256(convert_to(jsonb_build_array(NEW.event_id,NEW.participant_id,
        NEW.grant_id,NEW.response,NEW.version)::text,'UTF8')),'hex'),NEW.event_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),change_actor,command,'M05',change_action,NEW.event_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),change_actor,command,'M05',NEW.id,NEW.version,change_action);
  RETURN NEW;
END
$function$;
CREATE TRIGGER calendar_attendance_changed AFTER INSERT OR UPDATE ON m05.event_attendance
FOR EACH ROW EXECUTE FUNCTION app_internal.record_calendar_attendance_change();
REVOKE ALL ON FUNCTION app_internal.record_calendar_attendance_change() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_calendar_event_detail(text,uuid),
  app_internal.set_calendar_event_attendance(text,uuid,text),
  app_internal.invite_calendar_participant(text,uuid,uuid,boolean) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.read_calendar_event_detail(text,uuid),
      app_internal.set_calendar_event_attendance(text,uuid,text),
      app_internal.invite_calendar_participant(text,uuid,uuid,boolean) TO ourspace_runtime;
  END IF;
END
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
    'calendar_event_create','calendar_event_read','calendar_event_respond',
    'media_usage_read','media_usage_write',
    'diary_entry_create','diary_entry_read','diary_entry_edit','diary_entry_publish'
  ));
INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('calendar_event_respond',60,60)
ON CONFLICT (action) DO NOTHING;
