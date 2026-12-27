-- DEC-01. M02 originals are write-once. Pin the exact immutable object
-- and digest, never the current edited variant, URL, filename or bucket.
CREATE FUNCTION app_internal.m08_media_source(p_session text,p_media uuid,p_kind text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object('binary',b.id,'digest',b.sha256,'media',p_media,'kind',p_kind)
  FROM (
    SELECT * FROM app_internal.read_media_preview_source(p_session,p_media) WHERE p_kind='photo'
    UNION ALL
    SELECT * FROM app_internal.read_media_video_source(p_session,p_media) WHERE p_kind='video'
  ) source JOIN app_internal.binary_objects b USING (bucket,object_key,byte_size,sha256)
    JOIN account_platform.resources res ON res.id=p_media AND res.module='M02'
      AND res.kind='media' AND res.deleted_at IS NULL
  WHERE b.byte_size>0 AND b.purpose='original'
    AND NOT EXISTS (SELECT FROM app_internal.binary_objects extra
      WHERE extra.id<>b.id AND extra.resource_id=p_media AND extra.purpose='original')
$$;

CREATE FUNCTION app_internal.m08_capsule_plan(p_session text,p_capsule uuid,p_revision bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE item record; pin jsonb; plan jsonb:='[]';
BEGIN
  IF NOT EXISTS (SELECT FROM special_moments.time_capsules c
      JOIN account_platform.resources r ON r.id=c.id AND r.deleted_at IS NULL
      WHERE c.id=p_capsule AND c.owner_id=app_internal.session_actor(p_session)
        AND c.state IN ('draft','ready') AND c.version=p_revision
        AND c.cancelled_at IS NULL AND c.revoked_at IS NULL
        AND app_internal.m08_reveal_policy(c.space_id)='Allowed') THEN
    RAISE EXCEPTION 'draft unavailable' USING ERRCODE='40001';
  END IF;
  FOR item IN SELECT * FROM special_moments.time_capsule_items
    WHERE capsule_id=p_capsule AND kind IN ('photo','video') ORDER BY position
  LOOP
    pin:=app_internal.m08_media_source(p_session,item.media_resource_id,item.kind);
    IF pin IS NULL THEN RAISE EXCEPTION 'media unavailable' USING ERRCODE='22023'; END IF;
    plan:=plan||jsonb_build_array(pin||jsonb_build_object('position',item.position));
  END LOOP;
  RETURN plan;
END $$;

-- Recheck after the storage read, under the same lock as the final revision,
-- all signatures, the manifest, recipients and the outbox.
CREATE FUNCTION app_internal.m08_seal_verified(p_session text,p_command uuid,p_capsule uuid,p_confirmed boolean,
  p_revision bigint,p_plan jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  item special_moments.time_capsules%ROWTYPE; manifest jsonb; snap jsonb; new_version bigint;
  recipients jsonb; legacy_recipient uuid; recipient_count integer; item_count integer;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL OR p_confirmed IS DISTINCT FROM true
    OR p_revision IS NULL OR p_plan IS NULL THEN
    RAISE EXCEPTION 'capsule seal denied' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_capsule,p_revision,true)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.seal.full' OR prior.request_hash<>fingerprint
      OR NOT EXISTS (SELECT FROM special_moments.time_capsules c
        JOIN account_platform.resources res ON res.id=c.id AND res.deleted_at IS NULL
        WHERE c.id=p_capsule AND c.owner_id=actor AND c.state='sealed' AND c.revoked_at IS NULL
          AND c.cancelled_at IS NULL AND app_internal.m08_capsule_space(c.id) IS NOT NULL) THEN
      RAISE EXCEPTION 'capsule command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO item FROM special_moments.time_capsules WHERE id=p_capsule FOR UPDATE;
  IF NOT FOUND OR item.owner_id<>actor OR item.state NOT IN ('draft','ready')
    OR NOT app_internal.m08_capsule_writable(p_session,p_capsule)
    OR app_internal.m08_reveal_policy(item.space_id)<>'Allowed' THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  IF item.version<>p_revision THEN RAISE EXCEPTION 'stale' USING ERRCODE='40001'; END IF;
  IF item.unlock_at IS NULL OR NOT isfinite(item.unlock_at) OR item.unlock_at<=app_internal.m08_now()
    OR NOT EXISTS (SELECT FROM pg_catalog.pg_timezone_names WHERE name=item.timezone)
    OR (item.anniversary_id IS NOT NULL AND NOT app_internal.can_read_resource(p_session,item.anniversary_id)) THEN
    RAISE EXCEPTION 'invalid seal' USING ERRCODE='22023';
  END IF;
  PERFORM FROM account_platform.resources WHERE id IN (
    SELECT media_resource_id FROM special_moments.time_capsule_items WHERE capsule_id=p_capsule
  ) ORDER BY id FOR SHARE;
  PERFORM FROM account_platform.resource_grants WHERE resource_id IN (
    SELECT media_resource_id FROM special_moments.time_capsule_items WHERE capsule_id=p_capsule
  ) ORDER BY id FOR SHARE;
  IF p_plan IS DISTINCT FROM app_internal.m08_capsule_plan(p_session,p_capsule,p_revision) THEN
    RAISE EXCEPTION 'media changed' USING ERRCODE='40001';
  END IF;
  IF EXISTS (SELECT FROM special_moments.time_capsule_recipients rr
      WHERE rr.capsule_id=p_capsule AND NOT EXISTS (
        SELECT FROM account_platform.couple_memberships cm WHERE cm.space_id=item.space_id
          AND cm.account_id=rr.recipient_id)) THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  SELECT count(*) INTO recipient_count FROM special_moments.time_capsule_recipients WHERE capsule_id=p_capsule;
  IF recipient_count<1 THEN RAISE EXCEPTION 'capsule needs recipient' USING ERRCODE='22023'; END IF;
  SELECT count(*) INTO item_count FROM special_moments.time_capsule_items WHERE capsule_id=p_capsule;
  IF item_count<1 THEN RAISE EXCEPTION 'capsule needs item' USING ERRCODE='22023'; END IF;
  IF NOT EXISTS(SELECT 1 FROM special_moments.time_capsule_confirmations
    WHERE capsule_id=p_capsule AND collaborator_id=actor AND revision=item.version) THEN
    RAISE EXCEPTION 'capsule confirmation required' USING ERRCODE='42501';
  END IF;
  IF EXISTS(SELECT 1 FROM special_moments.time_capsule_collaborators tc
    WHERE tc.capsule_id=p_capsule AND NOT EXISTS(
      SELECT 1 FROM special_moments.time_capsule_confirmations cf
      WHERE cf.capsule_id=p_capsule AND cf.collaborator_id=tc.collaborator_id AND cf.revision=item.version)) THEN
    RAISE EXCEPTION 'capsule collaborator confirmation required' USING ERRCODE='42501';
  END IF;
  SELECT jsonb_agg(jsonb_build_object('position',i.position,'kind',i.kind,'text',i.text_content,
      'media_resource_id',i.media_resource_id,'link_url',i.link_url) ORDER BY i.position)
    INTO manifest FROM special_moments.time_capsule_items i WHERE i.capsule_id=p_capsule;
  SELECT jsonb_agg(jsonb_build_object('recipient_id',r.recipient_id) ORDER BY r.recipient_id)
    INTO recipients FROM special_moments.time_capsule_recipients r WHERE r.capsule_id=p_capsule;
  SELECT r.recipient_id INTO legacy_recipient FROM special_moments.time_capsule_recipients r
    WHERE r.capsule_id=p_capsule AND r.recipient_id<>item.owner_id ORDER BY r.recipient_id LIMIT 1;
  snap:=jsonb_build_object('schema','m08.capsule.v1','id',p_capsule,'title',item.title,
    'unlock_at',item.unlock_at,'timezone',item.timezone,'reveal_mode',item.reveal_mode,
    'media',p_plan,'items',coalesce(manifest,'[]'::jsonb),'recipients',coalesce(recipients,'[]'::jsonb));
  UPDATE special_moments.time_capsules
    SET state='sealed',sealed_at=clock_timestamp(),recipient_id=legacy_recipient,
        updated_at=clock_timestamp()
    WHERE id=p_capsule RETURNING version INTO new_version;
  INSERT INTO special_moments.time_capsule_snapshots(capsule_id,sealed_version,original_unlock_at,manifest,snapshot)
    VALUES(p_capsule,new_version,item.unlock_at,coalesce(manifest,'[]'::jsonb),snap);
  UPDATE account_platform.resources SET version=version+1 WHERE id=p_capsule;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','capsule.seal.full',fingerprint,p_capsule);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M08','capsule.seal.full',p_capsule);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M08',p_capsule,new_version,'capsule.sealed');
  RETURN p_capsule;
END $$;

-- Legacy text-only callers cannot submit an unverified media plan.
CREATE OR REPLACE FUNCTION app_internal.seal_time_capsule(p_session text,p_command uuid,p_capsule uuid,p_confirmed boolean)
RETURNS uuid LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT app_internal.m08_seal_verified(p_session,p_command,p_capsule,p_confirmed,
    (SELECT CASE WHEN state='sealed' THEN version-1 ELSE version END
       FROM special_moments.time_capsules WHERE id=p_capsule),'[]'::jsonb)
$$;

CREATE FUNCTION app_internal.m08_open_asset(p_session text,p_capsule uuid,p_position integer)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT pin FROM app_internal.available_time_capsules(p_session,p_capsule) eligible
    JOIN special_moments.time_capsule_snapshots s ON s.capsule_id=eligible.id
    CROSS JOIN LATERAL jsonb_array_elements(s.snapshot->'media') pin
  WHERE eligible.opened AND (pin->>'position')::integer=p_position
    AND pin-'position'=app_internal.m08_media_source(p_session,(pin->>'media')::uuid,pin->>'kind')
$$;

-- Redact original IDs and return only positions. Asset requests have a
-- second check after I/O. Pre-existing snapshots without pins fail closed.
ALTER FUNCTION app_internal.act_on_time_capsule(text,uuid,text) RENAME TO m08_capsule_action_locked;
REVOKE ALL ON FUNCTION app_internal.m08_capsule_action_locked(text,uuid,text) FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS(SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.m08_capsule_action_locked(text,uuid,text) FROM ourspace_runtime;
  END IF;
END $$;

CREATE FUNCTION app_internal.act_on_time_capsule(p_session_hash text,p_id uuid,p_action text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE result jsonb; visible jsonb;
BEGIN
  result:=app_internal.m08_capsule_action_locked(p_session_hash,p_id,p_action);
  IF result IS NULL OR p_action<>'open' OR NOT (result ? 'items') THEN RETURN result; END IF;
  SELECT jsonb_agg(CASE WHEN it->>'kind' IN ('photo','video') THEN
    jsonb_build_object('position',it->'position','kind',CASE
      WHEN app_internal.m08_open_asset(p_session_hash,p_id,(it->>'position')::int) IS NOT NULL
      THEN it->>'kind' ELSE 'unavailable' END)
    ELSE it-'media_resource_id' END ORDER BY (it->>'position')::int)
    INTO visible FROM jsonb_array_elements(result->'items') it;
  RETURN jsonb_set(result,'{items}',visible);
END $$;

REVOKE ALL ON FUNCTION app_internal.act_on_time_capsule(text,uuid,text),
  app_internal.m08_media_source(text,uuid,text),app_internal.m08_capsule_plan(text,uuid,bigint),
  app_internal.m08_seal_verified(text,uuid,uuid,boolean,bigint,jsonb),
  app_internal.m08_open_asset(text,uuid,integer) FROM PUBLIC;
