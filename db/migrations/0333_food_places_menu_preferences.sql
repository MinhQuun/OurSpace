-- D10, D11, D13. Menu prices and Visit snapshots are separate from expenses.
CREATE TABLE food_places.dishes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  place_id uuid NOT NULL REFERENCES food_places.places(id),
  name text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 180),
  kind text NOT NULL CHECK (kind IN ('food','drink','other')),
  notes text NOT NULL DEFAULT '' CHECK (length(notes)<=4000),
  reference_price numeric(14,2) CHECK (reference_price>=0),
  currency text CHECK (currency ~ '^[A-Z]{3}$'),
  archived boolean NOT NULL DEFAULT false,
  version bigint NOT NULL DEFAULT 1,
  CHECK ((reference_price IS NULL)=(currency IS NULL))
);
CREATE INDEX dishes_by_place ON food_places.dishes(place_id,name,id);
CREATE TABLE food_places.dish_preferences (
  dish_id uuid NOT NULL REFERENCES food_places.dishes(id),
  account_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  want_to_try boolean NOT NULL DEFAULT false,
  favorite boolean NOT NULL DEFAULT false,
  PRIMARY KEY(dish_id,account_id)
);
CREATE TABLE food_places.visit_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  visit_id uuid NOT NULL REFERENCES food_places.visits(id),
  dish_id uuid REFERENCES food_places.dishes(id),
  label text NOT NULL CHECK (length(btrim(label)) BETWEEN 1 AND 180),
  quantity numeric(10,2) CHECK (quantity>0),
  observed_price numeric(14,2) CHECK (observed_price>=0),
  currency text CHECK (currency ~ '^[A-Z]{3}$'),
  version bigint NOT NULL DEFAULT 1,
  archived boolean NOT NULL DEFAULT false,
  CHECK ((observed_price IS NULL)=(currency IS NULL))
);
CREATE INDEX visit_items_by_visit ON food_places.visit_items(visit_id,id);
CREATE TABLE food_places.dish_reviews (
  item_id uuid NOT NULL REFERENCES food_places.visit_items(id),
  reviewer_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  rating numeric(2,1) CHECK (rating BETWEEN 1 AND 5 AND mod(rating*2,1)=0),
  notes text NOT NULL DEFAULT '' CHECK (length(notes)<=4000),
  PRIMARY KEY(item_id,reviewer_id)
);
CREATE TABLE food_places.place_preferences (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  place_id uuid NOT NULL REFERENCES food_places.places(id),
  account_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  favorite boolean NOT NULL DEFAULT false,
  revisit boolean,
  note text NOT NULL DEFAULT '' CHECK (length(note)<=4000),
  UNIQUE(place_id,account_id)
);
ALTER TABLE food_places.dishes ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.dishes FORCE ROW LEVEL SECURITY;
ALTER TABLE food_places.dish_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.dish_preferences FORCE ROW LEVEL SECURITY;
ALTER TABLE food_places.visit_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.visit_items FORCE ROW LEVEL SECURITY;
ALTER TABLE food_places.dish_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.dish_reviews FORCE ROW LEVEL SECURITY;
ALTER TABLE food_places.place_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.place_preferences FORCE ROW LEVEL SECURITY;
INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES ('M03','place_preference','viewer') ON CONFLICT DO NOTHING;

CREATE FUNCTION food_places.read_menu(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); place uuid:=(q->>'place')::uuid;
  visit uuid:=(q->>'visit')::uuid; result jsonb;
BEGIN
  IF actor IS NULL OR place IS NULL OR NOT app_internal.can_read_resource(h,place)
    OR (visit IS NOT NULL AND NOT EXISTS(SELECT FROM food_places.visits v
      WHERE v.id=visit AND v.place_id=place AND app_internal.can_read_resource(h,v.id))) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  SELECT jsonb_build_object('dishes',coalesce((
    SELECT jsonb_agg(to_jsonb(d)||jsonb_build_object('want',coalesce(p.want_to_try,false),
      'favorite',coalesce(p.favorite,false)) ORDER BY d.name,d.id)
    FROM food_places.dishes d LEFT JOIN food_places.dish_preferences p
      ON p.dish_id=d.id AND p.account_id=actor
    WHERE d.place_id=place AND NOT d.archived),'[]'),
    'items',coalesce((SELECT jsonb_agg(to_jsonb(i)||jsonb_build_object('myReview',
      (SELECT to_jsonb(r) FROM food_places.dish_reviews r WHERE r.item_id=i.id AND r.reviewer_id=actor))
      ORDER BY i.id) FROM food_places.visit_items i WHERE i.visit_id=visit AND NOT i.archived),'[]'),
    'preferences',coalesce((SELECT jsonb_agg(food_places.access_info(h,p.id) ||
      jsonb_build_object('favorite',p.favorite,'revisit',p.revisit,'note',p.note,'mine',p.account_id=actor))
      FROM food_places.place_preferences p WHERE p.place_id=place
        AND app_internal.can_read_resource(h,p.id)),'[]')) INTO result;
  RETURN result;
