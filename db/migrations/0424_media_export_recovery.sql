-- A progress update is not a committed library checkpoint. Only durable
-- per-item states survive a lease change.
CREATE OR REPLACE FUNCTION app_internal.claim_media_export_job(p_lease_seconds integer DEFAULT 60)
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
    SELECT j.id,gen_random_uuid() AS new_lease FROM media_library.media_export_jobs j
    WHERE j.status='queued' OR (j.status='processing' AND j.lease_expires_at<=clock_timestamp())
    ORDER BY j.created_at,j.id FOR UPDATE SKIP LOCKED LIMIT 1
  )
  UPDATE media_library.media_export_jobs j
  SET status='processing',lease_token=c.new_lease,last_lease_token=c.new_lease,
      lease_expires_at=clock_timestamp()+make_interval(secs=>p_lease_seconds),
      exported_count=CASE WHEN j.scope='library' THEN
        (SELECT count(*) FROM media_library.media_export_items i
         WHERE i.job_id=j.id AND i.state='exported') ELSE 0 END,
      skipped_count=CASE WHEN j.scope='library' THEN
        (SELECT count(*) FROM media_library.media_export_items i
         WHERE i.job_id=j.id AND i.state='skipped') ELSE 0 END,
      attempt_count=j.attempt_count+1,updated_at=clock_timestamp()
  FROM candidate c WHERE j.id=c.id
  RETURNING j.id,j.actor_id,j.scope,j.album_id,j.media_ids,j.lease_token,j.attempt_count,
    j.library_cursor,
    coalesce((SELECT max(cp.part_number)+1 FROM media_library.media_export_part_checkpoints cp
              WHERE cp.job_id=j.id),1),j.item_count,j.exported_count,j.skipped_count;
END;
$fn$;

CREATE OR REPLACE FUNCTION app_internal.fail_media_export_library_part(
  p_job uuid,
  p_lease uuid,
  p_object uuid DEFAULT NULL
) RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  current_job media_library.media_export_jobs%ROWTYPE;
BEGIN
  IF p_job IS NULL OR p_lease IS NULL THEN
    RAISE EXCEPTION 'invalid library export failure' USING ERRCODE='22023';
  END IF;
  SELECT * INTO current_job FROM media_library.media_export_jobs WHERE id=p_job FOR UPDATE;
  IF NOT FOUND OR current_job.scope<>'library' THEN RETURN false; END IF;
  IF current_job.last_lease_token IS DISTINCT FROM p_lease THEN RETURN false; END IF;
  IF current_job.status='processing' AND current_job.lease_token=p_lease
     AND current_job.lease_expires_at>clock_timestamp() THEN
    UPDATE media_library.media_export_jobs SET status='failed',updated_at=clock_timestamp(),
      lease_token=NULL,lease_expires_at=NULL WHERE id=p_job;
    current_job.status:='failed';
  ELSIF current_job.status NOT IN ('failed','cancelled') THEN
    RETURN false;
  END IF;

  IF p_object IS NULL THEN RETURN true; END IF;
  IF EXISTS (SELECT 1 FROM media_library.media_export_artifacts
      WHERE bucket='media-exports' AND object_key=p_object)
    OR EXISTS (SELECT 1 FROM media_library.media_export_part_checkpoints WHERE object_key=p_object) THEN
    RETURN false;
  END IF;
  INSERT INTO media_library.media_export_orphan_cleanup(job_id,object_key)
    VALUES(p_job,p_object) ON CONFLICT (object_key) DO NOTHING;
  RETURN EXISTS (SELECT 1 FROM media_library.media_export_orphan_cleanup
    WHERE job_id=p_job AND object_key=p_object);
END;
$fn$;

-- Reserve a fresh object before PUT. Grace allows in-flight Storage requests
-- to finish even after cancellation. The insert trigger consumes the receipt
-- atomically with the actual artifact, including on a lost commit response.
ALTER TABLE media_library.media_export_orphan_cleanup ADD COLUMN upload_lease uuid;

