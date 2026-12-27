-- M08 Stage 11: 30-day Trash, private/shared export sanitization, and
-- idempotent backup/restore of standard M08 records without resurrecting
-- grants, sealed capsules or surprise secrets.

CREATE FUNCTION app_internal.m08_trash_resource(p_session text,p_command uuid,p_resource uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  res account_platform.resources%ROWTYPE; title_value text; trash_id uuid; letter_state text; capsule_state text;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_resource IS NULL THEN
    RAISE EXCEPTION 'invalid trash command' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_resource)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'trash.item.create' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'trash command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO res FROM account_platform.resources WHERE id=p_resource AND module='M08'
    AND owner_id=actor AND deleted_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'trash denied' USING ERRCODE='42501'; END IF;
  IF res.kind='letter' THEN
    SELECT state INTO letter_state FROM special_moments.love_letters WHERE id=p_resource;
    IF letter_state='delivered' THEN RAISE EXCEPTION 'delivered letter retained' USING ERRCODE='23514'; END IF;
    SELECT title INTO title_value FROM special_moments.love_letters WHERE id=p_resource;
  ELSIF res.kind='time_capsule' THEN
    SELECT state INTO capsule_state FROM special_moments.time_capsules WHERE id=p_resource;
    IF capsule_state='sealed' THEN RAISE EXCEPTION 'sealed capsule retained' USING ERRCODE='23514'; END IF;
    SELECT title INTO title_value FROM special_moments.time_capsules WHERE id=p_resource;
  ELSIF res.kind='moment' THEN
    SELECT title INTO title_value FROM special_moments.moments WHERE id=p_resource;
  ELSIF res.kind='collection' THEN
    SELECT title INTO title_value FROM special_moments.collections WHERE id=p_resource;
  ELSIF res.kind='milestone' THEN
    SELECT title INTO title_value FROM special_moments.milestones WHERE id=p_resource;
  ELSIF res.kind='surprise' THEN
    SELECT title INTO title_value FROM special_moments.secret_surprises WHERE id=p_resource;
  ELSE
    RAISE EXCEPTION 'trash kind unsupported' USING ERRCODE='22023';
  END IF;
  IF title_value IS NULL OR length(btrim(title_value))=0 THEN title_value:='M08'; END IF;
  INSERT INTO account_platform.trashed_items(owner_id,space_id,source_module,source_type,source_id,title_key,expires_at)
    VALUES(actor,NULL,'M08',res.kind,p_resource,left(btrim(title_value),200),
      clock_timestamp()+interval '30 days') RETURNING id INTO trash_id;
  UPDATE account_platform.resources SET deleted_at=clock_timestamp(),version=version+1 WHERE id=p_resource;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','trash.item.create',fingerprint,trash_id);
  PERFORM app_internal.m08_audit(actor,p_command,'trash.item.create',p_resource);
  RETURN trash_id;
END $$;

