CREATE FUNCTION app_internal.cancel_media_export_request(
  p_session_hash text,
  p_job uuid
) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid;
  current_status text;
  command_id uuid;
  request_hash text;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_job IS NULL THEN
    RETURN false;
  END IF;

  SELECT status INTO current_status
  FROM m02.media_export_jobs
  WHERE id=p_job AND actor_id=actor
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN false;
  END IF;
  IF current_status='cancelled' THEN
    RETURN true;
  END IF;
  IF current_status NOT IN ('queued','processing') THEN
    RETURN false;
  END IF;

  UPDATE m02.media_export_jobs
  SET status='cancelled',lease_token=NULL,lease_expires_at=NULL,
      updated_at=clock_timestamp()
  WHERE id=p_job AND actor_id=actor;

  command_id := gen_random_uuid();
  request_hash := encode(app_internal.digest(convert_to('media.export.cancel:' || p_job::text, 'UTF8'), 'sha256'), 'hex');
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,command_id,'M02','media.export.cancel',request_hash,p_job);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,command_id,'M02','media.export.cancel',p_job);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,command_id,'M02',p_job,1,'media.export.cancelled');
  RETURN true;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.cancel_media_export_request(text,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.can_remove_cancelled_media_export_artifact(
  p_job uuid,
  p_object uuid
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM m02.media_export_jobs j
    WHERE j.id=p_job AND j.status='cancelled'
  )
  AND NOT EXISTS (
    SELECT 1 FROM m02.media_export_artifacts f
    WHERE f.job_id=p_job OR (f.bucket='media-exports' AND f.object_key=p_object)
  );
$fn$;
REVOKE ALL ON FUNCTION app_internal.can_remove_cancelled_media_export_artifact(uuid,uuid) FROM PUBLIC;
