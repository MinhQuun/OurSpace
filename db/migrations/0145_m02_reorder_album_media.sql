CREATE FUNCTION app_internal.reorder_album_media(
  p_session_hash text,p_command uuid,p_album uuid,p_version bigint,p_media_ids uuid[]
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  revision bigint;
  readable_count bigint;
  visible_slots integer[];
  position_offset integer;
BEGIN
  IF p_command IS NULL OR p_album IS NULL OR p_version IS NULL OR p_version<1
    OR p_media_ids IS NULL OR (array_ndims(p_media_ids) IS NOT NULL AND array_ndims(p_media_ids)<>1) THEN
    RAISE EXCEPTION 'invalid album media order' USING ERRCODE='22023';
  END IF;
  actor:=app_internal.lock_album_edit(p_session_hash,p_album);
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_album,p_version,p_media_ids)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M02' OR prior.action<>'album.reorder_media' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT version INTO revision FROM m02.album WHERE id=p_album;
  IF revision<>p_version THEN RAISE EXCEPTION 'version conflict' USING ERRCODE='23505'; END IF;

  SELECT count(*) INTO readable_count FROM m02.media_album ma
  WHERE ma.album_id=p_album AND app_internal.can_read_resource(p_session_hash,ma.media_id);
  IF cardinality(p_media_ids)<>readable_count
    OR cardinality(p_media_ids)<>(SELECT count(DISTINCT requested.media_id) FROM unnest(p_media_ids) requested(media_id))
    OR EXISTS(SELECT 1 FROM unnest(p_media_ids) requested(media_id)
      WHERE requested.media_id IS NULL OR NOT EXISTS(
        SELECT 1 FROM m02.media_album ma WHERE ma.album_id=p_album AND ma.media_id=requested.media_id
          AND app_internal.can_read_resource(p_session_hash,ma.media_id))) THEN
    RAISE EXCEPTION 'album membership changed' USING ERRCODE='22023';
  END IF;

  -- Preserve the exact position slots of readable members so hidden media never
  -- moves, appears in the command payload, or affects a count returned to editor.
  SELECT array_agg(ma.position ORDER BY ma.position) INTO visible_slots
  FROM m02.media_album ma
  WHERE ma.album_id=p_album AND app_internal.can_read_resource(p_session_hash,ma.media_id);
  SELECT coalesce(max(ma.position),0)+cardinality(p_media_ids)+1 INTO position_offset
  FROM m02.media_album ma WHERE ma.album_id=p_album;
  UPDATE m02.media_album ma SET position=ma.position+position_offset
  WHERE ma.album_id=p_album AND app_internal.can_read_resource(p_session_hash,ma.media_id);
  WITH requested AS (
    SELECT media_id,ordinality::integer AS ordinal FROM unnest(p_media_ids) WITH ORDINALITY r(media_id,ordinality)
  )
  UPDATE m02.media_album ma SET position=visible_slots[requested.ordinal]
  FROM requested WHERE ma.album_id=p_album AND ma.media_id=requested.media_id;

  UPDATE m02.album SET updated_at=clock_timestamp() WHERE id=p_album RETURNING version INTO revision;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M02','album.reorder_media',fingerprint,p_album);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M02','album.reorder_media',p_album);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M02',p_album,revision,'album.media.reordered');
  RETURN p_album;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.reorder_album_media(text,uuid,uuid,bigint,uuid[]) FROM PUBLIC;
