-- Build the authorized view twice. A job binds only to the rows visible at
-- creation and can never acquire new records from subsequent deliveries.
CREATE FUNCTION app_internal.m08_export_view(p_session text,p_scope text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(p_session);
BEGIN
  IF actor IS NULL OR p_scope IS NULL OR p_scope NOT IN ('personal','shared')
    OR (p_scope='shared' AND NOT EXISTS(SELECT FROM app_internal.m08_partner(actor)))
    THEN RETURN NULL; END IF;
  RETURN jsonb_build_object(
    'moments',coalesce((SELECT jsonb_agg(jsonb_build_object('id',m.id,'title',m.title,'body',m.body,
        'occurred_on',m.occurred_on,'state',m.state,'owner',m.owner_id) ORDER BY m.occurred_on,m.id)
      FROM special_moments.moments m JOIN account_platform.resources r ON r.id=m.id AND r.deleted_at IS NULL
      WHERE (m.owner_id=actor OR app_internal.can_read_resource(p_session,m.id))
        AND ((p_scope='shared' AND m.state='published'
          AND app_internal.m08_reveal_policy(m.space_id)='Allowed'
          AND EXISTS(SELECT FROM account_platform.resource_grants g
            WHERE g.resource_id=m.id AND g.space_id=m.space_id AND g.revoked_at IS NULL
              AND actor IN (g.granted_by,g.grantee_id)
              AND EXISTS (SELECT FROM app_internal.m08_partner(actor) p WHERE p.space_id=g.space_id)))
          OR (p_scope='personal' AND m.owner_id=actor))),'[]'::jsonb),
    'collections',coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.id,'title',c.title,
        'description',c.description,'owner',c.owner_id) ORDER BY c.created_at,c.id)
      FROM special_moments.collections c JOIN account_platform.resources r ON r.id=c.id AND r.deleted_at IS NULL
      WHERE (c.owner_id=actor OR app_internal.can_read_resource(p_session,c.id))
        AND ((p_scope='shared' AND app_internal.m08_reveal_policy(c.space_id)='Allowed'
          AND EXISTS(SELECT FROM account_platform.resource_grants g
            WHERE g.resource_id=c.id AND g.space_id=c.space_id AND g.revoked_at IS NULL
              AND actor IN (g.granted_by,g.grantee_id)
              AND EXISTS (SELECT FROM app_internal.m08_partner(actor) p WHERE p.space_id=g.space_id)))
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
            WHERE g.resource_id=m.id AND g.space_id=m.space_id AND g.revoked_at IS NULL
              AND actor IN (g.granted_by,g.grantee_id)
              AND EXISTS (SELECT FROM app_internal.m08_partner(actor) p WHERE p.space_id=g.space_id)))
          OR (p_scope='personal' AND m.owner_id=actor))),'[]'::jsonb),
    'letters',coalesce((SELECT jsonb_agg(jsonb_build_object('id',l.id,'title',rev.title,
        'body',rev.body,'state',l.state,'delivered_at',l.delivered_at) ORDER BY l.created_at,l.id)
      FROM app_internal.m08_mailbox(p_session) l
      JOIN special_moments.letter_revisions rev ON rev.letter_id=l.id AND rev.revision=l.revision
      WHERE (p_scope='personal' AND l.author_id=actor)
        OR (p_scope='shared' AND l.state='delivered' AND EXISTS (
          SELECT FROM account_platform.resource_grants g JOIN app_internal.m08_partner(actor) pair
            ON pair.space_id=g.space_id
          WHERE g.resource_id=l.id AND g.grantee_id=l.recipient_id AND g.revoked_at IS NULL
            AND app_internal.m08_reveal_policy(g.space_id)='Allowed'))),'[]'::jsonb),
    'capsules',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'id',c.id,'title',c.title,'content',c.content,'unlock_at',c.unlock_at,
        'items',coalesce((SELECT jsonb_agg(CASE i->>'kind'
            WHEN 'text' THEN jsonb_build_object('kind','text','text',i->>'text')
            WHEN 'link' THEN jsonb_build_object('kind','link','link_url',i->>'link_url')
            ELSE jsonb_build_object('kind',i->>'kind') END ORDER BY (i->>'position')::int)
          FROM jsonb_array_elements(s.snapshot->'items') i
          WHERE i->>'kind' IN ('text','link') OR (i->>'kind' IN ('photo','video') AND
            app_internal.m08_open_asset(p_session,c.id,(i->>'position')::int) IS NOT NULL)),'[]'::jsonb)
        ) ORDER BY c.unlock_at,c.id)
      FROM app_internal.available_time_capsules(p_session,NULL) d
      JOIN special_moments.time_capsules c ON c.id=d.id
      LEFT JOIN special_moments.time_capsule_snapshots s ON s.capsule_id=c.id
      WHERE d.opened AND (p_scope='shared' OR c.owner_id=actor)),'[]'::jsonb)
  );