CREATE FUNCTION app_internal.m08_list_trash(p_session text)
RETURNS TABLE(id uuid,source_type text,source_id uuid,title_key text,trashed_at timestamptz,expires_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT t.id,t.source_type,t.source_id,t.title_key,t.trashed_at,t.expires_at
  FROM account_platform.trashed_items t
  WHERE t.owner_id=app_internal.session_actor(p_session) AND t.source_module='M08'
    AND t.state='trashed' AND t.expires_at>clock_timestamp()
  ORDER BY t.trashed_at DESC,t.id DESC
$$;

CREATE FUNCTION app_internal.m08_restore_trash(p_session text,p_command uuid,p_trash uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; t account_platform.trashed_items%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_trash IS NULL THEN
    RAISE EXCEPTION 'invalid restore' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_trash)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'trash.item.restore' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'trash command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO t FROM account_platform.trashed_items WHERE id=p_trash AND owner_id=actor AND source_module='M08'
    AND state='trashed' AND expires_at>clock_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'trash item unavailable' USING ERRCODE='23505'; END IF;
  UPDATE account_platform.trashed_items SET state='restored' WHERE id=p_trash;
  UPDATE account_platform.resources SET deleted_at=NULL,version=version+1
    WHERE id=t.source_id AND owner_id=actor;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','trash.item.restore',fingerprint,p_trash);
  PERFORM app_internal.m08_audit(actor,p_command,'trash.item.restore',t.source_id);
  RETURN p_trash;
END $$;

CREATE FUNCTION app_internal.m08_purge_trash(p_session text,p_command uuid,p_trash uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; t account_platform.trashed_items%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_trash IS NULL THEN
    RAISE EXCEPTION 'invalid purge' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_trash)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'trash.item.purge' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'trash command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO t FROM account_platform.trashed_items WHERE id=p_trash AND owner_id=actor AND source_module='M08'
    AND state IN ('trashed','restored') FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'trash item unavailable' USING ERRCODE='23505'; END IF;
  UPDATE account_platform.trashed_items SET state='purged' WHERE id=p_trash;
  UPDATE account_platform.resources SET deleted_at=coalesce(deleted_at,clock_timestamp()) WHERE id=t.source_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','trash.item.purge',fingerprint,p_trash);
  PERFORM app_internal.m08_audit(actor,p_command,'trash.item.purge',t.source_id);
  RETURN p_trash;
END $$;

-- Export only what the requester can currently read. Surprise secrets and all
-- Capsule contents are excluded; unopened/receipt-less items never leak.
CREATE FUNCTION app_internal.m08_export_create(p_session text,p_command uuid,p_scope text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  job_id uuid:=gen_random_uuid(); payload jsonb;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_scope NOT IN ('personal','shared') THEN
    RAISE EXCEPTION 'invalid export' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_scope)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'export.create' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'export command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT jsonb_build_object('schema','m08.export.v1','scope',p_scope,'exported_at',clock_timestamp(),
    'moments',coalesce((SELECT jsonb_agg(jsonb_build_object('id',m.id,'title',m.title,'body',m.body,
        'occurred_on',m.occurred_on,'state',m.state,'owner',m.owner_id) ORDER BY m.occurred_on,m.id)
      FROM special_moments.moments m JOIN account_platform.resources r ON r.id=m.id AND r.deleted_at IS NULL
      WHERE (m.owner_id=actor OR app_internal.can_read_resource(p_session,m.id))
        AND ((p_scope='shared' AND m.space_id IS NOT NULL)
          OR (p_scope='personal' AND m.owner_id=actor))),'[]'::jsonb),
    'collections',coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.id,'title',c.title,
        'description',c.description,'owner',c.owner_id) ORDER BY c.created_at,c.id)
      FROM special_moments.collections c JOIN account_platform.resources r ON r.id=c.id AND r.deleted_at IS NULL
      WHERE (c.owner_id=actor OR app_internal.can_read_resource(p_session,c.id))
        AND ((p_scope='shared' AND c.space_id IS NOT NULL)
          OR (p_scope='personal' AND c.owner_id=actor))),'[]'::jsonb),
    'milestones',coalesce((SELECT jsonb_agg(jsonb_build_object('id',m.id,'title',m.title,
        'description',m.description,'occurred_on',m.occurred_on,'anniversary_id',m.anniversary_id,
        'state',m.state) ORDER BY m.created_at,m.id)
      FROM special_moments.milestones m JOIN account_platform.resources r ON r.id=m.id AND r.deleted_at IS NULL
      WHERE (m.owner_id=actor OR app_internal.can_read_resource(p_session,m.id))
        AND ((p_scope='shared' AND m.space_id IS NOT NULL)
          OR (p_scope='personal' AND m.owner_id=actor))),'[]'::jsonb),
    'letters',coalesce((SELECT jsonb_agg(jsonb_build_object('id',l.id,'title',l.title,'body',
        CASE WHEN l.author_id=actor THEN (SELECT rr.body FROM special_moments.letter_revisions rr
          WHERE rr.letter_id=l.id ORDER BY rr.revision DESC LIMIT 1)
          ELSE (SELECT rr.body FROM special_moments.letter_revisions rr
            WHERE rr.letter_id=l.id AND rr.revision=l.delivered_revision) END,
        'state',l.state,'delivered_at',l.delivered_at) ORDER BY l.created_at,l.id)
      FROM special_moments.love_letters l JOIN account_platform.resources r ON r.id=l.id AND r.deleted_at IS NULL
      WHERE l.author_id=actor OR (l.recipient_id=actor AND l.state='delivered'
        AND app_internal.can_read_resource(p_session,l.id))),'[]'::jsonb),
    'excluded',jsonb_build_array('sealed_or_unopened_capsules','secret_surprises','partner_private_data'))
    INTO payload;
  INSERT INTO account_platform.export_jobs(id,account_id,scope,status,result_ref,completed_at)
    VALUES(job_id,actor,p_scope,'completed',job_id::text,clock_timestamp());
  INSERT INTO special_moments.export_requests(job_id,account_id,scope,payload)
    VALUES(job_id,actor,p_scope,payload);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','export.create',fingerprint,job_id);
  PERFORM app_internal.m08_audit(actor,p_command,'export.create',job_id);
  RETURN job_id;
END $$;

