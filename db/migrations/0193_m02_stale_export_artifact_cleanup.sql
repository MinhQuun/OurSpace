-- Queue upload objects whose worker lost its lease before committing the artifact.
-- The cleanup claim/finish RPCs already fence deletion against committed artifact rows.
CREATE FUNCTION app_internal.queue_media_export_orphan_cleanup(
  p_job uuid,
  p_object uuid
) RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF p_job IS NULL OR p_object IS NULL THEN
    RAISE EXCEPTION 'invalid media export orphan' USING ERRCODE='22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM m02.media_export_jobs WHERE id=p_job) THEN
    RETURN false;
  END IF;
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
REVOKE ALL ON FUNCTION app_internal.queue_media_export_orphan_cleanup(uuid,uuid) FROM PUBLIC;

DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.queue_media_export_orphan_cleanup(uuid,uuid)
      TO ourspace_runtime;
  END IF;
END;
$grant$;
