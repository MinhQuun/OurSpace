-- Draft timing is optional. Never assign a fictitious Seal time to a new draft.
ALTER TABLE special_moments.time_capsules
  ALTER COLUMN unlock_at DROP NOT NULL,
  ALTER COLUMN timezone DROP NOT NULL,
  ALTER COLUMN sealed_at DROP NOT NULL,
  ADD CONSTRAINT capsule_timing CHECK (
    (unlock_at IS NULL)=(timezone IS NULL) AND
    (state IN ('draft','ready') OR (sealed_at IS NOT NULL AND unlock_at IS NOT NULL))
  );

CREATE OR REPLACE FUNCTION app_internal.create_capsule_draft(p_session text,p_command uuid,p_id uuid,p_title text,
  p_unlock_at timestamptz,p_timezone text,p_reveal_mode text,p_anniversary uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text;
  pair record; target_space uuid; target_partner uuid;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_title IS NULL
    OR length(btrim(p_title)) NOT BETWEEN 1 AND 160 OR (p_unlock_at IS NULL)<>(p_timezone IS NULL)
    OR (p_unlock_at IS NOT NULL AND (NOT isfinite(p_unlock_at) OR p_unlock_at<=app_internal.m08_now()
      OR NOT EXISTS(SELECT FROM pg_catalog.pg_timezone_names WHERE name=p_timezone)))
    OR p_reveal_mode NOT IN ('secret','countdown')
    OR (p_anniversary IS NOT NULL AND NOT EXISTS(
      SELECT 1 FROM couple_calendar.anniversaries a
      JOIN account_platform.resources r ON r.id=a.id AND r.module='M05' AND r.kind='anniversary'
        AND r.deleted_at IS NULL
      WHERE a.id=p_anniversary AND app_internal.can_read_resource(p_session,a.id))) THEN
    RAISE EXCEPTION 'invalid capsule draft' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,btrim(p_title),
    extract(epoch FROM p_unlock_at),p_timezone,p_reveal_mode,p_anniversary)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.draft.create' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'capsule command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO pair FROM app_internal.m08_partner(actor);
  IF NOT FOUND THEN RAISE EXCEPTION 'capsule space denied' USING ERRCODE='42501'; END IF;
  target_space:=pair.space_id;
  IF app_internal.lock_active_space_write(p_session,target_space) IS DISTINCT FROM actor THEN
    RAISE EXCEPTION 'capsule space denied' USING ERRCODE='42501';
  END IF;
  INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
    VALUES(p_id,'M08','time_capsule',actor,'conditional');
  INSERT INTO special_moments.time_capsules(id,owner_id,recipient_id,space_id,anniversary_id,title,
    content,unlock_at,timezone,reveal_mode,state,sealed_at)
    VALUES(p_id,actor,NULL,target_space,p_anniversary,btrim(p_title),NULL,p_unlock_at,p_timezone,
      p_reveal_mode,'draft',NULL);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','capsule.draft.create',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'capsule.draft.create',p_id);
  RETURN p_id;
END $$;

CREATE OR REPLACE FUNCTION app_internal.update_capsule_draft(p_session text,p_command uuid,p_id uuid,p_title text,
  p_unlock_at timestamptz,p_timezone text,p_reveal_mode text,p_expected_version bigint)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; item special_moments.time_capsules%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_id IS NULL OR p_expected_version IS NULL OR p_expected_version<1
    OR NOT app_internal.m08_capsule_writable(p_session,p_id)
    OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 160
    OR (p_unlock_at IS NULL)<>(p_timezone IS NULL)
    OR (p_unlock_at IS NOT NULL AND (NOT isfinite(p_unlock_at) OR p_unlock_at<=app_internal.m08_now()
      OR NOT EXISTS(SELECT FROM pg_catalog.pg_timezone_names WHERE name=p_timezone)))
    OR p_reveal_mode NOT IN ('secret','countdown') THEN
    RAISE EXCEPTION 'invalid capsule update' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_id,btrim(p_title),
    extract(epoch FROM p_unlock_at),p_timezone,p_reveal_mode,p_expected_version)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.draft.update' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'capsule command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT * INTO item FROM special_moments.time_capsules WHERE id=p_id FOR UPDATE;
  IF NOT FOUND OR item.state NOT IN ('draft','ready') OR item.version<>p_expected_version THEN
    RAISE EXCEPTION 'capsule conflict' USING ERRCODE='40001';
  END IF;
  UPDATE special_moments.time_capsules SET title=btrim(p_title),unlock_at=p_unlock_at,
    timezone=p_timezone,reveal_mode=p_reveal_mode,updated_at=clock_timestamp() WHERE id=p_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','capsule.draft.update',fingerprint,p_id);
  PERFORM app_internal.m08_audit(actor,p_command,'capsule.draft.update',p_id);
  RETURN p_id;
END $$;

