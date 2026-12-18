DO $migration$
BEGIN
  IF to_regprocedure('app_internal.list_albums(text)') IS NULL THEN
    RAISE EXCEPTION 'Expected ACL-filtered album list function is missing';
  END IF;
  IF to_regprocedure('app_internal.list_album_choices(text,uuid)') IS NULL THEN
    RAISE EXCEPTION 'Expected ACL-filtered album choices function is missing';
  END IF;
END;
$migration$;

-- Fresh databases otherwise have no operational default for these existing read paths.
INSERT INTO app_internal.pairing_request_policies(action, max_requests, window_seconds)
VALUES ('media_album_list', 60, 60), ('media_list', 120, 60)
ON CONFLICT (action) DO NOTHING;

GRANT EXECUTE ON FUNCTION
  app_internal.list_albums(text),
  app_internal.list_album_choices(text,uuid)
TO ourspace_runtime;

GRANT EXECUTE ON FUNCTION
  app_internal.read_media_detail(text,uuid),
  app_internal.read_media_original_name(text,uuid),
  app_internal.media_can_download_original(text,uuid),
  app_internal.media_sharing_version(text,uuid),
  app_internal.read_media_tags(text,uuid),
  app_internal.read_media_favorite(text,uuid),
  app_internal.read_media_memory_date(text,uuid),
  app_internal.media_metadata_edit_context(text,uuid)
TO ourspace_runtime;