CREATE FUNCTION app_internal.m08_list_exports(p_session text)
RETURNS TABLE(id uuid,scope text,created_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT e.job_id,e.scope,e.created_at FROM special_moments.export_requests e
  WHERE e.account_id=app_internal.session_actor(p_session)
  ORDER BY e.created_at DESC,e.job_id DESC
$$;

CREATE FUNCTION app_internal.m08_read_export(p_session text,p_job uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT e.payload FROM special_moments.export_requests e
  WHERE e.job_id=p_job AND e.account_id=app_internal.session_actor(p_session)
$$;

CREATE FUNCTION app_internal.m08_backup_create(p_session text,p_command uuid,p_scope text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  snapshot_id uuid:=gen_random_uuid(); payload jsonb;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_scope NOT IN ('personal','shared') THEN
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
  SELECT jsonb_build_object('schema','m08.backup.v1','scope',p_scope,
    'moments',coalesce((SELECT jsonb_agg(jsonb_build_object('id',m.id,'title',m.title,'body',m.body,
        'occurred_on',m.occurred_on,'occurred_time',m.occurred_time,'timezone',m.timezone,
        'state',m.state,'space_id',m.space_id,'version',m.version,
        'created_at',m.created_at,'updated_at',m.updated_at) ORDER BY m.id)
      FROM special_moments.moments m WHERE m.owner_id=actor),'[]'::jsonb),
    'collections',coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.id,'title',c.title,
        'description',c.description,'space_id',c.space_id,
        'created_at',c.created_at,'updated_at',c.updated_at) ORDER BY c.id)
      FROM special_moments.collections c WHERE c.owner_id=actor),'[]'::jsonb),
    'collection_memberships',coalesce((SELECT jsonb_agg(jsonb_build_object('collection_id',cm.collection_id,
        'moment_id',cm.moment_id,'created_at',cm.created_at) ORDER BY cm.collection_id,cm.moment_id)
      FROM special_moments.collection_memberships cm
      JOIN special_moments.collections c ON c.id=cm.collection_id AND c.owner_id=actor
      JOIN special_moments.moments m ON m.id=cm.moment_id AND m.owner_id=actor),'[]'::jsonb),
    'milestones',coalesce((SELECT jsonb_agg(jsonb_build_object('id',m.id,'title',m.title,
        'description',m.description,'occurred_on',m.occurred_on,'anniversary_id',m.anniversary_id,
        'state',m.state,'space_id',m.space_id,'version',m.version,
        'created_at',m.created_at,'updated_at',m.updated_at) ORDER BY m.id)
      FROM special_moments.milestones m WHERE m.owner_id=actor),'[]'::jsonb))
    INTO payload;
  INSERT INTO special_moments.backup_snapshots(id,account_id,scope,payload)
    VALUES(snapshot_id,actor,p_scope,payload);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','backup.create',fingerprint,snapshot_id);
  PERFORM app_internal.m08_audit(actor,p_command,'backup.create',snapshot_id);
  RETURN snapshot_id;
END $$;

