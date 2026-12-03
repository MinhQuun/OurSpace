-- Worker leases make queue claims retryable while ensuring a stale worker cannot
-- continue reading after another worker has reclaimed the job.
ALTER TABLE m02.media_export_jobs
  ADD COLUMN lease_token uuid,
  ADD COLUMN lease_expires_at timestamptz,
  ADD COLUMN attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
  ADD CONSTRAINT media_export_jobs_lease_pair
    CHECK ((lease_token IS NULL) = (lease_expires_at IS NULL));

CREATE INDEX media_export_jobs_claimable
  ON m02.media_export_jobs(status, created_at, id)
  WHERE status IN ('queued','processing');

CREATE FUNCTION app_internal.claim_media_export_job(p_lease_seconds integer DEFAULT 60)
RETURNS TABLE(job_id uuid,actor_id uuid,scope text,album_id uuid,media_ids uuid[],lease_token uuid,attempt_count integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF p_lease_seconds IS NULL OR p_lease_seconds NOT BETWEEN 15 AND 300 THEN
    RAISE EXCEPTION 'invalid export lease duration' USING ERRCODE='22023';
  END IF;
  RETURN QUERY
  WITH candidate AS (
    SELECT j.id
    FROM m02.media_export_jobs j
    WHERE j.status='queued'
       OR (j.status='processing' AND j.lease_expires_at<=clock_timestamp())
    ORDER BY j.created_at,j.id
    FOR UPDATE SKIP LOCKED
    LIMIT 1
  )
  UPDATE m02.media_export_jobs j
  SET status='processing',lease_token=gen_random_uuid(),
      lease_expires_at=clock_timestamp()+make_interval(secs=>p_lease_seconds),
      attempt_count=j.attempt_count+1,updated_at=clock_timestamp()
  FROM candidate c
  WHERE j.id=c.id
  RETURNING j.id,j.actor_id,j.scope,j.album_id,j.media_ids,j.lease_token,j.attempt_count;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.claim_media_export_job(integer) FROM PUBLIC;

-- Resolve one source only while the caller owns the active lease and the actor
-- still has base read and explicit original-download permission.
CREATE FUNCTION app_internal.resolve_media_export_source(p_job uuid,p_lease uuid,p_media uuid)
RETURNS TABLE(binary_id uuid,bucket text,object_key uuid,byte_size bigint,sha256 text,
              original_name text,mime_type text,title text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT b.id,b.bucket,b.object_key,b.byte_size,b.sha256,m.original_name,m.mime_type,m.title
  FROM m02.media_export_jobs j
  JOIN m10.accounts a ON a.id=j.actor_id AND a.state='active'
  JOIN m10.resources r ON r.id=p_media AND r.module='M02' AND r.kind='media'
    AND r.deleted_at IS NULL AND r.access_mode='standard'
  JOIN m02.media m ON m.id=r.id
  LEFT JOIN m02.media_copy_sources copy ON copy.copy_id=m.id
  JOIN app_internal.binary_objects b ON b.purpose='original'
    AND ((b.resource_id=m.id) OR (b.id=copy.binary_id))
  WHERE j.id=p_job AND j.status='processing' AND j.lease_token=p_lease
    AND j.lease_expires_at>clock_timestamp()
    AND p_media=ANY(j.media_ids)
    AND (r.owner_id=j.actor_id OR EXISTS (
      SELECT 1 FROM m10.resource_grants g
      JOIN m10.couple_spaces s ON s.id=g.space_id
      LEFT JOIN m10.space_disconnects d ON d.space_id=s.id
      WHERE g.resource_id=r.id AND g.grantee_id=j.actor_id AND g.revoked_at IS NULL
        AND g.role IN ('viewer','commenter','editor')
        AND (s.state='active' OR (s.state IN ('disconnecting','frozen')
          AND d.processing_until>statement_timestamp()))
    ))
    AND (r.owner_id=j.actor_id OR EXISTS (
      SELECT 1 FROM m10.resource_grants g
      WHERE g.resource_id=r.id AND g.grantee_id=j.actor_id
        AND g.revoked_at IS NULL AND g.can_download
    ))
  ORDER BY b.created_at DESC,b.id DESC
  LIMIT 1;
$fn$;
REVOKE ALL ON FUNCTION app_internal.resolve_media_export_source(uuid,uuid,uuid) FROM PUBLIC;
