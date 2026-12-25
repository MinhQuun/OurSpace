-- D05, D17, D18. A Place wishlist is a collection of intentions, independent of M06.
CREATE TABLE food_places.collections (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  name text NOT NULL CHECK (length(name) BETWEEN 1 AND 180 AND name ~ '[^[:space:]]'),
  description text NOT NULL DEFAULT '',
  is_wishlist boolean NOT NULL,
  is_archived boolean NOT NULL DEFAULT false
);
CREATE TABLE food_places.collection_entries (
  collection_id uuid NOT NULL REFERENCES food_places.collections(id),
  place_id uuid NOT NULL REFERENCES food_places.places(id),
  added_by uuid NOT NULL REFERENCES account_platform.accounts(id),
  added_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  position bigint NOT NULL,
  priority smallint NOT NULL DEFAULT 0 CHECK (priority BETWEEN 0 AND 2),
  note text NOT NULL DEFAULT '',
  revision uuid NOT NULL DEFAULT gen_random_uuid(),
  PRIMARY KEY(collection_id,place_id),
  UNIQUE(collection_id,position) DEFERRABLE INITIALLY DEFERRED
);
CREATE INDEX collection_entries_by_place ON food_places.collection_entries(place_id);
ALTER TABLE food_places.collections ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.collections FORCE ROW LEVEL SECURITY;
ALTER TABLE food_places.collection_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.collection_entries FORCE ROW LEVEL SECURITY;
REVOKE ALL ON food_places.collections,food_places.collection_entries FROM PUBLIC;
INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES ('M03','collection','viewer'),('M03','collection','editor');

CREATE FUNCTION food_places.read_collections(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); target uuid:=(q->>'collection')::uuid;
  result jsonb;
BEGIN
  IF target IS NULL THEN
    SELECT jsonb_build_object('lists',coalesce(jsonb_agg(
      CASE WHEN r.deleted_at IS NULL THEN food_places.access_info(h,c.id)
        ELSE jsonb_build_object('id',c.id,'version',r.version,'deleted',r.deleted_at,
          'deadline',r.deleted_at+interval '30 days') END
      || jsonb_build_object('name',c.name,'wishlist',c.is_wishlist,
        'description',c.description,'archived',c.is_archived)
      ORDER BY c.name,c.id),'[]')) INTO result
    FROM food_places.collections c JOIN account_platform.resources r ON r.id=c.id
    WHERE app_internal.can_read_resource(h,c.id)
      OR (r.owner_id=actor AND r.deleted_at IS NOT NULL);
    RETURN result;
  END IF;
  IF NOT app_internal.can_read_resource(h,target) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  -- Never expose raw positions or count invisible memberships.
  SELECT food_places.access_info(h,c.id) || jsonb_build_object(
      'name',c.name,'description',c.description,'wishlist',c.is_wishlist,'archived',c.is_archived,
      'entries',coalesce((
        SELECT jsonb_agg(jsonb_build_object('place',p.id,'name',p.name,'branch',p.details->>'branch',
          'mine',e.added_by=actor,'revision',e.revision,'priority',e.priority,'note',e.note)
          ORDER BY e.position)
        FROM food_places.collection_entries e JOIN food_places.places p ON p.id=e.place_id
        WHERE e.collection_id=c.id AND app_internal.can_read_resource(h,p.id)
      ),'[]')) INTO result FROM food_places.collections c WHERE c.id=target;
  IF result IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  RETURN result;
END $$;