CREATE FUNCTION app_internal.m08_list_backups(p_session text)
RETURNS TABLE(id uuid,scope text,created_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT b.id,b.scope,b.created_at FROM special_moments.backup_snapshots b
  WHERE b.account_id=app_internal.session_actor(p_session)
  ORDER BY b.created_at DESC,b.id DESC
$$;

CREATE FUNCTION app_internal.m08_restore_backup(p_session text,p_command uuid,p_snapshot uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  snap special_moments.backup_snapshots%ROWTYPE; m record; c record; mi record; restored_moments integer:=0;
  restored_collections integer:=0; restored_milestones integer:=0;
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
  FOR m IN SELECT * FROM jsonb_to_recordset(snap.payload->'moments') AS x(
      id uuid,title text,body text,occurred_on date,occurred_time time,timezone text,state text,
      space_id uuid,version bigint,created_at timestamptz,updated_at timestamptz) LOOP
    IF NOT EXISTS(SELECT 1 FROM account_platform.resources WHERE id=m.id AND owner_id=actor) THEN
      INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
        VALUES(m.id,'M08','moment',actor,'standard') ON CONFLICT DO NOTHING;
    ELSIF EXISTS(SELECT 1 FROM account_platform.resources WHERE id=m.id AND owner_id<>actor) THEN
      RAISE EXCEPTION 'restore owner conflict' USING ERRCODE='42501';
    END IF;
    UPDATE account_platform.resources SET deleted_at=NULL WHERE id=m.id AND owner_id=actor;
    INSERT INTO special_moments.moments(id,owner_id,space_id,title,body,occurred_on,occurred_time,
      timezone,state,version,created_at,updated_at,archived_at)
      VALUES(m.id,actor,m.space_id,m.title,coalesce(m.body,''),m.occurred_on,m.occurred_time,m.timezone,
        coalesce(m.state,'published'),coalesce(m.version,1),coalesce(m.created_at,clock_timestamp()),
        coalesce(m.updated_at,clock_timestamp()),
        CASE WHEN m.state='archived' THEN coalesce(m.updated_at,clock_timestamp()) END)
      ON CONFLICT (id) DO NOTHING;
    restored_moments:=restored_moments+1;
  END LOOP;
  FOR c IN SELECT * FROM jsonb_to_recordset(snap.payload->'collections') AS x(
      id uuid,title text,description text,space_id uuid,created_at timestamptz,updated_at timestamptz) LOOP
    IF NOT EXISTS(SELECT 1 FROM account_platform.resources WHERE id=c.id AND owner_id=actor) THEN
      INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
        VALUES(c.id,'M08','collection',actor,'standard') ON CONFLICT DO NOTHING;
    ELSIF EXISTS(SELECT 1 FROM account_platform.resources WHERE id=c.id AND owner_id<>actor) THEN
      RAISE EXCEPTION 'restore owner conflict' USING ERRCODE='42501';
    END IF;
    UPDATE account_platform.resources SET deleted_at=NULL WHERE id=c.id AND owner_id=actor;
    INSERT INTO special_moments.collections(id,owner_id,space_id,title,description,created_at,updated_at)
      VALUES(c.id,actor,c.space_id,c.title,coalesce(c.description,''),
        coalesce(c.created_at,clock_timestamp()),coalesce(c.updated_at,clock_timestamp()))
      ON CONFLICT (id) DO NOTHING;
    restored_collections:=restored_collections+1;
  END LOOP;
  FOR mi IN SELECT * FROM jsonb_to_recordset(snap.payload->'collection_memberships') AS x(
      collection_id uuid,moment_id uuid,created_at timestamptz) LOOP
    INSERT INTO special_moments.collection_memberships(collection_id,moment_id,added_by,created_at)
      SELECT mi.collection_id,mi.moment_id,actor,coalesce(mi.created_at,clock_timestamp())
      WHERE EXISTS(SELECT 1 FROM special_moments.collections c WHERE c.id=mi.collection_id AND c.owner_id=actor)
        AND EXISTS(SELECT 1 FROM special_moments.moments m WHERE m.id=mi.moment_id AND m.owner_id=actor)
      ON CONFLICT DO NOTHING;
  END LOOP;
  FOR c IN SELECT * FROM jsonb_to_recordset(snap.payload->'milestones') AS x(
      id uuid,title text,description text,occurred_on date,anniversary_id uuid,state text,
      space_id uuid,version bigint,created_at timestamptz,updated_at timestamptz) LOOP
    IF NOT EXISTS(SELECT 1 FROM account_platform.resources WHERE id=c.id AND owner_id=actor) THEN
      INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
        VALUES(c.id,'M08','milestone',actor,'standard') ON CONFLICT DO NOTHING;
    ELSIF EXISTS(SELECT 1 FROM account_platform.resources WHERE id=c.id AND owner_id<>actor) THEN
      RAISE EXCEPTION 'restore owner conflict' USING ERRCODE='42501';
    END IF;
    UPDATE account_platform.resources SET deleted_at=NULL WHERE id=c.id AND owner_id=actor;
    INSERT INTO special_moments.milestones(id,owner_id,space_id,title,description,occurred_on,
      anniversary_id,state,version,created_at,updated_at,archived_at)
      VALUES(c.id,actor,c.space_id,c.title,coalesce(c.description,''),c.occurred_on,
        c.anniversary_id,coalesce(c.state,'published'),coalesce(c.version,1),
        coalesce(c.created_at,clock_timestamp()),coalesce(c.updated_at,clock_timestamp()),
        CASE WHEN c.state='archived' THEN coalesce(c.updated_at,clock_timestamp()) END)
      ON CONFLICT (id) DO NOTHING;
    restored_milestones:=restored_milestones+1;
  END LOOP;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','backup.restore',fingerprint,p_snapshot);
  PERFORM app_internal.m08_audit(actor,p_command,'backup.restore',p_snapshot);
  RETURN jsonb_build_object('snapshot_id',p_snapshot,'already_applied',false,
    'moments',restored_moments,'collections',restored_collections,'milestones',restored_milestones);
END $$;

REVOKE ALL ON FUNCTION app_internal.m08_trash_resource(text,uuid,uuid),app_internal.m08_list_trash(text),
  app_internal.m08_restore_trash(text,uuid,uuid),app_internal.m08_purge_trash(text,uuid,uuid),
  app_internal.m08_export_create(text,uuid,text),app_internal.m08_list_exports(text),
  app_internal.m08_read_export(text,uuid),app_internal.m08_backup_create(text,uuid,text),
  app_internal.m08_list_backups(text),app_internal.m08_restore_backup(text,uuid,uuid) FROM PUBLIC;
