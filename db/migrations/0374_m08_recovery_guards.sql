-- OP-01: a purge is never authorized by an old/restored Trash entry.
CREATE OR REPLACE FUNCTION app_internal.m08_purge_trash(p_session text,p_command uuid,p_trash uuid)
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
    AND state='trashed' AND expires_at<=clock_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'trash item unavailable' USING ERRCODE='23505'; END IF;
  UPDATE account_platform.trashed_items SET state='purged' WHERE id=p_trash;
  UPDATE account_platform.resources SET deleted_at=coalesce(deleted_at,clock_timestamp()) WHERE id=t.source_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','trash.item.purge',fingerprint,p_trash);
  PERFORM app_internal.m08_audit(actor,p_command,'trash.item.purge',t.source_id);
  RETURN p_trash;
END $$;

-- A live restore may recover an owner's still-restorable items. It must
-- never recreate a purged resource, replay a grant, replace newer content,
-- reconstruct removed memberships, or rewind a recipient's opening.
CREATE OR REPLACE FUNCTION app_internal.m08_restore_backup(p_session text,p_command uuid,p_snapshot uuid)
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
  FOR mi IN
    SELECT t.id,t.source_type FROM account_platform.trashed_items t
      JOIN account_platform.resources res ON res.id=t.source_id AND res.owner_id=actor
        AND res.deleted_at IS NOT NULL AND res.module='M08' AND res.kind=t.source_type
    WHERE t.source_module='M08' AND t.owner_id=actor AND t.state='trashed'
      AND t.expires_at>clock_timestamp()
      AND EXISTS (
        SELECT FROM jsonb_array_elements(CASE t.source_type
          WHEN 'moment' THEN snap.payload->'moments'
          WHEN 'collection' THEN snap.payload->'collections'
          WHEN 'milestone' THEN snap.payload->'milestones'
          ELSE '[]'::jsonb END) obj WHERE (obj->>'id')::uuid=t.source_id
      )
    ORDER BY t.id FOR UPDATE OF t
  LOOP
    PERFORM app_internal.m08_restore_trash(p_session,gen_random_uuid(),mi.id);
    restored_moments:=restored_moments+(mi.source_type='moment')::int;
    restored_collections:=restored_collections+(mi.source_type='collection')::int;
    restored_milestones:=restored_milestones+(mi.source_type='milestone')::int;
  END LOOP;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','backup.restore',fingerprint,p_snapshot);
  PERFORM app_internal.m08_audit(actor,p_command,'backup.restore',p_snapshot);
  RETURN jsonb_build_object('snapshot_id',p_snapshot,'already_applied',false,
    'moments',restored_moments,'collections',restored_collections,'milestones',restored_milestones);
END $$;

