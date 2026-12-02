ALTER TABLE m02.media_export_jobs
  ADD COLUMN exported_count integer NOT NULL DEFAULT 0 CHECK (exported_count >= 0),
  ADD COLUMN skipped_count integer NOT NULL DEFAULT 0 CHECK (skipped_count >= 0);

CREATE TABLE m02.media_export_artifacts (
  job_id uuid PRIMARY KEY REFERENCES m02.media_export_jobs(id) ON DELETE RESTRICT,
  bucket text NOT NULL CHECK (bucket='media-exports'),
  object_key uuid NOT NULL,
  byte_size bigint NOT NULL CHECK (byte_size BETWEEN 1 AND 524288000),
  sha256 text NOT NULL CHECK (sha256 ~ '^[a-f0-9]{64}$'),
  media_ids uuid[] NOT NULL CHECK (cardinality(media_ids) BETWEEN 1 AND 1000),
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(bucket,object_key)
);
ALTER TABLE m02.media_export_artifacts ENABLE ROW LEVEL SECURITY;
ALTER TABLE m02.media_export_artifacts FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE m02.media_export_artifacts FROM PUBLIC;

CREATE FUNCTION app_internal.media_actor_can_export(p_actor uuid,p_media uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM m10.accounts a
    JOIN m10.resources r ON r.id=p_media
    JOIN m02.media m ON m.id=r.id
    LEFT JOIN m02.media_copy_sources copy ON copy.copy_id=m.id
    WHERE a.id=p_actor AND a.state='active' AND r.id=p_media
      AND r.module='M02' AND r.kind='media' AND r.deleted_at IS NULL
      AND r.access_mode='standard'
      AND (r.owner_id=p_actor OR EXISTS (
        SELECT 1 FROM m10.resource_grants g
        JOIN m10.couple_spaces s ON s.id=g.space_id
        LEFT JOIN m10.space_disconnects d ON d.space_id=s.id
        WHERE g.resource_id=r.id AND g.grantee_id=p_actor AND g.revoked_at IS NULL
          AND g.role IN ('viewer','commenter','editor')
          AND (s.state='active' OR (s.state IN ('disconnecting','frozen')
            AND d.processing_until>statement_timestamp()))
      ))
      AND (r.owner_id=p_actor OR EXISTS (
        SELECT 1 FROM m10.resource_grants g
        WHERE g.resource_id=r.id AND g.grantee_id=p_actor
          AND g.revoked_at IS NULL AND g.can_download
      ))
      AND (EXISTS (SELECT 1 FROM app_internal.binary_objects b
          WHERE b.resource_id=r.id AND b.purpose='original')
        OR EXISTS (SELECT 1 FROM app_internal.binary_objects b
          WHERE b.id=copy.binary_id AND b.purpose='original'))
  );
