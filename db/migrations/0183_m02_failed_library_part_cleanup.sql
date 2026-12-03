CREATE TABLE m02.media_export_orphan_cleanup (
  job_id uuid NOT NULL REFERENCES m02.media_export_jobs(id) ON DELETE CASCADE,
  object_key uuid NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  cleanup_token uuid,
  lease_expires_at timestamptz,
  PRIMARY KEY(job_id, object_key)
);

ALTER TABLE m02.media_export_jobs ADD COLUMN last_lease_token uuid;

DROP FUNCTION app_internal.claim_media_export_job(integer);
CREATE FUNCTION app_internal.claim_media_export_job(p_lease_seconds integer DEFAULT 60)
RETURNS TABLE(job_id uuid,actor_id uuid,scope text,album_id uuid,media_ids uuid[],lease_token uuid,
              attempt_count integer,library_cursor bigint,next_part integer,item_count bigint,
              exported_count bigint,skipped_count bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF p_lease_seconds IS NULL OR p_lease_seconds NOT BETWEEN 15 AND 300 THEN
    RAISE EXCEPTION 'invalid export lease duration' USING ERRCODE='22023';
  END IF;
  RETURN QUERY
  WITH candidate AS (
    SELECT j.id,gen_random_uuid() AS new_lease FROM m02.media_export_jobs j
    WHERE j.status='queued' OR (j.status='processing' AND j.lease_expires_at<=clock_timestamp())
    ORDER BY j.created_at,j.id FOR UPDATE SKIP LOCKED LIMIT 1
  )
  UPDATE m02.media_export_jobs j
  SET status='processing',lease_token=c.new_lease,last_lease_token=c.new_lease,
      lease_expires_at=clock_timestamp()+make_interval(secs=>p_lease_seconds),
      attempt_count=j.attempt_count+1,updated_at=clock_timestamp()
  FROM candidate c WHERE j.id=c.id
  RETURNING j.id,j.actor_id,j.scope,j.album_id,j.media_ids,j.lease_token,j.attempt_count,
    j.library_cursor,
    coalesce((SELECT max(cp.part_number)+1 FROM m02.media_export_part_checkpoints cp
              WHERE cp.job_id=j.id),1),j.item_count,j.exported_count,j.skipped_count;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.claim_media_export_job(integer) FROM PUBLIC;

CREATE FUNCTION app_internal.fail_media_export_library_part(
  p_job uuid,
  p_lease uuid,
  p_object uuid DEFAULT NULL
) RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  current_job m02.media_export_jobs%ROWTYPE;
BEGIN
  IF p_job IS NULL OR p_lease IS NULL THEN
    RAISE EXCEPTION 'invalid library export failure' USING ERRCODE='22023';
  END IF;
  SELECT * INTO current_job FROM m02.media_export_jobs WHERE id=p_job FOR UPDATE;
  IF NOT FOUND OR current_job.scope<>'library' THEN RETURN false; END IF;
  IF current_job.last_lease_token IS DISTINCT FROM p_lease THEN RETURN false; END IF;
  IF current_job.status='processing' AND current_job.lease_token=p_lease THEN
    UPDATE m02.media_export_jobs SET status='failed',updated_at=clock_timestamp(),
      lease_token=NULL,lease_expires_at=NULL WHERE id=p_job;
    current_job.status:='failed';
  ELSIF current_job.status NOT IN ('failed','cancelled') THEN
    RETURN false;
  END IF;

  IF p_object IS NULL THEN RETURN true; END IF;
  IF EXISTS (SELECT 1 FROM m02.media_export_artifacts
      WHERE bucket='media-exports' AND object_key=p_object)
    OR EXISTS (SELECT 1 FROM m02.media_export_part_checkpoints WHERE object_key=p_object) THEN
    RETURN false;
  END IF;
  INSERT INTO m02.media_export_orphan_cleanup(job_id,object_key)
    VALUES(p_job,p_object) ON CONFLICT (object_key) DO NOTHING;
  RETURN EXISTS (SELECT 1 FROM m02.media_export_orphan_cleanup
    WHERE job_id=p_job AND object_key=p_object);
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.fail_media_export_library_part(uuid,uuid,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.claim_media_export_orphan_cleanup(p_limit integer)
RETURNS TABLE(job_id uuid,object_key uuid,cleanup_token uuid)
LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  WITH candidates AS (
    SELECT c.job_id,c.object_key FROM m02.media_export_orphan_cleanup c
    WHERE c.lease_expires_at IS NULL OR c.lease_expires_at<=clock_timestamp()
    ORDER BY c.created_at,c.object_key FOR UPDATE SKIP LOCKED LIMIT p_limit
  )
  UPDATE m02.media_export_orphan_cleanup c SET cleanup_token=gen_random_uuid(),
    lease_expires_at=clock_timestamp()+interval '120 seconds'
  FROM candidates x WHERE c.job_id=x.job_id AND c.object_key=x.object_key
  RETURNING c.job_id,c.object_key,c.cleanup_token
$fn$;
REVOKE ALL ON FUNCTION app_internal.claim_media_export_orphan_cleanup(integer) FROM PUBLIC;

CREATE FUNCTION app_internal.release_media_export_orphan_cleanup(
  p_job uuid,p_object uuid,p_token uuid
) RETURNS boolean
LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  UPDATE m02.media_export_orphan_cleanup SET cleanup_token=NULL,lease_expires_at=NULL
  WHERE job_id=p_job AND object_key=p_object AND cleanup_token=p_token
  RETURNING true
$fn$;
REVOKE ALL ON FUNCTION app_internal.release_media_export_orphan_cleanup(uuid,uuid,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.finish_media_export_orphan_cleanup(
  p_job uuid,p_object uuid,p_token uuid
) RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF p_job IS NULL OR p_object IS NULL OR p_token IS NULL THEN
    RAISE EXCEPTION 'invalid orphan cleanup receipt' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM m02.media_export_artifacts
      WHERE bucket='media-exports' AND object_key=p_object)
    OR EXISTS (SELECT 1 FROM m02.media_export_part_checkpoints WHERE object_key=p_object) THEN
    RETURN false;
  END IF;
  DELETE FROM m02.media_export_orphan_cleanup
    WHERE job_id=p_job AND object_key=p_object AND cleanup_token=p_token;
  RETURN FOUND;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.finish_media_export_orphan_cleanup(uuid,uuid,uuid) FROM PUBLIC;

DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.claim_media_export_job(integer)
      TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.fail_media_export_library_part(uuid,uuid,uuid)
      TO ourspace_runtime;
  END IF;
END;
$grant$;
