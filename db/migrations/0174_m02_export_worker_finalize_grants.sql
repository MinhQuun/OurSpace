DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.complete_media_export_job(
      uuid,uuid,uuid,bigint,text,uuid[],timestamptz
    ) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.fail_media_export_job(uuid,uuid)
      TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.can_remove_cancelled_media_export_artifact(
      uuid,uuid
    ) TO ourspace_runtime;
  END IF;
END;
$grant$;
