-- M02 durable, actor-scoped media export request queue.
-- Requests contain immutable logical media IDs only; a worker must recheck ACLs
-- before reading any binary and again before releasing a completed artifact.
CREATE TABLE m02.media_export_jobs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  scope text NOT NULL CHECK (scope IN ('selection','album')),
  album_id uuid REFERENCES m02.album(id) ON DELETE RESTRICT,
  media_ids uuid[] NOT NULL,
  item_count integer NOT NULL CHECK (item_count = cardinality(media_ids)),
  status text NOT NULL DEFAULT 'queued'
    CHECK (status IN ('queued','processing','completed','failed','cancelled')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  completed_at timestamptz,
  CHECK (
    (scope = 'album' AND album_id IS NOT NULL AND item_count > 0)
    OR (scope = 'selection' AND album_id IS NULL AND item_count BETWEEN 1 AND 100)
  ),
  CHECK ((status = 'completed') = (completed_at IS NOT NULL))
);
ALTER TABLE m02.media_export_jobs ENABLE ROW LEVEL SECURITY;
ALTER TABLE m02.media_export_jobs FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE m02.media_export_jobs FROM PUBLIC;
CREATE INDEX media_export_jobs_actor_created
  ON m02.media_export_jobs(actor_id, created_at DESC, id DESC);

ALTER TABLE app_internal.pairing_request_policies
  DROP CONSTRAINT pairing_request_policies_action_check;
ALTER TABLE app_internal.pairing_request_policies
  ADD CONSTRAINT pairing_request_policies_action_check
  CHECK(action IN (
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
    'media_variant_list','media_variant_read','media_variant_source_dimensions','media_original_download',
    'media_storage_dashboard','media_picker_list','media_album_export_metadata',
    'media_export_request','media_export_list'
  ));
INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('media_export_request',10,60),('media_export_list',60,60)
ON CONFLICT (action) DO NOTHING;

CREATE FUNCTION app_internal.create_media_export_request(
  p_session_hash text, p_command uuid, p_scope text, p_album uuid, p_media_ids uuid[]
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid;
  selected_ids uuid[];
  fingerprint text;
  prior app_internal.command_receipts%ROWTYPE;
  result uuid;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_scope NOT IN ('selection','album')
    OR p_media_ids IS NULL THEN
    RAISE EXCEPTION 'invalid media export request' USING ERRCODE='22023';
  END IF;
  IF p_scope = 'selection' THEN
    IF p_album IS NOT NULL OR cardinality(p_media_ids) NOT BETWEEN 1 AND 100
      OR array_position(p_media_ids, NULL) IS NOT NULL
      OR cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_media_ids) x)) <> cardinality(p_media_ids) THEN
      RAISE EXCEPTION 'invalid media export selection' USING ERRCODE='22023';
    END IF;
    IF EXISTS (
      SELECT 1 FROM unnest(p_media_ids) requested(id)
      WHERE NOT app_internal.media_can_download_original(p_session_hash,requested.id)
        OR EXISTS (SELECT 1 FROM m10.resources r WHERE r.id=requested.id AND r.deleted_at IS NOT NULL)
    ) THEN
      RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501';
    END IF;
    SELECT array_agg(x ORDER BY x) INTO selected_ids FROM unnest(p_media_ids) x;
  ELSE
    IF p_album IS NULL OR cardinality(p_media_ids) <> 0
      OR NOT EXISTS (
        SELECT 1 FROM m10.resources r JOIN m02.album a ON a.id=r.id
        WHERE r.id=p_album AND r.module='M02' AND r.kind='album'
          AND r.deleted_at IS NULL AND app_internal.can_read_resource(p_session_hash,r.id)
      ) THEN
      RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501';
    END IF;
    SELECT array_agg(m.id ORDER BY m.id) INTO selected_ids
    FROM m02.media_album am
    JOIN m02.media m ON m.id=am.media_id
    JOIN m10.resources r ON r.id=m.id AND r.deleted_at IS NULL
    WHERE am.album_id=p_album
      AND app_internal.media_can_download_original(p_session_hash,m.id);
    IF coalesce(cardinality(selected_ids),0) = 0 THEN
      RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501';
    END IF;
  END IF;

  fingerprint := encode(sha256(convert_to(
    jsonb_build_array(p_scope,p_album,selected_ids)::text,'UTF8'
  )),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M02' OR prior.action<>'media.export.request'
      OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='23505';
    END IF;
    RETURN prior.result_ref;
  END IF;

  INSERT INTO m02.media_export_jobs(actor_id,scope,album_id,media_ids,item_count)
    VALUES(actor,p_scope,p_album,selected_ids,cardinality(selected_ids))
    RETURNING id INTO result;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M02','media.export.request',fingerprint,result);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M02','media.export.request',result);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M02',result,1,'media.export.requested');
  RETURN result;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.create_media_export_request(text,uuid,text,uuid,uuid[]) FROM PUBLIC;

CREATE FUNCTION app_internal.list_media_export_requests(p_session_hash text)
RETURNS TABLE(id uuid,scope text,status text,item_count integer,created_at timestamptz,completed_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT j.id,j.scope,j.status,j.item_count,j.created_at,j.completed_at
  FROM m02.media_export_jobs j
  WHERE j.actor_id=app_internal.session_actor(p_session_hash)
  ORDER BY j.created_at DESC,j.id DESC
  LIMIT 50;
$fn$;
REVOKE ALL ON FUNCTION app_internal.list_media_export_requests(text) FROM PUBLIC;
