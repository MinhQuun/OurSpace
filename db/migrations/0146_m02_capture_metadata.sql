ALTER TABLE m02.media
 ADD COLUMN captured_local_at timestamp without time zone,
 ADD COLUMN captured_offset_minutes smallint,
 ADD COLUMN captured_provenance text;

ALTER TABLE m02.media ADD CONSTRAINT media_capture_metadata_provenance CHECK (
 (captured_local_at IS NULL AND captured_offset_minutes IS NULL AND captured_provenance IS NULL)
 OR (captured_local_at IS NOT NULL AND isfinite(captured_local_at)
     AND captured_provenance='exif:DateTimeOriginal'
     AND (captured_offset_minutes IS NULL OR captured_offset_minutes BETWEEN -840 AND 840))
);

CREATE FUNCTION app_internal.record_media_capture_metadata(
 p_session_hash text,p_upload uuid,p_local_at timestamp without time zone,p_offset_minutes smallint
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; item m02.upload_items%ROWTYPE; media m02.media%ROWTYPE;
BEGIN
 IF p_upload IS NULL OR p_local_at IS NULL OR NOT isfinite(p_local_at)
 OR (p_offset_minutes IS NOT NULL AND p_offset_minutes NOT BETWEEN -840 AND 840) THEN
  RAISE EXCEPTION 'invalid capture metadata' USING ERRCODE='22023';
 END IF;
 actor:=app_internal.session_actor(p_session_hash);
 IF actor IS NULL THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM m10.accounts WHERE id=actor AND state='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM m10.sessions WHERE account_id=actor AND token_hash=p_session_hash
  AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 SELECT * INTO item FROM m02.upload_items WHERE id=p_upload AND owner_id=actor FOR UPDATE;
 IF NOT FOUND OR item.media_id IS NULL OR item.reused OR item.cancelled_at IS NOT NULL THEN
  RAISE EXCEPTION 'denied' USING ERRCODE='42501';
 END IF;
 SELECT * INTO media FROM m02.media WHERE id=item.media_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
 IF media.captured_local_at IS NOT NULL THEN
  IF media.captured_local_at IS DISTINCT FROM p_local_at
  OR media.captured_offset_minutes IS DISTINCT FROM p_offset_minutes THEN
   RAISE EXCEPTION 'capture metadata conflict' USING ERRCODE='23505';
  END IF;
  RETURN media.id;
 END IF;
 UPDATE m02.media AS target SET captured_local_at=p_local_at,
  captured_offset_minutes=p_offset_minutes,captured_provenance='exif:DateTimeOriginal'
  WHERE target.id=media.id;
 RETURN media.id;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.record_media_capture_metadata(text,uuid,timestamp without time zone,smallint) FROM PUBLIC;