$fn$;
REVOKE ALL ON FUNCTION app_internal.media_actor_can_export(uuid,uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.resolve_media_export_source(p_job uuid,p_lease uuid,p_media uuid)
RETURNS TABLE(binary_id uuid,bucket text,object_key uuid,byte_size bigint,sha256 text,
              original_name text,mime_type text,title text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT b.id,b.bucket,b.object_key,b.byte_size,b.sha256,m.original_name,m.mime_type,m.title
  FROM m02.media_export_jobs j
  JOIN m02.media m ON m.id=p_media
  LEFT JOIN m02.media_copy_sources copy ON copy.copy_id=m.id
  JOIN app_internal.binary_objects b ON b.purpose='original'
    AND ((b.resource_id=m.id) OR (b.id=copy.binary_id))
  WHERE j.id=p_job AND j.status='processing' AND j.lease_token=p_lease
    AND j.lease_expires_at>clock_timestamp() AND p_media=ANY(j.media_ids)
    AND app_internal.media_actor_can_export(j.actor_id,p_media)
  ORDER BY b.created_at DESC,b.id DESC
  LIMIT 1;
$fn$;
REVOKE ALL ON FUNCTION app_internal.resolve_media_export_source(uuid,uuid,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.record_media_export_progress(
  p_job uuid,p_lease uuid,p_exported integer,p_skipped integer
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE requested integer;
BEGIN
  SELECT item_count INTO requested FROM m02.media_export_jobs
    WHERE id=p_job AND status='processing' AND lease_token=p_lease
      AND lease_expires_at>clock_timestamp() FOR UPDATE;
  IF NOT FOUND OR p_exported IS NULL OR p_skipped IS NULL OR p_exported<0 OR p_skipped<0
    OR p_exported+p_skipped>requested THEN
    RAISE EXCEPTION 'media export lease unavailable' USING ERRCODE='42501';
  END IF;
  UPDATE m02.media_export_jobs SET exported_count=p_exported,skipped_count=p_skipped,
    lease_expires_at=clock_timestamp()+interval '120 seconds',
    updated_at=clock_timestamp() WHERE id=p_job;
  RETURN true;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.record_media_export_progress(uuid,uuid,integer,integer) FROM PUBLIC;

CREATE FUNCTION app_internal.complete_media_export_job(
  p_job uuid,p_lease uuid,p_object uuid,p_byte_size bigint,p_sha256 text,
  p_media_ids uuid[],p_expires timestamptz
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE current_job m02.media_export_jobs%ROWTYPE;
BEGIN
  IF p_job IS NULL OR p_lease IS NULL OR p_object IS NULL
    OR p_byte_size IS NULL OR p_byte_size NOT BETWEEN 1 AND 524288000
    OR p_sha256 IS NULL OR p_sha256 !~ '^[a-f0-9]{64}$'
    OR p_media_ids IS NULL OR cardinality(p_media_ids) NOT BETWEEN 1 AND 1000
    OR array_position(p_media_ids,NULL) IS NOT NULL
    OR cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_media_ids) x))<>cardinality(p_media_ids)
    OR p_expires IS NULL OR p_expires<=clock_timestamp()
    OR p_expires>clock_timestamp()+interval '24 hours' THEN
    RAISE EXCEPTION 'invalid media export artifact' USING ERRCODE='22023';
  END IF;
  SELECT * INTO current_job FROM m02.media_export_jobs j
    WHERE j.id=p_job FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'media export lease unavailable' USING ERRCODE='42501';
  END IF;
  IF current_job.status='completed' THEN
    RETURN EXISTS (
      SELECT 1 FROM m02.media_export_artifacts f
      WHERE f.job_id=p_job AND f.bucket='media-exports' AND f.object_key=p_object
        AND f.byte_size=p_byte_size AND f.sha256=p_sha256
        AND f.media_ids=p_media_ids AND f.expires_at=p_expires
    );
  END IF;
  IF current_job.status<>'processing' OR current_job.lease_token<>p_lease
    OR current_job.lease_expires_at<=clock_timestamp()
    OR NOT (p_media_ids <@ current_job.media_ids) THEN
    RAISE EXCEPTION 'media export lease unavailable' USING ERRCODE='42501';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(p_media_ids) x
    WHERE NOT app_internal.media_actor_can_export(current_job.actor_id,x))
    OR (current_job.scope='album' AND NOT EXISTS (
      SELECT 1 FROM m10.resources r WHERE r.id=current_job.album_id
        AND r.deleted_at IS NULL AND r.access_mode='standard'
        AND (r.owner_id=current_job.actor_id OR EXISTS (
          SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
          LEFT JOIN m10.space_disconnects d ON d.space_id=s.id
          WHERE g.resource_id=r.id AND g.grantee_id=current_job.actor_id AND g.revoked_at IS NULL
            AND g.role IN ('viewer','commenter','editor')
            AND (s.state='active' OR (s.state IN ('disconnecting','frozen')
              AND d.processing_until>statement_timestamp()))
        ))
    )) THEN
    RAISE EXCEPTION 'media export authorization changed' USING ERRCODE='42501';
  END IF;
  INSERT INTO m02.media_export_artifacts(job_id,bucket,object_key,byte_size,sha256,media_ids,expires_at)
    VALUES(p_job,'media-exports',p_object,p_byte_size,p_sha256,p_media_ids,p_expires);
  UPDATE m02.media_export_jobs SET status='completed',exported_count=cardinality(p_media_ids),
    skipped_count=item_count-cardinality(p_media_ids),completed_at=clock_timestamp(),
    updated_at=clock_timestamp(),lease_token=NULL,lease_expires_at=NULL
    WHERE id=p_job;
  RETURN true;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.complete_media_export_job(uuid,uuid,uuid,bigint,text,uuid[],timestamptz) FROM PUBLIC;

CREATE FUNCTION app_internal.fail_media_export_job(p_job uuid,p_lease uuid)
RETURNS boolean LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  UPDATE m02.media_export_jobs SET status='failed',updated_at=clock_timestamp(),
    lease_token=NULL,lease_expires_at=NULL
  WHERE id=p_job AND status='processing' AND lease_token=p_lease
    AND lease_expires_at>clock_timestamp()
  RETURNING true;
$fn$;
REVOKE ALL ON FUNCTION app_internal.fail_media_export_job(uuid,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.read_media_export_artifact(p_session_hash text,p_job uuid)
RETURNS TABLE(bucket text,object_key uuid,byte_size bigint,sha256 text,expires_at timestamptz,
              exported_count integer,skipped_count integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT f.bucket,f.object_key,f.byte_size,f.sha256,f.expires_at,
    j.exported_count,j.skipped_count
  FROM m02.media_export_jobs j
  JOIN m02.media_export_artifacts f ON f.job_id=j.id
  JOIN m10.accounts a ON a.id=j.actor_id AND a.state='active'
  WHERE j.id=p_job AND j.actor_id=app_internal.session_actor(p_session_hash)
    AND j.status='completed' AND f.expires_at>clock_timestamp()
    AND (j.scope<>'album' OR app_internal.can_read_resource(p_session_hash,j.album_id))
    AND NOT EXISTS (SELECT 1 FROM unnest(f.media_ids) x
      WHERE NOT app_internal.media_can_download_original(p_session_hash,x))
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_media_export_artifact(text,uuid) FROM PUBLIC;
