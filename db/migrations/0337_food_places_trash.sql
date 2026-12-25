-- Shared Trash Center transitions for M03. External resources remain independent.
CREATE FUNCTION food_places.trash_impact(h text,target uuid,target_kind text)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF target_kind NOT IN ('place','visit','collection') OR NOT EXISTS(
    SELECT FROM account_platform.resources r WHERE r.id=target AND r.module='M03'
      AND r.kind=target_kind AND r.owner_id=app_internal.session_actor(h) AND r.deleted_at IS NULL
  ) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object(
    'visits', (SELECT count(*) FROM food_places.visits v WHERE target_kind='place' AND v.place_id=target
      AND app_internal.can_read_resource(h,v.id)),
    'plans', (SELECT count(*) FROM food_places.date_plans p WHERE target_kind='place' AND p.primary_place_id=target
      AND app_internal.can_read_resource(h,p.id)),
    'collections', (SELECT count(*) FROM food_places.collection_entries e WHERE target_kind='place' AND e.place_id=target
      AND app_internal.can_read_resource(h,e.collection_id)),
    'media', (SELECT count(*) FROM media_library.media_usage_links u WHERE u.consumer_resource_id=target
      AND u.consumer_module='M03' AND u.revoked_at IS NULL AND app_internal.can_read_resource(h,u.media_id)),
    'diaries', (SELECT count(*) FROM food_places.diary_links l WHERE l.visit_id=target
      AND app_internal.can_read_resource(h,l.diary_id)),
    'trips', (SELECT count(DISTINCT s.trip_id) FROM travel_planner.trip_stops s WHERE target_kind='place'
      AND s.place_id=target AND app_internal.can_read_resource(h,s.trip_id)),
    'expenses', (SELECT count(*) FROM budget_savings.expense_sources e WHERE e.source_id=target
      AND app_internal.can_read_resource(h,e.expense_id)));
END $$;

CREATE FUNCTION app_internal.apply_food_places_trash_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE r account_platform.resources%ROWTYPE; command uuid:=gen_random_uuid(); rev bigint;
BEGIN
  IF OLD.state=NEW.state THEN RETURN NEW; END IF;
  SELECT * INTO r FROM account_platform.resources WHERE id=OLD.source_id AND module='M03'
    AND kind=OLD.source_type AND owner_id=OLD.owner_id AND deleted_at IS NOT NULL FOR UPDATE;
  IF NOT FOUND OR OLD.state<>'trashed' THEN
    RAISE EXCEPTION 'place recovery unavailable' USING ERRCODE='23505'; END IF;
  IF NEW.state='restored' THEN
    IF OLD.expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'restore expired' USING ERRCODE='23505'; END IF;
    UPDATE account_platform.resources SET deleted_at=NULL,version=version+1
      WHERE id=OLD.source_id RETURNING version INTO rev;
  ELSIF NEW.state='purged' THEN
    -- Keep an unsearchable identity tombstone for independent references.
    IF OLD.source_type='place' THEN
      UPDATE food_places.places SET name='Đã xóa',categories=ARRAY['other'],tags='{}',
        details='{}',is_archived=true,updated_at=clock_timestamp() WHERE id=OLD.source_id;
      UPDATE food_places.visit_items SET dish_id=NULL WHERE dish_id IN
        (SELECT id FROM food_places.dishes WHERE place_id=OLD.source_id);
      DELETE FROM food_places.dish_preferences WHERE dish_id IN
        (SELECT id FROM food_places.dishes WHERE place_id=OLD.source_id);
      DELETE FROM food_places.dishes WHERE place_id=OLD.source_id;
      DELETE FROM food_places.place_covers WHERE place_id=OLD.source_id;
    ELSIF OLD.source_type='visit' THEN
      UPDATE food_places.visits SET notes='',activity='',visited_time=NULL,visited_on=DATE '1900-01-01',
        plan_id=NULL,updated_at=clock_timestamp()
        WHERE id=OLD.source_id;
      UPDATE food_places.visit_items SET label='Đã xóa',dish_id=NULL,quantity=NULL,
        observed_price=NULL,currency=NULL,archived=true WHERE visit_id=OLD.source_id;
      DELETE FROM food_places.visit_participants WHERE visit_id=OLD.source_id;
      DELETE FROM food_places.diary_links WHERE visit_id=OLD.source_id;
    ELSIF OLD.source_type='collection' THEN
      UPDATE food_places.collections SET name='Đã xóa',description='',is_archived=true WHERE id=OLD.source_id;
      DELETE FROM food_places.collection_entries WHERE collection_id=OLD.source_id;
    END IF;
    UPDATE account_platform.trashed_items SET title_key='Đã xóa' WHERE id=OLD.id;
    UPDATE account_platform.resources SET version=version+1 WHERE id=OLD.source_id RETURNING version INTO rev;
  ELSE RAISE EXCEPTION 'invalid trash transition' USING ERRCODE='23505'; END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(OLD.owner_id,command,'M03','trash.'||NEW.state,
      encode(sha256(convert_to(jsonb_build_array(OLD.id,NEW.state)::text,'UTF8')),'hex'),OLD.source_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),OLD.owner_id,command,'M03','trash.'||NEW.state,OLD.source_id);
  RETURN NEW;