END $$;

CREATE FUNCTION app_internal.m08_export_index(doc jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_object_agg(kind,coalesce((
    SELECT jsonb_object_agg(item->>'id',encode(sha256(convert_to(item::text,'UTF8')),'hex'))
    FROM jsonb_array_elements(doc->kind) item
  ),'{}'::jsonb))
  FROM unnest(ARRAY['moments','collections','milestones','letters','capsules']) kind
$$;

-- The former v1 format cached the entire plaintext export. Bind these jobs
-- to their old selection as well, without retaining a second readable copy.
UPDATE special_moments.export_requests SET payload=app_internal.m08_export_index(payload)
  WHERE payload->>'schema'='m08.export.v1';

CREATE OR REPLACE FUNCTION app_internal.m08_export_create(p_session text,p_command uuid,p_scope text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  job_id uuid:=gen_random_uuid(); payload jsonb;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_scope IS NULL OR p_scope NOT IN ('personal','shared') THEN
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
  payload:=app_internal.m08_export_index(app_internal.m08_export_view(p_session,p_scope));
  IF payload IS NULL THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  INSERT INTO account_platform.export_jobs(id,account_id,scope,status,result_ref,completed_at)
    VALUES(job_id,actor,p_scope,'completed',job_id::text,clock_timestamp());
  INSERT INTO special_moments.export_requests(job_id,account_id,scope,payload)
    VALUES(job_id,actor,p_scope,payload);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','export.create',fingerprint,job_id);
  PERFORM app_internal.m08_audit(actor,p_command,'export.create',job_id);
  RETURN job_id;
END $$;

CREATE OR REPLACE FUNCTION app_internal.m08_read_export(p_session text,p_job uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE job special_moments.export_requests%ROWTYPE; authorized jsonb; document jsonb;
BEGIN
  SELECT e.* INTO job FROM special_moments.export_requests e
    JOIN account_platform.export_jobs j ON j.id=e.job_id AND j.account_id=e.account_id
      AND j.status='completed' AND j.scope=e.scope
    WHERE e.job_id=p_job AND e.account_id=app_internal.session_actor(p_session);
  IF NOT FOUND THEN RETURN NULL; END IF;
  authorized:=app_internal.m08_export_view(p_session,job.scope);
  IF authorized IS NULL THEN RETURN NULL; END IF;
  SELECT jsonb_object_agg(kind,coalesce((
    SELECT jsonb_agg(item ORDER BY pos) FROM jsonb_array_elements(authorized->kind)
      WITH ORDINALITY AS rows(item,pos) WHERE (job.payload->kind) ? (item->>'id')
  ),'[]'::jsonb)) INTO document FROM jsonb_object_keys(authorized) kind;
  IF app_internal.m08_export_index(document) IS DISTINCT FROM job.payload THEN RETURN NULL; END IF;
  RETURN document||jsonb_build_object('schema','m08.export.v2','scope',job.scope,'exported_at',job.created_at,
    'excluded',jsonb_build_array('sealed_or_unopened_capsules','secret_surprises','partner_private_data','media_files'));
END $$;

-- Do not return title, resource ID, command ID, account ID or worker payloads.
CREATE FUNCTION app_internal.m08_personal_history(h text)
RETURNS TABLE(action text,recorded_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT e.action,e.recorded_at FROM app_internal.audit_events e
  WHERE e.module='M08' AND e.actor_id=app_internal.session_actor(h)
    AND e.action IN ('export.create','backup.create','backup.restore','trash.item.create','trash.item.restore',
      'capsule.ask','capsule.keep','capsule.cancel','capsule.open','capsule.archive','capsule.seal.full',
      'letter.schedule','letter.deliver','letter.cancel','letter.open','moment.create','moment.update',
      'moment.share','moment.revoke','moment.perspective','story.attach','story.detach','item.resume')
  ORDER BY e.recorded_at DESC,e.event_id LIMIT 50
$$;
REVOKE ALL ON FUNCTION app_internal.m08_export_view(text,text),app_internal.m08_export_index(jsonb),
  app_internal.m08_personal_history(text) FROM PUBLIC;
