-- Owner recovery points are private indexes into retained objects. They
-- never duplicate bodies, grant access, or replay schedules. A system
-- backup must include the original database AND the private object store.
CREATE OR REPLACE FUNCTION app_internal.m08_backup_create(p_session text,p_command uuid,p_scope text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  snapshot_id uuid:=gen_random_uuid(); payload jsonb;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_scope IS NULL OR p_scope NOT IN ('personal','shared') THEN
    RAISE EXCEPTION 'invalid backup' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_scope)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'backup.create' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'backup command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT jsonb_build_object('schema','m08.backup.v2','scope',p_scope,
    'items',coalesce(jsonb_object_agg(r.id,jsonb_build_object('kind',r.kind) ||
      CASE WHEN s.capsule_id IS NULL THEN '{}'::jsonb ELSE jsonb_build_object(
        'sealed_version',s.sealed_version,'original_unlock_at',s.original_unlock_at,
        'sha256',s.sha256,'cancelled_at',c.cancelled_at,'revoked_at',c.revoked_at,
        'space',app_internal.m08_capsule_space(c.id),
        'recipients',(SELECT jsonb_agg(jsonb_build_object('id',p.recipient_id,
          'opened_at',p.opened_at,'archived_at',p.archived_at) ORDER BY p.recipient_id)
          FROM special_moments.time_capsule_recipients p WHERE p.capsule_id=r.id)
      ) END),'{}'::jsonb))
  INTO payload
  FROM account_platform.resources r
  LEFT JOIN special_moments.time_capsules c ON c.id=r.id AND c.owner_id=actor
  LEFT JOIN special_moments.time_capsule_snapshots s ON s.capsule_id=c.id
  WHERE r.owner_id=actor AND r.module='M08' AND r.deleted_at IS NULL
    AND (r.kind IN ('moment','collection','milestone','letter','surprise')
      OR (r.kind='time_capsule' AND (s.capsule_id IS NOT NULL OR c.state IN ('draft','ready'))))
    AND (p_scope='personal' OR EXISTS (
      SELECT FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces sp ON sp.id=g.space_id AND sp.state='active'
      JOIN account_platform.accounts a ON a.id=g.grantee_id AND a.state='active'
      WHERE g.resource_id=r.id AND g.revoked_at IS NULL
    ));
  INSERT INTO special_moments.backup_snapshots(id,account_id,scope,payload)
    VALUES(snapshot_id,actor,p_scope,payload);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','backup.create',fingerprint,snapshot_id);
  PERFORM app_internal.m08_audit(actor,p_command,'backup.create',snapshot_id);
  RETURN snapshot_id;
END $$;

-- A live restore may recover an owner's still-restorable items. It must
-- never recreate a purged resource, replay a grant, replace newer content,
-- reconstruct removed memberships, or rewind a recipient's opening.
CREATE OR REPLACE FUNCTION app_internal.m08_restore_backup(p_session text,p_command uuid,p_snapshot uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  snap special_moments.backup_snapshots%ROWTYPE; mi record; restored_count integer:=0; restored_moments integer:=0;
  restored_collections integer:=0; restored_milestones integer:=0; unavailable integer:=0;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_snapshot IS NULL THEN
    RAISE EXCEPTION 'invalid restore' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_snapshot)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'backup.restore' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'restore command conflict' USING ERRCODE='40001';
    END IF;
    RETURN jsonb_build_object('snapshot_id',p_snapshot,'already_applied',true);
  END IF;
  SELECT * INTO snap FROM special_moments.backup_snapshots b
    WHERE b.id=p_snapshot AND b.account_id=actor FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'backup not found' USING ERRCODE='42501'; END IF;
  -- v1 saved every object regardless of scope. Shared membership at the
  -- time of a v1 backup cannot safely be inferred from current grants.
  IF (snap.payload->>'schema'='m08.backup.v1' AND snap.scope='shared')
      OR coalesce(snap.payload->>'schema','') NOT IN ('m08.backup.v1','m08.backup.v2') THEN
    RAISE EXCEPTION 'unavailable scope' USING ERRCODE='23505';
  END IF;
  FOR mi IN
    SELECT t.id,t.source_type,t.state,t.expires_at,
      snap.payload->'items'->(t.source_id::text) AS entry,t.source_id
    FROM account_platform.trashed_items t
      JOIN account_platform.resources res ON res.id=t.source_id AND res.owner_id=actor
        AND res.deleted_at IS NOT NULL AND res.module='M08' AND res.kind=t.source_type
    WHERE t.source_module='M08' AND t.owner_id=actor AND t.state IN ('trashed','purged')
      AND t.trashed_at>=snap.created_at
      AND (CASE WHEN snap.payload->>'schema'='m08.backup.v2'
        THEN snap.payload->'items'->(t.source_id::text)->>'kind'=t.source_type
        ELSE EXISTS (
          SELECT FROM jsonb_array_elements(CASE t.source_type
            WHEN 'moment' THEN snap.payload->'moments'
            WHEN 'collection' THEN snap.payload->'collections'
            WHEN 'milestone' THEN snap.payload->'milestones'
            ELSE '[]'::jsonb END) obj WHERE (obj->>'id')::uuid=t.source_id
        ) END)
    ORDER BY t.id FOR UPDATE OF t
  LOOP
    IF mi.state='purged' OR mi.expires_at<=clock_timestamp()
      OR (mi.source_type='time_capsule' AND NOT EXISTS (
        SELECT FROM special_moments.time_capsules c
        LEFT JOIN special_moments.time_capsule_snapshots s ON s.capsule_id=c.id
        WHERE c.id=mi.source_id AND c.owner_id=actor AND c.revoked_at IS NULL
          AND ((c.state IN ('draft','ready') AND NOT (mi.entry ? 'sha256'))
            OR (c.state='sealed' AND c.cancelled_at IS NOT NULL
              AND s.sha256=mi.entry->>'sha256'
              AND s.original_unlock_at=(mi.entry->>'original_unlock_at')::timestamptz
              AND s.sealed_version=(mi.entry->>'sealed_version')::bigint))
      )) THEN
      unavailable:=unavailable+1;
      CONTINUE;
    END IF;
    restored_count:=restored_count+1;
    PERFORM app_internal.m08_restore_trash(p_session,gen_random_uuid(),mi.id);
    restored_moments:=restored_moments+(mi.source_type='moment')::int;
    restored_collections:=restored_collections+(mi.source_type='collection')::int;
    restored_milestones:=restored_milestones+(mi.source_type='milestone')::int;
  END LOOP;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','backup.restore',fingerprint,p_snapshot);
  PERFORM app_internal.m08_audit(actor,p_command,'backup.restore',p_snapshot);
  RETURN jsonb_build_object('snapshot_id',p_snapshot,'already_applied',false,
    'total',restored_count,'unavailable',unavailable,
    'moments',restored_moments,'collections',restored_collections,'milestones',restored_milestones);
END $$;