CREATE FUNCTION food_places.change_collection(h text, actor uuid, q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE target uuid:=(q->>'id')::uuid; op text:=q->>'op';
  rev bigint:=coalesce((q->>'version')::bigint,0); opt record;
  member uuid:=(q->>'place')::uuid; peer uuid:=(q->>'peer')::uuid;
  first_pos bigint; second_pos bigint; deleted timestamptz;
BEGIN
  IF op IN ('list.create','list.edit') AND
      (jsonb_typeof(q->'name') IS DISTINCT FROM 'string'
      OR coalesce(jsonb_typeof(q->'description'),'string')<>'string') THEN
    RAISE EXCEPTION 'invalid name' USING ERRCODE='22023';
  END IF;
  IF op='list.create' THEN
    target:=gen_random_uuid();
    INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES(target,'M03','collection',actor);
    INSERT INTO food_places.collections(id,name,description,is_wishlist)
      VALUES(target,btrim(q->>'name'),coalesce(q->>'description',''),(q->>'wishlist')::boolean);
    RETURN target;
  END IF;
  IF op IN ('list.trash','list.restore','list.revoke','list.grant','list.archive','list.unarchive')
      AND q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
    RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023';
  END IF;
  IF op='list.restore' THEN
    SELECT deleted_at INTO deleted FROM account_platform.resources
      WHERE id=target AND owner_id=actor AND module='M03' AND kind='collection'
        AND version=rev FOR UPDATE;
    IF deleted IS NULL OR deleted+interval '30 days'<=clock_timestamp() THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    UPDATE account_platform.resources SET deleted_at=NULL WHERE id=target;
    RETURN target;
  END IF;
  PERFORM food_places.require_access(h,target,'collection',
    CASE WHEN op IN ('list.add','list.remove','list.note','list.move','list.edit') THEN 'edit'
      WHEN op='list.revoke' THEN 'revoke' ELSE 'owner' END,rev);
  IF op IN ('list.add','list.remove','list.note','list.move','list.edit')
      AND NOT EXISTS(SELECT FROM food_places.collections WHERE id=target AND NOT is_archived) THEN
    RAISE EXCEPTION 'inactive' USING ERRCODE='42501';
  END IF;
  CASE op
    WHEN 'list.grant' THEN
      SELECT * INTO opt FROM app_internal.resource_sharing_options(h,target)
        WHERE role=q->>'role' AND space_id=(q->>'space')::uuid AND recipient_id=(q->>'recipient')::uuid;
      IF NOT FOUND THEN RAISE EXCEPTION 'sharing denied' USING ERRCODE='42501'; END IF;
      PERFORM app_internal.issue_resource_grant(h,gen_random_uuid(),target,opt.space_id,opt.recipient_id,opt.role,rev,true);
    WHEN 'list.revoke' THEN
      PERFORM app_internal.revoke_resource_grant(h,gen_random_uuid(),target,(q->>'grant')::uuid,rev,true);
    WHEN 'list.archive','list.unarchive','list.edit' THEN
      IF op='list.edit' THEN
        UPDATE food_places.collections SET name=btrim(q->>'name'),description=coalesce(q->>'description','')
          WHERE id=target;
      ELSE
        UPDATE food_places.collections SET is_archived=(op='list.archive') WHERE id=target;
      END IF;
      UPDATE account_platform.resources SET version=version+1 WHERE id=target;
    WHEN 'list.trash' THEN
      UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp()
        WHERE resource_id=target AND revoked_at IS NULL;
      UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=target;
    WHEN 'list.add' THEN
      -- The resource lock serializes appends. Adding another member does not invalidate
      -- a concurrent append, and a hidden member cannot leak through a version counter.
      IF jsonb_typeof(q->'places') IS DISTINCT FROM 'array' OR jsonb_array_length(q->'places')=0 THEN
        RAISE EXCEPTION 'invalid members' USING ERRCODE='22023';
      END IF;
      FOR member IN SELECT DISTINCT value::uuid FROM jsonb_array_elements_text(q->'places') ORDER BY 1 LOOP
        PERFORM food_places.require_access(h,member,'place','read');
        IF NOT EXISTS(SELECT FROM food_places.places WHERE id=member AND NOT is_archived) THEN
          RAISE EXCEPTION 'inactive' USING ERRCODE='42501';
        END IF;
        INSERT INTO food_places.collection_entries(collection_id,place_id,added_by,position)
          SELECT target,member,actor,coalesce(max(position),0)+1
          FROM food_places.collection_entries WHERE collection_id=target
          ON CONFLICT(collection_id,place_id) DO NOTHING;
      END LOOP;
    WHEN 'list.move','list.note','list.remove' THEN
      PERFORM food_places.require_access(h,member,'place','read');
      SELECT position INTO first_pos FROM food_places.collection_entries
        WHERE collection_id=target AND place_id=member AND revision=(q->>'revision')::uuid;
      IF NOT FOUND THEN RAISE EXCEPTION 'stale version' USING ERRCODE='40001'; END IF;
      IF op='list.remove' THEN
        DELETE FROM food_places.collection_entries WHERE collection_id=target AND place_id=member;
      ELSIF op='list.note' THEN
        UPDATE food_places.collection_entries SET note=q->>'note',priority=(q->>'priority')::smallint,
          revision=gen_random_uuid() WHERE collection_id=target AND place_id=member;
      ELSE
        PERFORM food_places.require_access(h,peer,'place','read');
        SELECT position INTO second_pos FROM food_places.collection_entries
          WHERE collection_id=target AND place_id=peer AND revision=(q->>'peerRevision')::uuid;
        IF NOT FOUND OR peer=member THEN RAISE EXCEPTION 'stale version' USING ERRCODE='40001'; END IF;
        UPDATE food_places.collection_entries SET revision=gen_random_uuid(),
          position=CASE WHEN place_id=member THEN second_pos ELSE first_pos END
          WHERE collection_id=target AND place_id IN (member,peer);
      END IF;
    ELSE RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023';
  END CASE;
  RETURN target;
END $$;
REVOKE ALL ON FUNCTION food_places.read_collections(text,jsonb),
  food_places.change_collection(text,uuid,jsonb) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.read_food_places(h text, q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); page_size int:=24;
  wanted uuid:=(q->>'id')::uuid; result jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF q->>'view'='collections' THEN RETURN food_places.read_collections(h,q); END IF;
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
    FROM visible v WHERE
      (nullif(q->>'list','') IS NULL OR EXISTS (
        SELECT FROM food_places.collection_entries e
        WHERE e.place_id=v.id AND e.collection_id=(q->>'list')::uuid
          AND app_internal.can_read_resource(h,e.collection_id)))
      AND v.is_archived=coalesce((q->>'archived')::boolean,false)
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

CREATE OR REPLACE FUNCTION app_internal.write_food_places(h text, cmd uuid, q jsonb)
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
    IF q->>'op'='list.trash' THEN
      PERFORM 1 FROM account_platform.resources WHERE id=prior.result_ref AND owner_id=actor
        AND deleted_at IS NOT NULL FOR UPDATE;
      IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    ELSIF q->>'op' LIKE 'list.%' THEN
      PERFORM food_places.require_access(h,prior.result_ref,'collection',
        CASE WHEN q->>'op' IN ('list.add','list.remove','list.note','list.move','list.edit')
          THEN 'edit' ELSE 'owner' END);
      IF EXISTS(SELECT FROM jsonb_array_elements_text(coalesce(q->'places','[]') ||
          jsonb_build_array(q->>'place',q->>'peer')) x
          WHERE x.value IS NOT NULL AND NOT app_internal.can_read_resource(h,x.value::uuid)) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
      END IF;
    ELSE
      PERFORM food_places.require_access(h,prior.result_ref,'place',
        CASE WHEN q->>'op'='place' THEN 'edit' ELSE 'owner' END);
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF q->>'op' LIKE 'list.%' THEN
    target:=food_places.change_collection(h,actor,q);
  ELSE
    target:=food_places.change_place(h,actor,q);
  END IF;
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
