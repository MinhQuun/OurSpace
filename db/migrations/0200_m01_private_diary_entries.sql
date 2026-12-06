-- M01 Diary first vertical slice: private entries with server-owned revisions.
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
    'calendar_event_create','calendar_event_read','media_usage_read','media_usage_write',
    'diary_entry_create','diary_entry_read','diary_entry_edit','diary_entry_publish'
  ));

INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('diary_entry_create',30,60),('diary_entry_read',120,60),
  ('diary_entry_edit',60,60),('diary_entry_publish',20,60)
ON CONFLICT (action) DO NOTHING;

CREATE TABLE m01.diary_entries (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  event_date date NOT NULL,
  title text CHECK (title IS NULL OR length(title)<=300),
  body text NOT NULL DEFAULT '' CHECK (length(body)<=20000),
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','published','archived','trashed')),
  published_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  version bigint NOT NULL DEFAULT 1 CHECK (version>0),
  FOREIGN KEY (id,owner_id) REFERENCES m10.resources(id,owner_id) ON DELETE RESTRICT,
  CHECK (updated_at>=created_at),
  CHECK ((status='published')=(published_at IS NOT NULL))
);

ALTER TABLE m01.diary_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE m01.diary_entries FORCE ROW LEVEL SECURITY;
REVOKE ALL ON m01.diary_entries FROM PUBLIC;
CREATE INDEX m01_diary_entries_owner_event_date
  ON m01.diary_entries(owner_id,event_date DESC,id DESC);

CREATE FUNCTION app_internal.create_diary_entry(
  p_session_hash text,p_command uuid,p_event_date date,p_title text,p_body text
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; entry_id uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_event_date IS NULL
    OR (p_title IS NOT NULL AND length(p_title)>300) OR p_body IS NULL OR length(p_body)>20000 THEN
    RAISE EXCEPTION 'invalid diary entry' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_event_date,p_title,p_body)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'diary.entry.create' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'diary entry command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;
  entry_id:=gen_random_uuid();
  INSERT INTO m10.resources(id,module,kind,owner_id,access_mode)
    VALUES(entry_id,'M01','diary_entry',actor,'standard');
  INSERT INTO m01.diary_entries(id,owner_id,event_date,title,body)
    VALUES(entry_id,actor,p_event_date,nullif(btrim(p_title),''),p_body);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','diary.entry.create',fingerprint,entry_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','diary.entry.create',entry_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',entry_id,1,'diary.entry.created');
  RETURN entry_id;
END;
$function$;

