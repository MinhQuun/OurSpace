-- M06 D01–05. Membership grants no access to either endpoint.
CREATE TABLE bucket_list.items (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  title text NOT NULL CHECK (title ~ '[^[:space:]]'),
  description text NOT NULL DEFAULT '',
  category text NOT NULL DEFAULT '',
  tags text[] NOT NULL DEFAULT '{}',
  priority text NOT NULL DEFAULT '',
  timeframe text NOT NULL DEFAULT '',
  status text CHECK (status IN ('wishlisted','considering','planned','fulfilled','dropped')),
  fulfilled_date date,
  fulfillment_note text NOT NULL DEFAULT '',
  is_archived boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE bucket_list.memberships (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  collection_id uuid NOT NULL REFERENCES bucket_list.items(id),
  wish_id uuid NOT NULL REFERENCES bucket_list.items(id),
  position bigint NOT NULL,
  UNIQUE(collection_id,wish_id),
  UNIQUE(collection_id,position) DEFERRABLE INITIALLY DEFERRED
);

CREATE TABLE bucket_list.history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  item_id uuid NOT NULL REFERENCES bucket_list.items(id),
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  action text NOT NULL,
  details jsonb NOT NULL DEFAULT '{}',
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX history_by_item ON bucket_list.history(item_id,recorded_at DESC);

DO $$ DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['items','memberships','history'] LOOP
    EXECUTE format('ALTER TABLE bucket_list.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE bucket_list.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON bucket_list.%I FROM PUBLIC', t);
  END LOOP;
END $$;

INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES ('M06','wish','viewer'),('M06','wish','editor'),
       ('M06','collection','viewer'),('M06','collection','editor');

DO $budget$
DECLARE old_check text;
BEGIN
  SELECT pg_get_expr(conbin, conrelid) INTO STRICT old_check FROM pg_constraint
  WHERE conrelid = 'app_internal.pairing_request_policies'::regclass
    AND conname = 'pairing_request_policies_action_check';
  ALTER TABLE app_internal.pairing_request_policies
    DROP CONSTRAINT pairing_request_policies_action_check;
  EXECUTE format(
    'ALTER TABLE app_internal.pairing_request_policies ADD CONSTRAINT pairing_request_policies_action_check CHECK ((%s) OR action IN (''bucket_read'',''bucket_write''))',
    old_check
  );
END $budget$;
INSERT INTO app_internal.pairing_request_policies(action, max_requests, window_seconds)
VALUES
  ('bucket_read', 240, 60),
  ('bucket_write', 120, 60)
ON CONFLICT (action) DO NOTHING;


CREATE FUNCTION bucket_list.item_access_info(h text, target uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT jsonb_build_object(
    'id', r.id,
    'version', r.version,
    'ownerId', r.owner_id,
    'createdAt', r.created_at,
    'role', CASE
      WHEN r.owner_id = a.actor THEN 'owner'
      ELSE coalesce((
        SELECT g.role FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state = 'active'
        WHERE g.resource_id = r.id AND g.grantee_id = a.actor AND g.revoked_at IS NULL
        ORDER BY g.granted_at DESC LIMIT 1
      ), 'viewer')
    END,
    'frozen', EXISTS(
      SELECT FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state <> 'active'
      WHERE g.resource_id = r.id AND g.revoked_at IS NULL
        AND (r.owner_id = a.actor OR g.grantee_id = a.actor)
    ),
    'grant', CASE WHEN r.owner_id = a.actor THEN (
      SELECT jsonb_build_object(
        'id', g.id,
        'role', g.role,
        'recipientId', g.grantee_id,
        'recipientName', coalesce(p.display_name, 'Người đồng hành'),
        'spaceId', g.space_id
      )
      FROM account_platform.resource_grants g
      LEFT JOIN account_platform.profiles p ON p.user_id = g.grantee_id
      WHERE g.resource_id = r.id AND g.revoked_at IS NULL
      ORDER BY g.granted_at DESC LIMIT 1
    ) END,
    'partner', CASE WHEN r.owner_id = a.actor THEN (
      SELECT jsonb_build_object(
        'name', coalesce(recipient_name, 'Người đồng hành'),
        'space', space_id,
        'recipient', recipient_id
      )
      FROM app_internal.resource_sharing_options(h, r.id)
      LIMIT 1
    ) END,
    'isShared', EXISTS(
      SELECT FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state = 'active'
      WHERE g.resource_id = r.id AND g.revoked_at IS NULL
    )
  )
  FROM account_platform.resources r
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(h) AS actor) a
  WHERE r.id = target AND r.module = 'M06'
    AND r.deleted_at IS NULL AND app_internal.can_read_resource(h, target)
$$;

CREATE FUNCTION bucket_list.require_item_access(
  h text,
  target uuid,
  need text,
  revision bigint DEFAULT NULL
) RETURNS account_platform.resources LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  r account_platform.resources%ROWTYPE;
  actor uuid := app_internal.session_actor(h);
BEGIN
  IF actor IS NULL OR target IS NULL THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  PERFORM 1 FROM account_platform.sessions WHERE token_hash = h AND account_id = actor
    AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;

  SELECT * INTO r FROM account_platform.resources
    WHERE id = target AND module = 'M06' AND deleted_at IS NULL
    FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(h, target) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  IF actor = r.owner_id AND need NOT IN ('read','revoke') THEN
    PERFORM 1 FROM account_platform.couple_spaces s
      JOIN account_platform.resource_grants g ON g.space_id = s.id
      WHERE g.resource_id = target AND g.revoked_at IS NULL FOR SHARE OF s, g;
    IF EXISTS(
      SELECT FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id = g.space_id
      WHERE g.resource_id = target AND g.revoked_at IS NULL AND s.state <> 'active'
    ) THEN
      RAISE EXCEPTION 'space frozen' USING ERRCODE = '42501';
    END IF;
  ELSIF actor <> r.owner_id THEN
    PERFORM 1 FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id = g.space_id AND s.state = 'active'
      WHERE g.resource_id = target AND g.grantee_id = actor AND g.revoked_at IS NULL
        AND (need = 'read' OR (need = 'edit' AND g.role = 'editor'))
      FOR SHARE OF s, g;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF revision IS NOT NULL AND revision <> r.version THEN
    RAISE EXCEPTION 'stale version' USING ERRCODE = '40001';
  END IF;
  RETURN r;
END $$;


CREATE FUNCTION bucket_list.read_items(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  target uuid := (q->>'id')::uuid;
  result jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  SELECT jsonb_agg(
    (CASE WHEN r.deleted_at IS NULL THEN bucket_list.item_access_info(h,i.id)
      ELSE jsonb_build_object('id',i.id,'role','owner','version',r.version,
        'deleted',r.deleted_at,'expires',r.deleted_at+interval '30 days') END)
    || jsonb_build_object('kind',r.kind,'title',i.title,'description',i.description,
       'category',i.category,'tags',i.tags,'priority',i.priority,'timeframe',i.timeframe,
       'status',i.status,'fulfilledDate',i.fulfilled_date,'fulfillmentNote',i.fulfillment_note,
       'archived',i.is_archived,'updated',i.updated_at,
       'members',CASE WHEN r.kind='collection' THEN coalesce((
         SELECT jsonb_agg(m.wish_id ORDER BY m.position)
         FROM bucket_list.memberships m
         WHERE m.collection_id=i.id AND app_internal.can_read_resource(h,m.wish_id)
       ),'[]') END,
       'history',CASE WHEN target IS NOT NULL THEN (
         SELECT jsonb_agg(jsonb_build_object('action',e.action,'time',e.recorded_at,
           'by',CASE WHEN e.actor_id=actor THEN 'Bạn' ELSE 'Người đồng hành' END,
           'details',e.details) ORDER BY e.recorded_at DESC)
         FROM bucket_list.history e WHERE e.item_id=i.id
       ) END)
    ORDER BY i.updated_at DESC,i.id)
  INTO result FROM bucket_list.items i JOIN account_platform.resources r ON i.id=r.id
  WHERE r.module='M06' AND (target IS NULL OR i.id=target)
    AND ((r.deleted_at IS NULL AND app_internal.can_read_resource(h,i.id))
      OR (r.deleted_at IS NOT NULL AND r.owner_id=actor));
  IF target IS NOT NULL AND result IS NULL THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  RETURN coalesce(result,'[]');
END $$;

-- Serialize edits on the collection. Never expose absolute positions or bump
-- public revision/history for an invisible membership.
CREATE FUNCTION bucket_list.change_members(h text, target uuid, q jsonb)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  wish uuid;
  pos bigint;
  other_pos bigint;
  op text := q->>'op';
BEGIN
  FOR wish IN SELECT DISTINCT value::uuid FROM jsonb_array_elements_text(q->'wishes') ORDER BY 1 LOOP
    PERFORM 1 FROM bucket_list.items i JOIN account_platform.resources r ON r.id=i.id
      WHERE i.id=wish AND r.kind='wish' AND r.module='M06' AND r.deleted_at IS NULL
        AND app_internal.can_read_resource(h,wish) FOR SHARE OF r;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF op='add' THEN
      INSERT INTO bucket_list.memberships(collection_id,wish_id,position)
        SELECT target,wish,coalesce(max(position),0)+1 FROM bucket_list.memberships
        WHERE collection_id=target ON CONFLICT(collection_id,wish_id) DO NOTHING;
    ELSIF op='remove' THEN
      DELETE FROM bucket_list.memberships WHERE collection_id=target AND wish_id=wish;
    ELSE
      SELECT position INTO pos FROM bucket_list.memberships
        WHERE collection_id=target AND wish_id=wish;
      SELECT position INTO other_pos FROM bucket_list.memberships
        WHERE collection_id=target AND wish_id=(q->>'swap')::uuid
          AND app_internal.can_read_resource(h,wish_id);
      IF pos IS NULL OR other_pos IS NULL THEN RAISE EXCEPTION 'conflict' USING ERRCODE='40001'; END IF;
      UPDATE bucket_list.memberships SET position=CASE position WHEN pos THEN other_pos ELSE pos END
        WHERE collection_id=target AND position IN (pos,other_pos);
    END IF;
  END LOOP;
  IF wish IS NULL THEN RAISE EXCEPTION 'invalid selection' USING ERRCODE='22023'; END IF;
END $$;

CREATE FUNCTION bucket_list.change_item(h text, actor uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  target uuid := (q->>'id')::uuid;
  op text := q->>'op';
  kind_name text := q->>'kind';
  rev bigint := (q->>'version')::bigint;
  r account_platform.resources;
  opt record;
  next_status text;
BEGIN
  IF op='create' THEN
    IF kind_name IS NULL OR kind_name NOT IN ('wish','collection') THEN
      RAISE EXCEPTION 'invalid kind' USING ERRCODE='22023';
    END IF;
    target := gen_random_uuid();
    INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES(target,'M06',kind_name,actor);
    INSERT INTO bucket_list.items(id,title) VALUES(target,btrim(q->>'title'));
  ELSIF op='restore' THEN
    UPDATE account_platform.resources SET deleted_at=NULL
      WHERE id=target AND module='M06' AND owner_id=actor AND version=rev
        AND deleted_at IS NOT NULL AND EXISTS(SELECT FROM bucket_list.items WHERE id=target);
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  ELSE
    r := bucket_list.require_item_access(h,target,CASE
      WHEN op IN ('add','remove','swap','edit') THEN 'edit'
      WHEN op='revoke' THEN 'revoke' ELSE 'owner' END);
    IF NOT EXISTS(SELECT FROM bucket_list.items WHERE id=target) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    kind_name := r.kind;
    IF op IS DISTINCT FROM 'add' AND r.version IS DISTINCT FROM rev THEN
      RAISE EXCEPTION 'conflict' USING ERRCODE='40001';
    END IF;
    IF op IN ('add','remove','swap','edit') AND (SELECT is_archived FROM bucket_list.items WHERE id=target) THEN
      RAISE EXCEPTION 'inactive' USING ERRCODE='42501';
    END IF;
    IF op IN ('add','remove','swap') AND r.kind='collection' THEN
      PERFORM bucket_list.change_members(h,target,q);
      RETURN target;
    ELSIF op='grant' THEN
      SELECT * INTO opt FROM app_internal.resource_sharing_options(h,target)
        WHERE role=q->>'role' AND space_id=(q->>'space')::uuid AND recipient_id=(q->>'recipient')::uuid;
      IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
      PERFORM app_internal.issue_resource_grant(h,gen_random_uuid(),target,opt.space_id,opt.recipient_id,opt.role,rev,true);
    ELSIF op='revoke' THEN
      PERFORM app_internal.revoke_resource_grant(h,gen_random_uuid(),target,(q->>'grant')::uuid,rev,true);
    ELSIF op='trash' THEN
      UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp()
        WHERE resource_id=target AND revoked_at IS NULL;
      UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=target;
    ELSIF op IN ('archive','unarchive','edit') THEN
      UPDATE account_platform.resources SET version=version+1 WHERE id=target;
      UPDATE bucket_list.items SET is_archived=(op='archive') WHERE id=target;
    ELSE
      RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
    END IF;
  END IF;
  IF op IN ('edit','create') THEN
    next_status := CASE WHEN kind_name='wish' THEN coalesce(q->>'status','wishlisted') END;
    UPDATE bucket_list.items SET title=btrim(q->>'title'),description=coalesce(q->>'description',''),
      category=btrim(coalesce(q->>'category','')),priority=coalesce(q->>'priority',''),
      tags=ARRAY(SELECT DISTINCT btrim(value) FROM jsonb_array_elements_text(q->'tags') WHERE btrim(value)<>''),
      timeframe=coalesce(q->>'timeframe',''),status=next_status,
      fulfilled_date=CASE WHEN next_status='fulfilled' THEN nullif(q->>'fulfilledDate','')::date END,
      fulfillment_note=CASE WHEN next_status='fulfilled' THEN coalesce(q->>'fulfillmentNote','') ELSE '' END
      WHERE id=target;
  END IF;
  UPDATE bucket_list.items SET updated_at=clock_timestamp() WHERE id=target;
  INSERT INTO bucket_list.history(item_id,actor_id,action,details)
    VALUES(target,actor,op,jsonb_strip_nulls(jsonb_build_object('status',next_status,'role',q->>'role')));
  RETURN target;
END $$;

CREATE FUNCTION app_internal.read_bucket_list(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  RETURN bucket_list.read_items(h, coalesce(q, '{}'::jsonb));
END $$;

CREATE FUNCTION app_internal.write_bucket_list(h text, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  actor uuid := app_internal.session_actor(h);
  target uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text := encode(sha256(convert_to(q::text, 'UTF8')), 'hex');
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF cmd IS NULL OR q IS NULL OR octet_length(q::text) > 65536 THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('bucket:' || actor::text || cmd::text, 0));
  PERFORM 1 FROM account_platform.accounts WHERE id = actor AND state = 'active' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  PERFORM 1 FROM account_platform.sessions WHERE token_hash = h AND account_id = actor
    AND revoked_at IS NULL AND expires_at > clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;

  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id = actor AND command_id = cmd;
  IF FOUND THEN
    IF prior.module <> 'M06' OR prior.request_hash <> fingerprint THEN
      RAISE EXCEPTION 'different command' USING ERRCODE = '40001';
    END IF;
    IF NOT app_internal.can_read_resource(h, prior.result_ref) AND NOT EXISTS(
      SELECT FROM account_platform.resources WHERE id=prior.result_ref AND owner_id=actor AND module='M06'
    ) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    RETURN prior.result_ref;
  END IF;

  target := bucket_list.change_item(h, actor, q);
  IF NOT EXISTS (
    SELECT FROM account_platform.sessions WHERE account_id = actor AND token_hash = h
      AND expires_at > clock_timestamp() AND revoked_at IS NULL
  ) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES (actor, cmd, 'M06', coalesce(q->>'op', 'unknown'), fingerprint, target);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), actor, cmd, 'M06', coalesce(q->>'op', 'unknown'), target);
  RETURN target;
EXCEPTION
  WHEN data_exception OR check_violation OR not_null_violation THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA bucket_list FROM PUBLIC;
REVOKE ALL ON FUNCTION
  app_internal.read_bucket_list(text, jsonb),
  app_internal.write_bucket_list(text, uuid, jsonb)
FROM PUBLIC;

DO $runtime$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION
      app_internal.read_bucket_list(text, jsonb),
      app_internal.write_bucket_list(text, uuid, jsonb)
    TO ourspace_runtime;
  END IF;
END $runtime$;
