-- Storage objects must be removed before their rows. A short database lease
-- permits bounded concurrent workers and lets interrupted batches be retried.
ALTER TABLE m02.media_export_artifacts
  ADD COLUMN cleanup_token uuid,
  ADD COLUMN cleanup_lease_expires_at timestamptz,
  ADD CONSTRAINT media_export_artifact_cleanup_lease_pair
    CHECK ((cleanup_token IS NULL) = (cleanup_lease_expires_at IS NULL));

CREATE INDEX media_export_artifacts_cleanup
  ON m02.media_export_artifacts(expires_at,job_id,part_number);

CREATE FUNCTION app_internal.claim_expired_media_export_artifacts(p_limit integer DEFAULT 100)
RETURNS TABLE(job_id uuid,part_number integer,bucket text,object_key text,cleanup_token uuid)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 1000 THEN
    RAISE EXCEPTION 'invalid cleanup batch' USING ERRCODE='22023';
  END IF;

  RETURN QUERY
  WITH candidates AS (
    SELECT f.job_id,f.part_number
    FROM m02.media_export_artifacts f
    WHERE f.expires_at<=clock_timestamp()
      AND (f.cleanup_lease_expires_at IS NULL OR f.cleanup_lease_expires_at<=clock_timestamp())
    ORDER BY f.expires_at,f.job_id,f.part_number
    LIMIT p_limit
    FOR UPDATE SKIP LOCKED
  ), claimed AS (
    UPDATE m02.media_export_artifacts f
    SET cleanup_token=gen_random_uuid(),
        cleanup_lease_expires_at=clock_timestamp()+interval '5 minutes'
    FROM candidates c
    WHERE f.job_id=c.job_id AND f.part_number=c.part_number
    RETURNING f.job_id,f.part_number,f.bucket,f.object_key,f.cleanup_token
  )
  SELECT c.job_id,c.part_number,c.bucket,c.object_key::text,c.cleanup_token FROM claimed c;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.claim_expired_media_export_artifacts(integer) FROM PUBLIC;

CREATE FUNCTION app_internal.finish_expired_media_export_artifact_cleanup(
  p_job uuid,p_part integer,p_token uuid
) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE removed integer;
BEGIN
  DELETE FROM m02.media_export_artifacts f
  WHERE f.job_id=p_job AND f.part_number=p_part
    AND f.expires_at<=clock_timestamp()
    AND f.cleanup_token=p_token
    AND f.cleanup_lease_expires_at>clock_timestamp();
  GET DIAGNOSTICS removed=ROW_COUNT;
  RETURN removed=1;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.finish_expired_media_export_artifact_cleanup(uuid,integer,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.release_expired_media_export_artifact_cleanup(
  p_job uuid,p_part integer,p_token uuid
) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE released integer;
BEGIN
  UPDATE m02.media_export_artifacts f
  SET cleanup_token=NULL,cleanup_lease_expires_at=NULL
  WHERE f.job_id=p_job AND f.part_number=p_part
    AND f.cleanup_token=p_token;
  GET DIAGNOSTICS released=ROW_COUNT;
  RETURN released=1;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.release_expired_media_export_artifact_cleanup(uuid,integer,uuid) FROM PUBLIC;