CREATE FUNCTION app_internal.list_diary_entries(p_session_hash text)
RETURNS TABLE(id uuid,event_date date,title text,body text,status text,published_at timestamptz,
  created_at timestamptz,updated_at timestamptz,version bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT e.id,e.event_date,e.title,e.body,e.status,e.published_at,e.created_at,e.updated_at,e.version
  FROM m01.diary_entries e JOIN m10.resources r ON r.id=e.id
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
  WHERE caller.actor IS NOT NULL AND r.owner_id=caller.actor AND r.module='M01'
    AND r.kind='diary_entry' AND r.deleted_at IS NULL
  ORDER BY e.event_date DESC,e.id DESC LIMIT 200
$function$;

CREATE FUNCTION app_internal.read_diary_entry(p_session_hash text,p_entry_id uuid)
RETURNS TABLE(id uuid,event_date date,title text,body text,status text,published_at timestamptz,
  created_at timestamptz,updated_at timestamptz,version bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT e.id,e.event_date,e.title,e.body,e.status,e.published_at,e.created_at,e.updated_at,e.version
  FROM m01.diary_entries e JOIN m10.resources r ON r.id=e.id
  WHERE e.id=p_entry_id AND r.owner_id=app_internal.session_actor(p_session_hash)
    AND r.module='M01' AND r.kind='diary_entry' AND r.deleted_at IS NULL
$function$;

CREATE FUNCTION app_internal.update_diary_entry(
  p_session_hash text,p_command uuid,p_entry_id uuid,p_expected_version bigint,
  p_event_date date,p_title text,p_body text
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; current_entry m01.diary_entries%ROWTYPE; prior app_internal.command_receipts%ROWTYPE;
  fingerprint text; next_version bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_entry_id IS NULL OR p_expected_version<1
    OR p_event_date IS NULL OR (p_title IS NOT NULL AND length(p_title)>300)
    OR p_body IS NULL OR length(p_body)>20000 THEN
    RAISE EXCEPTION 'invalid diary entry update' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_entry_id,p_expected_version,p_event_date,p_title,p_body)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'diary.entry.update' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'diary update command conflict' USING ERRCODE='22023';
    END IF;
    RETURN p_expected_version+1;
  END IF;
  SELECT e.* INTO current_entry FROM m01.diary_entries e JOIN m10.resources r ON r.id=e.id
    WHERE e.id=p_entry_id AND e.owner_id=actor AND r.owner_id=actor AND r.kind='diary_entry'
      AND r.deleted_at IS NULL FOR UPDATE OF e,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'diary entry denied' USING ERRCODE='42501'; END IF;
  IF current_entry.version<>p_expected_version THEN RAISE EXCEPTION 'diary version conflict' USING ERRCODE='40001'; END IF;
  IF current_entry.status IN ('archived','trashed') THEN RAISE EXCEPTION 'diary entry is not editable' USING ERRCODE='22023'; END IF;
  IF current_entry.status='published' AND length(btrim(p_body))=0 THEN RAISE EXCEPTION 'published diary entry needs text or media' USING ERRCODE='22023'; END IF;
  UPDATE m01.diary_entries SET event_date=p_event_date,title=nullif(btrim(p_title),''),body=p_body,
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_entry_id RETURNING version INTO next_version;
  UPDATE m10.resources SET version=version+1 WHERE id=p_entry_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','diary.entry.update',fingerprint,p_entry_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','diary.entry.update',p_entry_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_entry_id,next_version,'diary.entry.updated');
  RETURN next_version;
END;
$function$;

CREATE FUNCTION app_internal.publish_diary_entry(
  p_session_hash text,p_command uuid,p_entry_id uuid,p_expected_version bigint
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; current_entry m01.diary_entries%ROWTYPE; prior app_internal.command_receipts%ROWTYPE;
  fingerprint text; next_version bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_entry_id IS NULL OR p_expected_version<1 THEN
    RAISE EXCEPTION 'invalid diary publish' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_entry_id,p_expected_version)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'diary.entry.publish' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'diary publish command conflict' USING ERRCODE='22023';
    END IF;
    RETURN p_expected_version+1;
  END IF;
  SELECT e.* INTO current_entry FROM m01.diary_entries e JOIN m10.resources r ON r.id=e.id
    WHERE e.id=p_entry_id AND e.owner_id=actor AND r.owner_id=actor AND r.kind='diary_entry'
      AND r.deleted_at IS NULL FOR UPDATE OF e,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'diary entry denied' USING ERRCODE='42501'; END IF;
  IF current_entry.version<>p_expected_version THEN RAISE EXCEPTION 'diary version conflict' USING ERRCODE='40001'; END IF;
  IF length(btrim(current_entry.body))=0 THEN RAISE EXCEPTION 'diary entry needs text or media before publish' USING ERRCODE='22023'; END IF;
  IF current_entry.status<>'draft' THEN RAISE EXCEPTION 'diary entry is not a draft' USING ERRCODE='22023'; END IF;
  UPDATE m01.diary_entries SET status='published',published_at=clock_timestamp(),
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_entry_id RETURNING version INTO next_version;
  UPDATE m10.resources SET version=version+1 WHERE id=p_entry_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','diary.entry.publish',fingerprint,p_entry_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','diary.entry.publish',p_entry_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_entry_id,next_version,'diary.entry.published');
  RETURN next_version;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.create_diary_entry(text,uuid,date,text,text),
  app_internal.list_diary_entries(text),app_internal.read_diary_entry(text,uuid),
  app_internal.update_diary_entry(text,uuid,uuid,bigint,date,text,text),
  app_internal.publish_diary_entry(text,uuid,uuid,bigint) FROM PUBLIC;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.create_diary_entry(text,uuid,date,text,text),
      app_internal.list_diary_entries(text),app_internal.read_diary_entry(text,uuid),
      app_internal.update_diary_entry(text,uuid,uuid,bigint,date,text,text),
      app_internal.publish_diary_entry(text,uuid,uuid,bigint) TO ourspace_runtime;
  END IF;
END;
$runtime$;
