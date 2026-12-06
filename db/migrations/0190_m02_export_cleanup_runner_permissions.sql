-- Allow the least-privilege application runtime to run bounded cleanup claims.
-- Fresh installs also receive these grants from scripts/provision_runtime.py.
DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.claim_expired_media_export_artifacts(integer),
      app_internal.finish_expired_media_export_artifact_cleanup(uuid,integer,uuid),
      app_internal.release_expired_media_export_artifact_cleanup(uuid,integer,uuid),
      app_internal.claim_media_export_orphan_cleanup(integer),
      app_internal.release_media_export_orphan_cleanup(uuid,uuid,uuid),
      app_internal.finish_media_export_orphan_cleanup(uuid,uuid,uuid)
      TO ourspace_runtime;
  END IF;
END;
$grant$;
