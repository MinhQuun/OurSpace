-- D15 and M01 references. Media stays in M02; Diary stays in M01.
CREATE TABLE food_places.diary_links (
  visit_id uuid NOT NULL REFERENCES food_places.visits(id),
  diary_id uuid NOT NULL REFERENCES account_platform.resources(id),
  linked_by uuid NOT NULL REFERENCES account_platform.accounts(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(visit_id,diary_id)
);
CREATE TABLE food_places.place_covers (
  place_id uuid PRIMARY KEY REFERENCES food_places.places(id),
  usage_id uuid NOT NULL REFERENCES media_library.media_usage_links(id)
);
ALTER TABLE food_places.place_covers ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.place_covers FORCE ROW LEVEL SECURITY;
REVOKE ALL ON food_places.place_covers FROM PUBLIC;
ALTER TABLE food_places.diary_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.diary_links FORCE ROW LEVEL SECURITY;
REVOKE ALL ON food_places.diary_links FROM PUBLIC;

CREATE FUNCTION food_places.read_references(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE target uuid:=(q->>'target')::uuid; target_kind text:=q->>'kind'; result jsonb;
BEGIN
  IF target_kind NOT IN ('place','visit') OR NOT EXISTS(SELECT FROM account_platform.resources
    WHERE id=target AND module='M03' AND resources.kind=target_kind AND deleted_at IS NULL)
    OR NOT app_internal.can_read_resource(h,target) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  SELECT jsonb_build_object('media',coalesce((
    SELECT jsonb_agg(CASE WHEN app_internal.can_read_resource(h,u.media_id)
      AND m.id IS NOT NULL THEN jsonb_build_object('id',u.id,'media',m.id,'title',m.title,
        'variant',u.variant_id,'mime',m.mime_type,'cover',EXISTS(
          SELECT FROM food_places.place_covers c WHERE c.place_id=target AND c.usage_id=u.id))
      ELSE jsonb_build_object('id',u.id,'unavailable',true) END ORDER BY u.created_at,u.id)
    FROM media_library.media_usage_links u LEFT JOIN media_library.media m ON m.id=u.media_id
    WHERE u.consumer_module='M03' AND u.consumer_resource_id=target AND u.placement_id=target
      AND u.usage_type=target_kind AND u.revoked_at IS NULL),'[]'),
    'diaries',coalesce((SELECT jsonb_agg(jsonb_build_object('id',d.id,'title',d.title,'date',d.event_date)
      ORDER BY d.event_date DESC,d.id) FROM food_places.diary_links l
      CROSS JOIN LATERAL app_internal.read_diary_entry(h,l.diary_id) d
      WHERE l.visit_id=target AND target_kind='visit'),'[]')) INTO result;
  RETURN result;
END $$;

CREATE FUNCTION food_places.change_references(h text,actor uuid,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE op text:=q->>'op'; target uuid:=(q->>'target')::uuid; kind text:=q->>'kind';
  result uuid; source uuid; usage_id uuid; media_id uuid; variant uuid;
BEGIN
  IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb OR kind NOT IN ('place','visit') THEN
    RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023';
  END IF;
  PERFORM food_places.require_access(h,target,kind,'edit');
  IF op='media.attach' THEN
    media_id:=(q->>'media')::uuid; variant:=nullif(q->>'variant','')::uuid;
    -- A shared consumer needs a source that each current recipient can open.
    IF EXISTS(SELECT FROM account_platform.resources c
      CROSS JOIN LATERAL (
        SELECT c.owner_id AS account_id UNION
        SELECT g.grantee_id FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
        WHERE g.resource_id=target AND g.revoked_at IS NULL
      ) audience
      WHERE c.id=target AND NOT EXISTS(
        SELECT FROM account_platform.resources m WHERE m.id=media_id AND m.deleted_at IS NULL
          AND (m.owner_id=audience.account_id OR EXISTS(
            SELECT FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s
              ON s.id=g.space_id AND s.state='active' WHERE g.resource_id=m.id
              AND g.grantee_id=audience.account_id AND g.revoked_at IS NULL)))) THEN
      RAISE EXCEPTION 'media sharing denied' USING ERRCODE='42501';
    END IF;
    RETURN app_internal.register_media_usage_link(h,gen_random_uuid(),media_id,variant,
      'M03',target,target,kind,true);
  ELSIF op='media.unlink' THEN
    DELETE FROM food_places.place_covers c WHERE c.place_id=target AND c.usage_id=(q->>'usage')::uuid;
    RETURN app_internal.revoke_media_usage_link_by_consumer(h,gen_random_uuid(),
      (q->>'usage')::uuid,'M03',target,target,true);
  ELSIF op='media.cover' AND kind='place' THEN
    usage_id:=(q->>'usage')::uuid;
    IF NOT EXISTS(SELECT FROM media_library.media_usage_links u WHERE u.id=usage_id
      AND u.consumer_module='M03' AND u.consumer_resource_id=target
      AND u.placement_id=target AND u.usage_type='place' AND u.revoked_at IS NULL
      AND app_internal.can_read_resource(h,u.media_id)) THEN
      RAISE EXCEPTION 'media unavailable' USING ERRCODE='42501';
    END IF;
    INSERT INTO food_places.place_covers(place_id,usage_id) VALUES(target,usage_id)
      ON CONFLICT(place_id) DO UPDATE SET usage_id=excluded.usage_id;
    RETURN usage_id;
  ELSIF op IN ('diary.create','diary.link','diary.unlink') AND kind='visit' THEN
    IF op='diary.create' THEN
      source:=app_internal.create_diary_entry_with_metadata(h,gen_random_uuid(),
        (q->>'date')::date,q->>'title',coalesce(q->>'body',''),NULL,'{}'::text[]);
    ELSE
      source:=(q->>'diary')::uuid;
    END IF;
    IF NOT EXISTS(SELECT FROM app_internal.read_diary_entry(h,source)) THEN
      RAISE EXCEPTION 'diary unavailable' USING ERRCODE='42501';
    END IF;
    IF op='diary.unlink' THEN
      DELETE FROM food_places.diary_links WHERE visit_id=target AND diary_id=source;
    ELSE
      INSERT INTO food_places.diary_links(visit_id,diary_id,linked_by)
        VALUES(target,source,actor) ON CONFLICT DO NOTHING;
    END IF;
    RETURN source;
  END IF;
  RAISE EXCEPTION 'invalid reference' USING ERRCODE='22023';
END $$;

ALTER FUNCTION app_internal.write_food_places(text,uuid,jsonb) RENAME TO write_food_places_menu;
CREATE OR REPLACE FUNCTION app_internal.read_food_places(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF q->>'view'='references' THEN RETURN food_places.read_references(h,q); END IF;
  IF q->>'view'='discover' THEN RETURN food_places.discover(h,q); END IF;
  IF q->>'view'='menu' THEN RETURN food_places.read_menu(h,q); END IF;
  RETURN app_internal.read_food_places_reviews(h,q);
END $$;
CREATE FUNCTION app_internal.write_food_places(h text,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); target uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text:=encode(sha256(convert_to(q::text,'UTF8')),'hex');
BEGIN
  IF coalesce(q->>'op','') NOT IN ('media.attach','media.unlink','media.cover','diary.create','diary.link','diary.unlink') THEN
    RETURN app_internal.write_food_places_menu(h,cmd,q);
  END IF;
  IF actor IS NULL OR cmd IS NULL OR octet_length(q::text)>32768 THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('places:'||actor::text||cmd::text,0));
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M03' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'different command' USING ERRCODE='40001'; END IF;
    PERFORM food_places.require_access(h,(q->>'target')::uuid,q->>'kind','edit');
    RETURN prior.result_ref;
  END IF;
  target:=food_places.change_references(h,actor,cmd,q);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M03',q->>'op',fingerprint,target);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,'M03',q->>'op',(q->>'target')::uuid);
  RETURN target;
EXCEPTION WHEN data_exception OR check_violation OR not_null_violation THEN
  RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;
REVOKE ALL ON FUNCTION food_places.read_references(text,jsonb),
  food_places.change_references(text,uuid,uuid,jsonb),
  app_internal.write_food_places(text,uuid,jsonb),app_internal.write_food_places_menu(text,uuid,jsonb) FROM PUBLIC;
DO $runtime$ BEGIN
  IF EXISTS(SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.write_food_places_menu(text,uuid,jsonb) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.write_food_places(text,uuid,jsonb) TO ourspace_runtime;
  END IF;
END $runtime$;