-- Check every resource again at handoff. A stale export is rejected as
-- a whole, so a link to an old job cannot be used to infer the removed row.
CREATE OR REPLACE FUNCTION app_internal.m08_read_export(p_session text,p_job uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT e.payload FROM special_moments.export_requests e
  JOIN account_platform.export_jobs j ON j.id=e.job_id AND j.account_id=e.account_id
    AND j.status='completed'
  WHERE e.job_id=p_job AND e.account_id=app_internal.session_actor(p_session)
    AND (e.scope='personal' OR EXISTS(SELECT FROM app_internal.m08_partner(e.account_id)))
    AND NOT EXISTS (
      SELECT FROM jsonb_array_elements((e.payload->'moments')||(e.payload->'collections')||
        (e.payload->'milestones')||(e.payload->'letters')) obj
      WHERE app_internal.can_read_resource(p_session,(obj->>'id')::uuid) IS NOT TRUE
        OR (obj->>'anniversary_id' IS NOT NULL AND
          app_internal.can_read_resource(p_session,(obj->>'anniversary_id')::uuid) IS NOT TRUE)
        OR (e.scope='shared' AND NOT EXISTS (
          SELECT FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
            WHERE g.resource_id=(obj->>'id')::uuid AND g.revoked_at IS NULL
            AND app_internal.m08_reveal_policy(g.space_id)='Allowed'
            AND e.account_id IN (g.grantee_id,g.granted_by)))
    )
$$;

CREATE OR REPLACE FUNCTION app_internal.m08_export_create(p_session text,p_command uuid,p_scope text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  job_id uuid:=gen_random_uuid(); payload jsonb;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_scope NOT IN ('personal','shared') THEN
    RAISE EXCEPTION 'invalid export' USING ERRCODE='22023';
  END IF;
  IF p_scope='shared' AND NOT EXISTS(SELECT FROM app_internal.m08_partner(actor)) THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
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
        AND ((p_scope='shared' AND m.state='published'
          AND app_internal.m08_reveal_policy(m.space_id)='Allowed'
          AND EXISTS(SELECT FROM account_platform.resource_grants g
            WHERE g.resource_id=m.id AND g.space_id=m.space_id AND g.revoked_at IS NULL))
          OR (p_scope='personal' AND m.owner_id=actor))),'[]'::jsonb),
    'collections',coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.id,'title',c.title,
        'description',c.description,'owner',c.owner_id) ORDER BY c.created_at,c.id)
      FROM special_moments.collections c JOIN account_platform.resources r ON r.id=c.id AND r.deleted_at IS NULL
      WHERE (c.owner_id=actor OR app_internal.can_read_resource(p_session,c.id))
        AND ((p_scope='shared' AND app_internal.m08_reveal_policy(c.space_id)='Allowed'
          AND EXISTS(SELECT FROM account_platform.resource_grants g
            WHERE g.resource_id=c.id AND g.space_id=c.space_id AND g.revoked_at IS NULL))
          OR (p_scope='personal' AND c.owner_id=actor))),'[]'::jsonb),
    'milestones',coalesce((SELECT jsonb_agg(jsonb_build_object('id',m.id,'title',m.title,
        'description',m.description,'occurred_on',m.occurred_on,'anniversary_id',
          CASE WHEN app_internal.can_read_resource(p_session,m.anniversary_id) THEN m.anniversary_id END,
        'state',m.state) ORDER BY m.created_at,m.id)
      FROM special_moments.milestones m JOIN account_platform.resources r ON r.id=m.id AND r.deleted_at IS NULL
      WHERE (m.owner_id=actor OR app_internal.can_read_resource(p_session,m.id))
        AND ((p_scope='shared' AND m.state='published'
          AND app_internal.m08_reveal_policy(m.space_id)='Allowed'
          AND EXISTS(SELECT FROM account_platform.resource_grants g
            WHERE g.resource_id=m.id AND g.space_id=m.space_id AND g.revoked_at IS NULL))
          OR (p_scope='personal' AND m.owner_id=actor))),'[]'::jsonb),
    'letters',coalesce((SELECT jsonb_agg(jsonb_build_object('id',l.id,'title',l.title,'body',
        CASE WHEN l.author_id=actor THEN (SELECT rr.body FROM special_moments.letter_revisions rr
          WHERE rr.letter_id=l.id ORDER BY rr.revision DESC LIMIT 1)
          ELSE (SELECT rr.body FROM special_moments.letter_revisions rr
            WHERE rr.letter_id=l.id AND rr.revision=l.delivered_revision) END,
        'state',l.state,'delivered_at',l.delivered_at) ORDER BY l.created_at,l.id)
      FROM special_moments.love_letters l JOIN account_platform.resources r ON r.id=l.id AND r.deleted_at IS NULL
      WHERE (p_scope='personal' AND l.author_id=actor)
         OR (p_scope='shared' AND actor IN (l.author_id,l.recipient_id) AND l.state='delivered'
           AND app_internal.m08_reveal_policy(l.space_id)='Allowed'
           AND app_internal.can_read_resource(p_session,l.id)
           AND EXISTS(SELECT FROM account_platform.resource_grants g WHERE g.resource_id=l.id
             AND g.grantee_id=l.recipient_id AND g.space_id=l.space_id AND g.revoked_at IS NULL))),'[]'::jsonb),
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