END $$;

ALTER FUNCTION app_internal.read_food_places(text,jsonb) RENAME TO read_food_places_reviews;
ALTER FUNCTION app_internal.write_food_places(text,uuid,jsonb) RENAME TO write_food_places_reviews;
CREATE FUNCTION app_internal.read_food_places(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF q->>'view'='menu' THEN RETURN food_places.read_menu(h,q); END IF;
  RETURN app_internal.read_food_places_reviews(h,q);
END $$;
CREATE FUNCTION app_internal.write_food_places(h text,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); target uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text:=encode(sha256(convert_to(q::text,'UTF8')),'hex');
BEGIN
  IF coalesce(q->>'op','') NOT IN ('preference','preference.grant','preference.revoke',
    'dish','dish.archive','dish.preference','item','item.remove','item.review') THEN
    RETURN app_internal.write_food_places_reviews(h,cmd,q);
  END IF;
  IF actor IS NULL OR cmd IS NULL OR octet_length(q::text)>32768 THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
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
    IF q->>'op' LIKE 'item%' THEN
      PERFORM food_places.require_access(h,(q->>'visit')::uuid,'visit','read');
    ELSE
      PERFORM food_places.require_access(h,(q->>'place')::uuid,'place','read');
    END IF;
    RETURN prior.result_ref;
  END IF;
  target:=food_places.change_menu(h,actor,q);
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
  app_internal.write_food_places(text,uuid,jsonb),
  app_internal.read_food_places_reviews(text,jsonb),
  app_internal.write_food_places_reviews(text,uuid,jsonb) FROM PUBLIC;
DO $runtime$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.read_food_places_reviews(text,jsonb),
      app_internal.write_food_places_reviews(text,uuid,jsonb) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.read_food_places(text,jsonb),
      app_internal.write_food_places(text,uuid,jsonb) TO ourspace_runtime;
  END IF;
END $runtime$;

CREATE FUNCTION food_places.change_menu(h text,actor uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE op text:=q->>'op'; target uuid:=nullif(q->>'id','')::uuid;
  place uuid:=nullif(q->>'place','')::uuid; visit uuid:=nullif(q->>'visit','')::uuid;
  dish uuid:=nullif(q->>'dish','')::uuid; rev bigint:=coalesce((q->>'version')::bigint,0);
  price numeric:=nullif(q->>'price','')::numeric; curr text:=nullif(q->>'currency','');
  qty numeric:=nullif(q->>'quantity','')::numeric; opt record; pref food_places.place_preferences%ROWTYPE;
BEGIN
  IF op IN ('preference','preference.grant','preference.revoke') THEN
    PERFORM food_places.require_access(h,place,'place','read');
    PERFORM pg_advisory_xact_lock(hashtextextended('preference:'||place::text||actor::text,0));
    SELECT * INTO pref FROM food_places.place_preferences WHERE place_id=place AND account_id=actor FOR UPDATE;
    IF op='preference' THEN
      IF target IS NULL AND pref.id IS NULL THEN
        target:=gen_random_uuid();
        INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES(target,'M03','place_preference',actor);
        INSERT INTO food_places.place_preferences(id,place_id,account_id,favorite,revisit,note)
          VALUES(target,place,actor,coalesce((q->>'favorite')::boolean,false),(q->>'revisit')::boolean,coalesce(q->>'note',''));
      ELSE
        IF target IS DISTINCT FROM pref.id THEN RAISE EXCEPTION 'stale version' USING ERRCODE='40001'; END IF;
        PERFORM food_places.require_access(h,target,'place_preference','owner',rev);
        UPDATE food_places.place_preferences SET favorite=coalesce((q->>'favorite')::boolean,false),
          revisit=(q->>'revisit')::boolean,note=coalesce(q->>'note','') WHERE id=target;
        UPDATE account_platform.resources SET version=version+1 WHERE id=target;
      END IF;
    ELSE
      IF target IS DISTINCT FROM pref.id OR q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
      END IF;
      PERFORM food_places.require_access(h,target,'place_preference',
        CASE WHEN op='preference.grant' THEN 'owner' ELSE 'revoke' END,rev);
      IF op='preference.grant' THEN
        SELECT * INTO opt FROM app_internal.resource_sharing_options(h,target)
          WHERE role='viewer' AND space_id=(q->>'space')::uuid AND recipient_id=(q->>'recipient')::uuid;
        IF NOT FOUND THEN RAISE EXCEPTION 'sharing denied' USING ERRCODE='42501'; END IF;
        PERFORM app_internal.issue_resource_grant(h,gen_random_uuid(),target,opt.space_id,opt.recipient_id,'viewer',rev,true);
      ELSE
        PERFORM app_internal.revoke_resource_grant(h,gen_random_uuid(),target,(q->>'grant')::uuid,rev,true);
      END IF;
    END IF;
    RETURN target;
  END IF;
  IF op IN ('dish','dish.archive','dish.preference') THEN
    PERFORM food_places.require_access(h,place,'place',CASE WHEN op='dish.preference' THEN 'read' ELSE 'edit' END);
    IF op='dish.preference' THEN
      IF NOT EXISTS(SELECT FROM food_places.dishes WHERE id=dish AND place_id=place AND NOT archived) THEN
        RAISE EXCEPTION 'dish unavailable' USING ERRCODE='42501'; END IF;
      INSERT INTO food_places.dish_preferences(dish_id,account_id,want_to_try,favorite)
        VALUES(dish,actor,coalesce((q->>'want')::boolean,false),coalesce((q->>'favorite')::boolean,false))
        ON CONFLICT(dish_id,account_id) DO UPDATE SET want_to_try=excluded.want_to_try,favorite=excluded.favorite;
      RETURN dish;
    END IF;
    IF op='dish.archive' THEN
      IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023'; END IF;
      UPDATE food_places.dishes SET archived=true,version=version+1 WHERE id=target AND place_id=place AND version=rev;
      IF NOT FOUND THEN RAISE EXCEPTION 'stale version' USING ERRCODE='40001'; END IF;
      RETURN target;
    END IF;
    IF target IS NULL THEN
      INSERT INTO food_places.dishes(place_id,name,kind,notes,reference_price,currency)
        VALUES(place,btrim(q->>'name'),q->>'kind',coalesce(q->>'notes',''),price,curr) RETURNING id INTO target;
    ELSE
      UPDATE food_places.dishes SET name=btrim(q->>'name'),kind=q->>'kind',notes=coalesce(q->>'notes',''),
        reference_price=price,currency=curr,version=version+1
        WHERE id=target AND place_id=place AND version=rev AND NOT archived;
      IF NOT FOUND THEN RAISE EXCEPTION 'stale version' USING ERRCODE='40001'; END IF;
    END IF;
    RETURN target;
  END IF;
  IF op IN ('item','item.remove','item.review') THEN
    PERFORM food_places.require_access(h,visit,'visit',CASE WHEN op='item.review' THEN 'read' ELSE 'edit' END);
    IF dish IS NOT NULL AND NOT EXISTS(SELECT FROM food_places.dishes d JOIN food_places.visits v
      ON v.place_id=d.place_id WHERE d.id=dish AND v.id=visit AND NOT d.archived) THEN
      RAISE EXCEPTION 'dish unavailable' USING ERRCODE='42501'; END IF;
    IF op='item.review' THEN
      IF NOT EXISTS(SELECT FROM food_places.visit_items i JOIN food_places.visit_participants p ON p.visit_id=i.visit_id
        WHERE i.id=target AND i.visit_id=visit AND NOT i.archived AND p.account_id=actor AND p.state='confirmed') THEN
        RAISE EXCEPTION 'item unavailable' USING ERRCODE='42501'; END IF;
      IF q->>'rating' IS NOT NULL AND ((q->>'rating')::numeric NOT BETWEEN 1 AND 5 OR mod((q->>'rating')::numeric*2,1)<>0) THEN
        RAISE EXCEPTION 'invalid rating' USING ERRCODE='22023'; END IF;
      INSERT INTO food_places.dish_reviews(item_id,reviewer_id,rating,notes)
        VALUES(target,actor,(q->>'rating')::numeric,coalesce(q->>'notes',''))
        ON CONFLICT(item_id,reviewer_id) DO UPDATE SET rating=excluded.rating,notes=excluded.notes;
      RETURN target;
    END IF;
    IF op='item.remove' THEN
      UPDATE food_places.visit_items SET archived=true,version=version+1 WHERE id=target AND visit_id=visit AND version=rev;
      IF NOT FOUND THEN RAISE EXCEPTION 'stale version' USING ERRCODE='40001'; END IF;
      RETURN target;
    END IF;
    IF target IS NULL THEN
      INSERT INTO food_places.visit_items(visit_id,dish_id,label,quantity,observed_price,currency)
        VALUES(visit,dish,btrim(q->>'label'),qty,price,curr) RETURNING id INTO target;
    ELSE
      UPDATE food_places.visit_items SET label=btrim(q->>'label'),quantity=qty,observed_price=price,
        currency=curr,version=version+1 WHERE id=target AND visit_id=visit AND version=rev AND NOT archived;
      IF NOT FOUND THEN RAISE EXCEPTION 'stale version' USING ERRCODE='40001'; END IF;
    END IF;
    RETURN target;
  END IF;
  RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;
REVOKE ALL ON FUNCTION food_places.change_menu(text,uuid,jsonb) FROM PUBLIC;
