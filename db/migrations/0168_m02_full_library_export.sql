-- Allow one bounded snapshot of the actor's exportable library, including
-- media that is not currently in an album. Never accept client-supplied IDs
-- for this scope, and reject oversized snapshots rather than truncating them.
ALTER TABLE m02.media_export_jobs
  DROP CONSTRAINT media_export_jobs_scope_check,
  ADD CONSTRAINT media_export_jobs_scope_check
    CHECK (scope IN ('selection','album','library')),
  DROP CONSTRAINT media_export_jobs_check1,
  ADD CONSTRAINT media_export_jobs_check1 CHECK (
    (scope='album' AND album_id IS NOT NULL AND item_count BETWEEN 1 AND 1000)
    OR (scope='selection' AND album_id IS NULL AND item_count BETWEEN 1 AND 100)
    OR (scope='library' AND album_id IS NULL AND item_count BETWEEN 1 AND 1000)
  ),
  DROP CONSTRAINT media_export_jobs_album_item_count,
  ADD CONSTRAINT media_export_jobs_album_item_count
    CHECK (scope NOT IN ('album','library') OR item_count<=1000);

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
      ORDER BY m.id LIMIT 1001
    ) page;
    IF coalesce(cardinality(selected_ids),0)=0 THEN
      RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501';
    END IF;
    IF cardinality(selected_ids)>1000 THEN
      RAISE EXCEPTION 'library export exceeds existing bounded package size' USING ERRCODE='22023';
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