-- Lock before checking revision. Old child RPCs are private and still verify the
-- exact command fingerprint for response-loss retries.
CREATE FUNCTION app_internal.m08_change_capsule(h text,cmd uuid,target uuid,revision bigint,op text,data jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE c special_moments.time_capsules%ROWTYPE; actor uuid:=app_internal.session_actor(h);
BEGIN
  IF actor IS NULL OR cmd IS NULL OR revision IS NULL OR revision<1 THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||cmd::text,0));
  SELECT * INTO c FROM special_moments.time_capsules WHERE id=target FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.m08_capsule_writable(h,target) THEN
    RAISE EXCEPTION 'draft unavailable' USING ERRCODE='42501';
  END IF;
  IF c.version<>revision AND NOT EXISTS (
    SELECT FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd AND result_ref=target
  ) THEN RAISE EXCEPTION 'stale draft' USING ERRCODE='40001'; END IF;
  CASE op
    WHEN 'item' THEN
      IF data->>'kind' IN ('photo','video') AND
        app_internal.m08_media_source(h,(data->>'mediaResourceId')::uuid,data->>'kind') IS NULL THEN
        RAISE EXCEPTION 'source unavailable' USING ERRCODE='42501';
      END IF;
      RETURN app_internal.set_capsule_item(h,cmd,target,(data->>'position')::int,data->>'kind',
        data->>'text',(data->>'mediaResourceId')::uuid,data->>'linkUrl');
    WHEN 'removeItem' THEN
      RETURN app_internal.remove_capsule_item(h,cmd,target,(data->>'position')::int);
    WHEN 'recipients' THEN
      RETURN app_internal.set_capsule_recipients(h,cmd,target,
        ARRAY(SELECT value::uuid FROM jsonb_array_elements_text(data->'recipientIds')));
    WHEN 'collaborator' THEN
      RETURN app_internal.add_capsule_collaborator(h,cmd,target,(data->>'collaboratorId')::uuid);
    ELSE RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
  END CASE;
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_change_capsule(text,uuid,uuid,bigint,text,jsonb) FROM PUBLIC;
DO $$
BEGIN
  IF EXISTS(SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.set_capsule_item(text,uuid,uuid,integer,text,text,uuid,text),
      app_internal.remove_capsule_item(text,uuid,uuid,integer),
      app_internal.set_capsule_recipients(text,uuid,uuid,uuid[]),
      app_internal.add_capsule_collaborator(text,uuid,uuid,uuid) FROM ourspace_runtime;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION app_internal.list_my_capsules(p_session text)
RETURNS TABLE(id uuid,title text,state text,reveal_mode text,unlock_at timestamptz,timezone text,
  sealed_at timestamptz,version bigint,anniversary_id uuid,recipient_count bigint,item_count bigint,
  created_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT c.id,c.title,c.state,c.reveal_mode,c.unlock_at,c.timezone,c.sealed_at,c.version,
    CASE WHEN app_internal.can_read_resource(p_session,c.anniversary_id) THEN c.anniversary_id END,
    (SELECT count(*) FROM special_moments.time_capsule_recipients r WHERE r.capsule_id=c.id),
    (SELECT count(*) FROM special_moments.time_capsule_items i WHERE i.capsule_id=c.id),
    c.created_at
  FROM special_moments.time_capsules c
  JOIN account_platform.resources r ON r.id=c.id AND r.deleted_at IS NULL
  JOIN account_platform.couple_spaces s ON s.id=c.space_id AND s.state='active'
  WHERE c.owner_id=app_internal.session_actor(p_session) OR
    (c.state IN ('draft','ready') AND EXISTS (SELECT FROM special_moments.time_capsule_collaborators tc
      WHERE tc.capsule_id=c.id AND tc.collaborator_id=app_internal.session_actor(p_session)))
  ORDER BY c.created_at DESC,c.id DESC
$$;

CREATE OR REPLACE FUNCTION app_internal.read_my_capsule(p_session text,p_capsule uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object(
    'id',c.id,'owner_id',c.owner_id,'title',c.title,'state',c.state,'reveal_mode',c.reveal_mode,
    'unlock_at',c.unlock_at,'timezone',c.timezone,'version',c.version,'anniversary_id',CASE WHEN app_internal.can_read_resource(p_session,c.anniversary_id) THEN c.anniversary_id END,
    'sealed_at',c.sealed_at,'cancelled_at',c.cancelled_at,'revoked_at',c.revoked_at,
    'items',CASE WHEN c.state IN ('draft','ready') THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('position',i.position,'kind',i.kind,'text',i.text_content,
        'media_resource_id',CASE WHEN src.allowed THEN i.media_resource_id END,
        'unavailable',i.media_resource_id IS NOT NULL AND NOT src.allowed,'link_url',i.link_url) ORDER BY i.position)
      FROM special_moments.time_capsule_items i
      CROSS JOIN LATERAL (SELECT app_internal.m08_media_source(p_session,i.media_resource_id,i.kind) IS NOT NULL AS allowed) src
      WHERE i.capsule_id=c.id),'[]'::jsonb) ELSE '[]'::jsonb END,
    'recipients',coalesce((SELECT jsonb_agg(r.recipient_id ORDER BY r.recipient_id)
      FROM special_moments.time_capsule_recipients r WHERE r.capsule_id=c.id),'[]'::jsonb),
    'collaborators',coalesce((SELECT jsonb_agg(tc.collaborator_id ORDER BY tc.collaborator_id)
      FROM special_moments.time_capsule_collaborators tc WHERE tc.capsule_id=c.id),'[]'::jsonb),
    'confirmed_by',coalesce((SELECT jsonb_agg(cf.collaborator_id)
      FROM special_moments.time_capsule_confirmations cf
      WHERE cf.capsule_id=c.id AND cf.revision=c.version),'[]'::jsonb),
    'confirmed_revisions',coalesce((SELECT jsonb_agg(DISTINCT cf.revision)
      FROM special_moments.time_capsule_confirmations cf
      WHERE cf.capsule_id=c.id AND cf.revision=c.version),'[]'::jsonb))
  FROM special_moments.time_capsules c
  JOIN account_platform.resources res ON res.id=c.id AND res.deleted_at IS NULL
  JOIN account_platform.couple_spaces s ON s.id=c.space_id AND s.state='active'
  WHERE c.id=p_capsule AND (c.owner_id=app_internal.session_actor(p_session)
    OR c.state IN ('draft','ready') AND EXISTS(SELECT 1 FROM special_moments.time_capsule_collaborators tc
      WHERE tc.capsule_id=c.id AND tc.collaborator_id=app_internal.session_actor(p_session)))
$$;
