-- M03 D01–06, D14, D17. The platform owns identity, version, grants and sessions.
CREATE TABLE food_places.places (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  name text NOT NULL CHECK (btrim(name) <> ''),
  categories text[] NOT NULL CHECK (cardinality(categories)>0 AND categories <@
    ARRAY['restaurant','cafe','entertainment','culture','nature','shopping','activity','other']),
  tags text[] NOT NULL DEFAULT '{}',
  details jsonb NOT NULL CHECK (jsonb_typeof(details)='object'),
  is_archived boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX places_by_name ON food_places.places(lower(name));
CREATE INDEX places_by_update ON food_places.places(updated_at DESC,id);
ALTER TABLE food_places.places ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.places FORCE ROW LEVEL SECURITY;
REVOKE ALL ON food_places.places FROM PUBLIC;
INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES ('M03','place','viewer'),('M03','place','editor');

-- Keep every previously approved action in the budget constraint.
DO $budget$
DECLARE old_check text;
BEGIN
  SELECT pg_get_expr(conbin,conrelid) INTO STRICT old_check FROM pg_constraint
  WHERE conrelid='app_internal.pairing_request_policies'::regclass
    AND conname='pairing_request_policies_action_check';
  ALTER TABLE app_internal.pairing_request_policies DROP CONSTRAINT pairing_request_policies_action_check;
  EXECUTE format('ALTER TABLE app_internal.pairing_request_policies ADD CONSTRAINT pairing_request_policies_action_check CHECK ((%s) OR action IN (''places_read'',''places_write''))',old_check);
END $budget$;
INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('places_read',180,60),('places_write',90,60);

-- Helpers are private to the security-definer entrypoints.
CREATE FUNCTION food_places.access_info(h text, target uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object(
    'id',r.id,'version',r.version,'created',r.created_at,
    'role',CASE WHEN r.owner_id=actor THEN 'owner'
      WHEN EXISTS(SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
        WHERE g.resource_id=r.id AND g.grantee_id=actor AND g.role='editor'
          AND g.revoked_at IS NULL) THEN 'editor' ELSE 'viewer' END,
    'frozen',EXISTS(SELECT FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state<>'active'
      WHERE g.resource_id=r.id AND g.revoked_at IS NULL AND (r.owner_id=actor OR g.grantee_id=actor)),
    'grant',CASE WHEN r.owner_id=actor THEN (
      SELECT jsonb_build_object('id',g.id,'role',g.role) FROM account_platform.resource_grants g
      WHERE g.resource_id=r.id AND g.revoked_at IS NULL ORDER BY g.granted_at DESC LIMIT 1) END,
    'partner',CASE WHEN r.owner_id=actor THEN (SELECT jsonb_build_object('name',coalesce(recipient_name,'Người đồng hành'),'space',space_id,'recipient',recipient_id)
      FROM app_internal.resource_sharing_options(h,r.id) LIMIT 1) END)
  FROM account_platform.resources r CROSS JOIN LATERAL
    (SELECT app_internal.session_actor(h) actor) a
  WHERE r.id=target AND r.module='M03' AND app_internal.can_read_resource(h,target)
$$;

CREATE FUNCTION food_places.require_access(h text, target uuid, expected_kind text,
  need text, revision bigint DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE r account_platform.resources%ROWTYPE; actor uuid:=app_internal.session_actor(h);
BEGIN
  SELECT * INTO r FROM account_platform.resources WHERE id=target AND module='M03'
    AND kind=expected_kind AND deleted_at IS NULL FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_read_resource(h,target) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  IF actor=r.owner_id AND need NOT IN ('read','revoke') THEN
    PERFORM 1 FROM account_platform.couple_spaces s
      JOIN account_platform.resource_grants g ON g.space_id=s.id
      WHERE g.resource_id=target AND g.revoked_at IS NULL FOR SHARE OF s,g;
    IF EXISTS(SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=target AND g.revoked_at IS NULL AND s.state<>'active') THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
  ELSIF actor<>r.owner_id THEN
    PERFORM 1 FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
      WHERE g.resource_id=target AND g.grantee_id=actor AND g.revoked_at IS NULL
        AND (need='read' OR (need='edit' AND g.role='editor')) FOR SHARE OF s,g;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  END IF;
  IF revision IS NOT NULL AND revision<>r.version THEN
    RAISE EXCEPTION 'stale version' USING ERRCODE='40001';
  END IF;
END $$;

CREATE FUNCTION food_places.place_card(h text, p food_places.places)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT food_places.access_info(h,p.id) || jsonb_build_object(
    'name',p.name,'categories',p.categories,'tags',p.tags,'details',p.details,
    'archived',p.is_archived,'updated',p.updated_at)
$$;

CREATE FUNCTION app_internal.read_food_places(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); page_size int:=24;
  wanted uuid:=(q->>'id')::uuid; result jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF wanted IS NOT NULL THEN
    SELECT food_places.place_card(h,p) INTO result FROM food_places.places p
      WHERE p.id=wanted AND app_internal.can_read_resource(h,p.id);
    IF result IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    RETURN result;
  END IF;
  WITH visible AS MATERIALIZED (
    SELECT p.*,r.owner_id,r.created_at FROM food_places.places p
      JOIN account_platform.resources r ON r.id=p.id
      WHERE app_internal.can_read_resource(h,p.id)
  ), matches AS MATERIALIZED (
    SELECT v.id,row_number() OVER (ORDER BY
      CASE WHEN q->>'sort'='name' THEN lower(v.name) END,
      CASE WHEN q->>'sort'='created' THEN v.created_at END DESC,
      v.updated_at DESC,v.id) AS pos
    FROM visible v WHERE v.is_archived=coalesce((q->>'archived')::boolean,false)
      AND strpos(lower(concat_ws(' ',v.name,v.details->>'branch',v.details->>'brand',
        v.details->>'note',array_to_string(v.tags,' '))),lower(coalesce(q->>'text','')))>0
      AND strpos(lower(concat_ws(' ',v.details->>'area',v.details->>'address')),lower(coalesce(q->>'area','')))>0
      AND (coalesce(q->>'category','')='' OR q->>'category'=ANY(v.categories))
      AND (coalesce(q->>'by','')='' OR (q->>'by'='me')=(actor=v.owner_id))
      AND (coalesce(q->>'tag','')='' OR lower(q->>'tag') IN (SELECT lower(t) FROM unnest(v.tags) t))
      AND (coalesce(q->>'price','')='' OR q->>'price'=v.details->>'price')
  ), page AS (SELECT * FROM matches ORDER BY pos LIMIT page_size OFFSET greatest(0,(q->>'offset')::int))
  SELECT jsonb_build_object('count',(SELECT count(*) FROM matches),'size',page_size,
    'places',coalesce(jsonb_agg(food_places.place_card(h,p) ORDER BY page.pos),'[]'))
    INTO result FROM page JOIN food_places.places p USING(id);
  RETURN result;
EXCEPTION WHEN data_exception THEN RAISE EXCEPTION 'invalid filter' USING ERRCODE='22023';
END $$;

CREATE FUNCTION food_places.save_place(h text, actor uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE target uuid:=(q->>'id')::uuid; title text:=btrim(q->>'name');
  categories_input text[]; tags_input text[]; info jsonb:=q->'details';
BEGIN
  IF coalesce(title,'')='' OR length(title)>180 OR title !~ '[^[:space:]]'
    OR jsonb_typeof(q->'name') IS DISTINCT FROM 'string'
    OR jsonb_typeof(info) IS DISTINCT FROM 'object'
    OR jsonb_typeof(q->'categories') IS DISTINCT FROM 'array'
    OR jsonb_typeof(q->'tags') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'invalid place' USING ERRCODE='22023';
  END IF;
  IF EXISTS(SELECT FROM jsonb_each(info) WHERE key NOT IN
      ('brand','branch','address','area','map','source','coordinates','note','price','menu')
      OR jsonb_typeof(value)<>'string'
      OR (key IN ('map','source') AND value#>>'{}'<>'' AND value#>>'{}' !~ '^https://[a-zA-Z0-9.-]+[.][a-zA-Z]+([/?#]|$)'))
    OR EXISTS(SELECT FROM jsonb_array_elements((q->'tags')||(q->'categories')) WHERE jsonb_typeof(value)<>'string') THEN
    RAISE EXCEPTION 'invalid details' USING ERRCODE='22023';
  END IF;
  categories_input:=ARRAY(SELECT DISTINCT jsonb_array_elements_text(q->'categories'));
  tags_input:=ARRAY(SELECT DISTINCT btrim(t) FROM jsonb_array_elements_text(q->'tags') t WHERE btrim(t)<>'');
  IF target IS NULL THEN
    -- One writer per creator across all duplicate keys (including two
    -- different names at one address). Other accounts' private adds stay independent.
    PERFORM pg_advisory_xact_lock(hashtextextended('place.create:'||actor::text,0));
    IF (q->>'distinctBranch') IS DISTINCT FROM 'true' AND EXISTS(
      SELECT FROM food_places.places p WHERE app_internal.can_read_resource(h,p.id)
        AND (lower(p.name)=lower(title) OR (nullif(info->>'map','')=p.details->>'map')
          OR nullif(info->>'coordinates','')=p.details->>'coordinates'
          OR lower(nullif(info->>'address',''))=lower(p.details->>'address'))) THEN
      RAISE EXCEPTION 'possible duplicate' USING ERRCODE='40001';
    END IF;
    target:=gen_random_uuid();
    INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES(target,'M03','place',actor);
    INSERT INTO food_places.places(id,name,categories,tags,details)
      VALUES(target,title,categories_input,tags_input,info);
  ELSE
    PERFORM food_places.require_access(h,target,'place','edit',coalesce((q->>'version')::bigint,0));
    UPDATE food_places.places SET name=title,categories=categories_input,tags=tags_input,
      details=info,updated_at=clock_timestamp() WHERE id=target AND NOT is_archived;
    IF NOT FOUND THEN RAISE EXCEPTION 'inactive' USING ERRCODE='42501'; END IF;
    UPDATE account_platform.resources SET version=version+1 WHERE id=target;
  END IF;
  RETURN target;
END $$;

CREATE FUNCTION food_places.change_place(h text, actor uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE target uuid:=(q->>'id')::uuid; op text:=q->>'op';
  rev bigint:=coalesce((q->>'version')::bigint,0); opt record;
BEGIN
  IF op='place' THEN RETURN food_places.save_place(h,actor,q); END IF;
  IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
    RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023';
  END IF;
  PERFORM food_places.require_access(h,target,'place',CASE WHEN op='revoke' THEN 'revoke' ELSE 'owner' END,rev);
  CASE op
    WHEN 'archive','unarchive' THEN
      UPDATE food_places.places SET is_archived=(op='archive'),updated_at=clock_timestamp() WHERE id=target;
      UPDATE account_platform.resources SET version=version+1 WHERE id=target;
    WHEN 'grant' THEN
      SELECT * INTO opt FROM app_internal.resource_sharing_options(h,target) WHERE role=q->>'role'
        AND space_id=(q->>'space')::uuid AND recipient_id=(q->>'recipient')::uuid;
      IF NOT FOUND THEN RAISE EXCEPTION 'sharing denied' USING ERRCODE='42501'; END IF;
      PERFORM app_internal.issue_resource_grant(h,gen_random_uuid(),target,opt.space_id,opt.recipient_id,opt.role,rev,true);
    WHEN 'revoke' THEN
      PERFORM app_internal.revoke_resource_grant(h,gen_random_uuid(),target,(q->>'grant')::uuid,rev,true);
    ELSE RAISE EXCEPTION 'unknown operation' USING ERRCODE='22023';
  END CASE;
  RETURN target;
END $$;

CREATE FUNCTION app_internal.write_food_places(h text, cmd uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); target uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text:=encode(sha256(convert_to(q::text,'UTF8')),'hex');
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF cmd IS NULL OR q IS NULL OR octet_length(q::text)>32768 THEN
    RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('places:'||actor::text||cmd::text,0));
  PERFORM 1 FROM account_platform.accounts WHERE id=actor AND state='active' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM account_platform.sessions WHERE token_hash=h AND account_id=actor
    AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M03' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'different command' USING ERRCODE='40001';
    END IF;
    PERFORM food_places.require_access(h,prior.result_ref,'place',
      CASE WHEN q->>'op'='place' THEN 'edit' ELSE 'owner' END);
    RETURN prior.result_ref;
  END IF;
  target:=food_places.change_place(h,actor,q);
  IF NOT EXISTS(SELECT FROM account_platform.sessions WHERE account_id=actor AND token_hash=h
      AND expires_at>clock_timestamp() AND revoked_at IS NULL) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M03',q->>'op',fingerprint,target);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,'M03',q->>'op',target);
  RETURN target;
EXCEPTION WHEN data_exception OR check_violation OR not_null_violation THEN
  RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA food_places FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_food_places(text,jsonb),
  app_internal.write_food_places(text,uuid,jsonb) FROM PUBLIC;
DO $runtime$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.read_food_places(text,jsonb),
      app_internal.write_food_places(text,uuid,jsonb) TO ourspace_runtime;
  END IF;
END $runtime$;