END $$;
CREATE TRIGGER trashed_items_apply_food_places_transition AFTER UPDATE OF state ON account_platform.trashed_items
  FOR EACH ROW WHEN (OLD.source_module='M03' AND OLD.source_type IN ('place','visit','collection'))
  EXECUTE FUNCTION app_internal.apply_food_places_trash_transition();

INSERT INTO account_platform.trashed_items(owner_id,source_module,source_type,source_id,title_key,trashed_at,expires_at)
SELECT r.owner_id,'M03',r.kind,r.id,coalesce(c.name,'Lần ghé'),r.deleted_at,r.deleted_at+interval '30 days'
FROM account_platform.resources r LEFT JOIN food_places.collections c ON c.id=r.id
WHERE r.module='M03' AND r.kind IN ('place','visit','collection') AND r.deleted_at IS NOT NULL
  AND NOT EXISTS(SELECT FROM account_platform.trashed_items t WHERE t.source_id=r.id AND t.state='trashed');

ALTER FUNCTION app_internal.write_food_places(text,uuid,jsonb) RENAME TO write_food_places_integrations;
CREATE OR REPLACE FUNCTION app_internal.read_food_places(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF q->>'view'='trash_impact' THEN RETURN food_places.trash_impact(h,(q->>'target')::uuid,q->>'kind'); END IF;
  IF q->>'view' IN ('trip_options','expenses','expense_options') THEN RETURN food_places.read_integrations(h,q); END IF;
  IF q->>'view'='references' THEN RETURN food_places.read_references(h,q); END IF;
  IF q->>'view'='discover' THEN RETURN food_places.discover(h,q); END IF;
  IF q->>'view'='menu' THEN RETURN food_places.read_menu(h,q); END IF;
  RETURN app_internal.read_food_places_reviews(h,q);
END $$;
CREATE FUNCTION app_internal.write_food_places(h text,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); op text:=q->>'op'; target uuid:=(q->>'id')::uuid;
  target_kind text; item uuid; prior app_internal.command_receipts%ROWTYPE;
  fingerprint text:=encode(sha256(convert_to(q::text,'UTF8')),'hex'); title text;
BEGIN
  IF coalesce(op,'') NOT IN ('place.trash','visit.delete','list.trash','list.restore') THEN
    RETURN app_internal.write_food_places_integrations(h,cmd,q);
  END IF;
  target_kind:=CASE op WHEN 'place.trash' THEN 'place' WHEN 'visit.delete' THEN 'visit' ELSE 'collection' END;
  IF actor IS NULL OR cmd IS NULL OR target IS NULL OR q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
    RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('places:'||actor::text||cmd::text,0));
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M03' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'different command' USING ERRCODE='40001'; END IF;
    IF NOT EXISTS(SELECT FROM account_platform.resources WHERE id=target AND owner_id=actor AND module='M03') THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    RETURN prior.result_ref;
  END IF;
  IF op='list.restore' THEN
    SELECT t.id INTO item FROM account_platform.trashed_items t JOIN account_platform.resources r ON r.id=t.source_id
      WHERE t.source_id=target AND t.source_module='M03' AND t.source_type=target_kind AND t.owner_id=actor
        AND t.state='trashed' AND r.version=(q->>'version')::bigint FOR UPDATE OF t,r;
    IF NOT FOUND THEN RAISE EXCEPTION 'restore unavailable' USING ERRCODE='42501'; END IF;
    UPDATE account_platform.trashed_items SET state='restored' WHERE id=item;
  ELSE
    PERFORM food_places.require_access(h,target,target_kind,'owner',(q->>'version')::bigint);
    title:=CASE target_kind WHEN 'place' THEN (SELECT name FROM food_places.places WHERE id=target)
      WHEN 'collection' THEN (SELECT name FROM food_places.collections WHERE id=target)
      ELSE (SELECT 'Lần ghé '||visited_on::text FROM food_places.visits WHERE id=target) END;
    INSERT INTO account_platform.trashed_items(owner_id,space_id,source_module,source_type,source_id,title_key)
      SELECT actor,(SELECT space_id FROM account_platform.resource_grants WHERE resource_id=target
        AND revoked_at IS NULL LIMIT 1),'M03',target_kind,target,title RETURNING id INTO item;
    UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp()
      WHERE resource_id=target AND revoked_at IS NULL;
    UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=target;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M03',op,fingerprint,target);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,'M03',op,target);
  RETURN target;
EXCEPTION WHEN data_exception OR not_null_violation THEN
  RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;
REVOKE ALL ON FUNCTION food_places.trash_impact(text,uuid,text),
  app_internal.apply_food_places_trash_transition(),app_internal.write_food_places_integrations(text,uuid,jsonb),
  app_internal.write_food_places(text,uuid,jsonb) FROM PUBLIC;
DO $runtime$ BEGIN
  IF EXISTS(SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.write_food_places_integrations(text,uuid,jsonb) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.write_food_places(text,uuid,jsonb) TO ourspace_runtime;
  END IF;
END $runtime$;
