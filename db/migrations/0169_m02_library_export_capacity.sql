-- Extend library exports beyond the album package size without changing
-- selection or album limits. ZIP32 supports at most 65,535 entries, one of
-- which is the required manifest.
ALTER TABLE m02.media_export_jobs
  DROP CONSTRAINT media_export_jobs_check1,
  ADD CONSTRAINT media_export_jobs_check1 CHECK (
    (scope='album' AND album_id IS NOT NULL AND item_count BETWEEN 1 AND 1000)
    OR (scope='selection' AND album_id IS NULL AND item_count BETWEEN 1 AND 100)
    OR (scope='library' AND album_id IS NULL AND item_count BETWEEN 1 AND 65534)
  ),
  DROP CONSTRAINT media_export_jobs_album_item_count,
  ADD CONSTRAINT media_export_jobs_album_item_count
    CHECK (scope<>'album' OR item_count<=1000);

ALTER TABLE m02.media_export_artifacts
  DROP CONSTRAINT media_export_artifacts_media_ids_check,
  ADD CONSTRAINT media_export_artifacts_media_ids_check
    CHECK (cardinality(media_ids) BETWEEN 1 AND 65534);

CREATE OR REPLACE FUNCTION app_internal.create_media_export_request(
  p_session_hash text, p_command uuid, p_scope text, p_album uuid, p_media_ids uuid[]
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid;
  selected_ids uuid[];
  fingerprint text;
  prior app_internal.command_receipts%ROWTYPE;
  result uuid;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_scope NOT IN ('selection','album','library')
    OR p_media_ids IS NULL THEN
    RAISE EXCEPTION 'invalid media export request' USING ERRCODE='22023';
  END IF;

  PERFORM 1 FROM m10.accounts WHERE id=actor AND state='active' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM m10.sessions WHERE account_id=actor AND token_hash=p_session_hash
    AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501'; END IF;

  IF p_scope='selection' THEN
    IF p_album IS NOT NULL OR cardinality(p_media_ids) NOT BETWEEN 1 AND 100
      OR array_position(p_media_ids,NULL) IS NOT NULL
      OR cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_media_ids) x))<>cardinality(p_media_ids) THEN
      RAISE EXCEPTION 'invalid media export selection' USING ERRCODE='22023';
    END IF;
    IF EXISTS (
      SELECT 1 FROM unnest(p_media_ids) requested(id)
      WHERE NOT app_internal.media_can_download_original(p_session_hash,requested.id)
        OR EXISTS (SELECT 1 FROM m10.resources r WHERE r.id=requested.id AND r.deleted_at IS NOT NULL)
    ) THEN
      RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501';
    END IF;
    SELECT array_agg(x ORDER BY x) INTO selected_ids FROM unnest(p_media_ids) x;
  ELSIF p_scope='album' THEN
    IF p_album IS NULL OR cardinality(p_media_ids)<>0
      OR NOT EXISTS (
        SELECT 1 FROM m10.resources r JOIN m02.album a ON a.id=r.id
        WHERE r.id=p_album AND r.module='M02' AND r.kind='album'
          AND r.deleted_at IS NULL AND app_internal.can_read_resource(p_session_hash,r.id)
      ) THEN
      RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501';
    END IF;
    SELECT array_agg(page.id ORDER BY page.id) INTO selected_ids
    FROM (
      SELECT m.id FROM m02.media_album am
      JOIN m02.media m ON m.id=am.media_id
      JOIN m10.resources r ON r.id=m.id AND r.deleted_at IS NULL
      WHERE am.album_id=p_album AND app_internal.media_can_download_original(p_session_hash,m.id)
      ORDER BY m.id LIMIT 1001
    ) page;
    IF coalesce(cardinality(selected_ids),0)=0 THEN
      RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501';
    END IF;
    IF cardinality(selected_ids)>1000 THEN
      RAISE EXCEPTION 'album export exceeds bounded request size' USING ERRCODE='22023';
    END IF;
  ELSE
    IF p_album IS NOT NULL OR cardinality(p_media_ids)<>0 THEN
      RAISE EXCEPTION 'invalid library export request' USING ERRCODE='22023';
    END IF;
    SELECT array_agg(page.id ORDER BY page.id) INTO selected_ids
    FROM (
      SELECT m.id FROM m02.media m
      JOIN m10.resources r ON r.id=m.id AND r.deleted_at IS NULL
      WHERE (r.owner_id=actor OR EXISTS (
        SELECT 1 FROM m10.resource_grants g
        WHERE g.resource_id=r.id AND g.grantee_id=actor
          AND g.revoked_at IS NULL AND g.can_download
      ))
        AND app_internal.media_actor_can_export(actor,m.id)
      ORDER BY m.id LIMIT 65535
    ) page;
    IF coalesce(cardinality(selected_ids),0)=0 THEN
      RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501';
    END IF;
    IF cardinality(selected_ids)>65534 THEN
      RAISE EXCEPTION 'library export exceeds ZIP32 entry capacity' USING ERRCODE='22023';
    END IF;
  END IF;

  fingerprint := encode(sha256(convert_to(
    jsonb_build_array(p_scope,p_album,selected_ids)::text,'UTF8'
  )),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M02' OR prior.action<>'media.export.request'
      OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='23505';
    END IF;
    RETURN prior.result_ref;
  END IF;

  INSERT INTO m02.media_export_jobs(actor_id,scope,album_id,media_ids,item_count)
    VALUES(actor,p_scope,p_album,selected_ids,cardinality(selected_ids))
    RETURNING id INTO result;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M02','media.export.request',fingerprint,result);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M02','media.export.request',result);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M02',result,1,'media.export.requested');
  RETURN result;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.create_media_export_request(text,uuid,text,uuid,uuid[]) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.complete_media_export_job(
  p_job uuid,p_lease uuid,p_object uuid,p_byte_size bigint,p_sha256 text,
  p_media_ids uuid[],p_expires timestamptz
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE current_job m02.media_export_jobs%ROWTYPE;
BEGIN
  IF p_job IS NULL OR p_lease IS NULL OR p_object IS NULL
    OR p_byte_size IS NULL OR p_byte_size NOT BETWEEN 1 AND 524288000
    OR p_sha256 IS NULL OR p_sha256 !~ '^[a-f0-9]{64}$'
    OR p_media_ids IS NULL OR cardinality(p_media_ids) NOT BETWEEN 1 AND 65534
    OR array_position(p_media_ids,NULL) IS NOT NULL
    OR cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_media_ids) x))<>cardinality(p_media_ids)
    OR p_expires IS NULL OR p_expires<=clock_timestamp()
    OR p_expires>clock_timestamp()+interval '24 hours' THEN
    RAISE EXCEPTION 'invalid media export artifact' USING ERRCODE='22023';
  END IF;
  SELECT * INTO current_job FROM m02.media_export_jobs j WHERE j.id=p_job FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'media export lease unavailable' USING ERRCODE='42501'; END IF;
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
    updated_at=clock_timestamp(),lease_token=NULL,lease_expires_at=NULL WHERE id=p_job;
  RETURN true;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.complete_media_export_job(uuid,uuid,uuid,bigint,text,uuid[],timestamptz) FROM PUBLIC;