CREATE FUNCTION app_internal.reserve_media_export_upload(p_job uuid,p_lease uuid,p_object uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  PERFORM 1 FROM media_library.media_export_jobs WHERE id=p_job
    AND status='processing' AND lease_token=p_lease AND lease_expires_at>clock_timestamp()
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'export lease unavailable'; END IF;
  INSERT INTO media_library.media_export_orphan_cleanup(job_id,object_key,upload_lease)
    VALUES(p_job,p_object,p_lease);
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.reserve_media_export_upload(uuid,uuid,uuid) FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.reserve_media_export_upload(uuid,uuid,uuid)
      TO ourspace_runtime;
  END IF;
END;
$grant$;

CREATE FUNCTION app_internal.commit_media_export_upload()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  DELETE FROM media_library.media_export_orphan_cleanup
    WHERE job_id=NEW.job_id AND object_key=NEW.object_key AND cleanup_token IS NULL;
  IF EXISTS (SELECT 1 FROM media_library.media_export_orphan_cleanup WHERE object_key=NEW.object_key)
    THEN RAISE EXCEPTION 'export object unavailable'; END IF;
  RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.commit_media_export_upload() FROM PUBLIC;
CREATE TRIGGER commit_media_export_upload AFTER INSERT ON media_library.media_export_artifacts
  FOR EACH ROW EXECUTE FUNCTION app_internal.commit_media_export_upload();

CREATE OR REPLACE FUNCTION app_internal.claim_media_export_orphan_cleanup(p_limit integer)
RETURNS TABLE(job_id uuid,object_key uuid,cleanup_token uuid)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'invalid cleanup batch' USING ERRCODE='22023';
  END IF;
  RETURN QUERY
  WITH candidates AS (
    SELECT c.job_id,c.object_key FROM media_library.media_export_orphan_cleanup c
    WHERE (c.lease_expires_at IS NULL OR c.lease_expires_at<=clock_timestamp())
      AND (c.upload_lease IS NULL OR (c.created_at<=clock_timestamp()-interval '10 minutes'
        AND NOT EXISTS (SELECT 1 FROM media_library.media_export_jobs j WHERE j.id=c.job_id
          AND j.status='processing' AND j.lease_token=c.upload_lease AND j.lease_expires_at>clock_timestamp())))
      AND NOT EXISTS (SELECT 1 FROM media_library.media_export_artifacts f WHERE f.object_key=c.object_key)
      AND NOT EXISTS (SELECT 1 FROM media_library.media_export_part_checkpoints p WHERE p.object_key=c.object_key)
    ORDER BY c.created_at,c.object_key FOR UPDATE SKIP LOCKED LIMIT p_limit
  )
  UPDATE media_library.media_export_orphan_cleanup c SET cleanup_token=gen_random_uuid(),
    lease_expires_at=clock_timestamp()+interval '120 seconds'
  FROM candidates x WHERE c.job_id=x.job_id AND c.object_key=x.object_key
  RETURNING c.job_id,c.object_key,c.cleanup_token;
END;
$fn$;

CREATE OR REPLACE FUNCTION app_internal.finish_media_export_orphan_cleanup(
  p_job uuid,p_object uuid,p_token uuid
) RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF p_job IS NULL OR p_object IS NULL OR p_token IS NULL THEN
    RAISE EXCEPTION 'invalid orphan cleanup receipt' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM media_library.media_export_artifacts
      WHERE bucket='media-exports' AND object_key=p_object)
    OR EXISTS (SELECT 1 FROM media_library.media_export_part_checkpoints WHERE object_key=p_object) THEN
    RETURN false;
  END IF;
  DELETE FROM media_library.media_export_orphan_cleanup
    WHERE job_id=p_job AND object_key=p_object AND cleanup_token=p_token
      AND lease_expires_at>clock_timestamp();
  RETURN FOUND;
END;
$fn$;

CREATE OR REPLACE FUNCTION app_internal.claim_expired_media_export_artifacts(p_limit integer DEFAULT 100)
RETURNS TABLE(job_id uuid,part_number integer,bucket text,object_key text,cleanup_token uuid)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'invalid cleanup batch' USING ERRCODE='22023';
  END IF;

  RETURN QUERY
  WITH candidates AS (
    SELECT f.job_id,f.part_number
    FROM media_library.media_export_artifacts f
    WHERE f.expires_at<=clock_timestamp()
      AND EXISTS (SELECT 1 FROM media_library.media_export_jobs j
        WHERE j.id=f.job_id AND j.status IN ('completed','failed','cancelled'))
      AND (f.cleanup_lease_expires_at IS NULL OR f.cleanup_lease_expires_at<=clock_timestamp())
    ORDER BY f.expires_at,f.job_id,f.part_number
    LIMIT p_limit
    FOR UPDATE SKIP LOCKED
  ), claimed AS (
    UPDATE media_library.media_export_artifacts f
    SET cleanup_token=gen_random_uuid(),
        cleanup_lease_expires_at=clock_timestamp()+interval '5 minutes'
    FROM candidates c
    WHERE f.job_id=c.job_id AND f.part_number=c.part_number
    RETURNING f.job_id,f.part_number,f.bucket,f.object_key,f.cleanup_token
  )
  SELECT c.job_id,c.part_number,c.bucket,c.object_key::text,c.cleanup_token FROM claimed c;
END;
$fn$;
