-- M06 D16. Extend M02 registration and unlink with one consumer type.
-- Keep the checks, audit, command receipts and outbox from 0194/0198.
ALTER TABLE media_library.media_usage_links
  DROP CONSTRAINT media_usage_links_consumer_module_check,
  ADD CONSTRAINT media_usage_links_consumer_module_check
    CHECK (consumer_module IN ('M01','M03','M04','M05','M06','M08','M10')),
  DROP CONSTRAINT media_usage_links_usage_type_check,
  ADD CONSTRAINT media_usage_links_usage_type_check CHECK (usage_type IN (
    'photobook_page','diary_entry','place','visit','date_plan','trip','activity',
    'trip_recap','event','anniversary','moment','capsule','avatar','cover','inspiration'
  ));

CREATE OR REPLACE FUNCTION app_internal.register_media_usage_link(
  p_session_hash text,
  p_command_id uuid,
  p_media_id uuid,
  p_variant_id uuid,
  p_consumer_module text,
  p_consumer_resource_id uuid,
  p_placement_id uuid,
  p_usage_type text,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  media_owner uuid;
  resolved_consumer_module text;
  prior app_internal.command_receipts%ROWTYPE;
  usage_id uuid;
  fingerprint text;
  expected_module text;
  created boolean:=false;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command_id IS NULL OR p_media_id IS NULL
    OR p_consumer_module IS NULL OR p_consumer_resource_id IS NULL OR p_placement_id IS NULL
    OR p_usage_type IS NULL OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid media usage link' USING ERRCODE='22023';
  END IF;

  expected_module:=CASE p_usage_type
    WHEN 'photobook_page' THEN 'M01'
    WHEN 'diary_entry' THEN 'M01'
    WHEN 'place' THEN 'M03'
    WHEN 'visit' THEN 'M03'
    WHEN 'date_plan' THEN 'M03'
    WHEN 'trip' THEN 'M04'
    WHEN 'activity' THEN 'M04'
    WHEN 'trip_recap' THEN 'M04'
    WHEN 'event' THEN 'M05'
    WHEN 'anniversary' THEN 'M05'
    WHEN 'inspiration' THEN 'M06'
    WHEN 'moment' THEN 'M08'
    WHEN 'capsule' THEN 'M08'
    WHEN 'avatar' THEN 'M10'
    WHEN 'cover' THEN 'M10'
    ELSE NULL
  END;
  IF expected_module IS NULL OR expected_module<>p_consumer_module THEN
    RAISE EXCEPTION 'invalid media usage target' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command_id::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_media_id,p_variant_id,p_consumer_module,p_consumer_resource_id,p_placement_id,p_usage_type,p_confirmed
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command_id;
  IF FOUND THEN
    IF prior.module<>'M02' OR prior.action<>'media.usage.link' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'media usage command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT r.owner_id INTO media_owner
    FROM media_library.media m JOIN account_platform.resources r ON r.id=m.id
    WHERE m.id=p_media_id AND r.module='M02' AND r.kind='media'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
      AND app_internal.can_read_resource(p_session_hash,m.id)
    FOR SHARE OF r;
  IF NOT FOUND THEN RAISE EXCEPTION 'media usage source denied' USING ERRCODE='42501'; END IF;
  IF p_variant_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM media_library.media_variants v
    WHERE v.id=p_variant_id AND v.media_id=p_media_id AND v.state='ready'
  ) THEN
    RAISE EXCEPTION 'media usage variant unavailable' USING ERRCODE='22023';
  END IF;

  SELECT r.module INTO resolved_consumer_module FROM account_platform.resources r
    WHERE r.id=p_consumer_resource_id AND r.module=p_consumer_module
      AND r.deleted_at IS NULL AND r.access_mode='standard'
      AND app_internal.can_write_media_usage_consumer(
        p_session_hash,p_consumer_module,p_consumer_resource_id
      )
    FOR SHARE OF r;
  IF NOT FOUND THEN RAISE EXCEPTION 'media usage consumer denied' USING ERRCODE='42501'; END IF;

  SELECT id INTO usage_id FROM media_library.media_usage_links
    WHERE media_library.media_usage_links.media_id=p_media_id
      AND media_library.media_usage_links.variant_id IS NOT DISTINCT FROM p_variant_id
      AND media_library.media_usage_links.consumer_module=p_consumer_module
      AND media_library.media_usage_links.consumer_resource_id=p_consumer_resource_id
      AND media_library.media_usage_links.placement_id=p_placement_id
      AND media_library.media_usage_links.usage_type=p_usage_type
      AND media_library.media_usage_links.revoked_at IS NULL
    FOR UPDATE;
  IF NOT FOUND THEN
    usage_id:=gen_random_uuid();
    INSERT INTO media_library.media_usage_links(
      id,media_id,variant_id,consumer_module,consumer_resource_id,placement_id,usage_type,created_by
    ) VALUES (
      usage_id,p_media_id,p_variant_id,p_consumer_module,p_consumer_resource_id,
      p_placement_id,p_usage_type,actor
    );
    created:=true;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command_id,'M02','media.usage.link',fingerprint,usage_id);
  IF created THEN
    INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
      VALUES(gen_random_uuid(),actor,p_command_id,'M02','media.usage.link',p_media_id);
    INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
      VALUES(gen_random_uuid(),actor,p_command_id,'M02',usage_id,1,'media.usage.linked');
  END IF;
  RETURN usage_id;
END;
$function$;

CREATE OR REPLACE FUNCTION app_internal.revoke_media_usage_link_by_consumer(
  p_session_hash text,
  p_command_id uuid,
  p_usage_id uuid,
  p_consumer_module text,
  p_consumer_resource_id uuid,
  p_placement_id uuid,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  usage_row media_library.media_usage_links%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command_id IS NULL OR p_usage_id IS NULL
    OR p_consumer_module NOT IN ('M01','M03','M04','M05','M06','M08','M10')
    OR p_consumer_resource_id IS NULL OR p_placement_id IS NULL
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid consumer media usage unlink' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command_id::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_usage_id,p_consumer_module,p_consumer_resource_id,p_placement_id,p_confirmed
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command_id;
  IF FOUND THEN
    IF prior.module<>'M02' OR prior.action<>'media.usage.consumer.unlink'
      OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'consumer media usage unlink conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT u.* INTO usage_row FROM media_library.media_usage_links u
    WHERE u.id=p_usage_id AND u.consumer_module=p_consumer_module
      AND u.consumer_resource_id=p_consumer_resource_id AND u.placement_id=p_placement_id
      AND u.revoked_at IS NULL FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.can_write_media_usage_consumer(
    p_session_hash,p_consumer_module,p_consumer_resource_id
  ) THEN
    RAISE EXCEPTION 'consumer media usage unlink denied' USING ERRCODE='42501';
  END IF;

  UPDATE media_library.media_usage_links SET revoked_at=clock_timestamp(),revoked_by=actor
    WHERE id=usage_row.id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command_id,'M02','media.usage.consumer.unlink',fingerprint,usage_row.id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command_id,'M02','media.usage.consumer.unlink',usage_row.media_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command_id,'M02',usage_row.id,1,'media.usage.unlinked');
  RETURN usage_row.id;
END;
$function$;

CREATE TABLE bucket_list.pins (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  item_id uuid NOT NULL REFERENCES bucket_list.items(id),
  evidence_for uuid REFERENCES bucket_list.achievements(id) ON DELETE CASCADE,
  creator uuid NOT NULL REFERENCES account_platform.accounts(id),
  kind text NOT NULL CHECK(kind IN ('media','diary','book','surprise','capsule','place','visit','trip','note','url')),
  source_id uuid,
  usage_id uuid,
  description text NOT NULL CHECK(length(description)<=1000),
  url text CHECK(length(url)<=2048 AND url ~ '^https?://[a-zA-Z0-9.-]+(:[0-9]+)?([/?#][^[:space:]]*)?$'),
  position bigint NOT NULL,
  cover boolean NOT NULL DEFAULT false,
  revision bigint NOT NULL DEFAULT 1,
  CHECK((kind IN ('note','url'))=(source_id IS NULL)),
  CHECK((kind='media')=(usage_id IS NOT NULL)),
  CHECK((kind='url')=(url IS NOT NULL)),
  CHECK(kind<>'note' OR btrim(description)<>''),
  CHECK(NOT cover OR (kind='media' AND evidence_for IS NULL))
);
ALTER TABLE bucket_list.pins ENABLE ROW LEVEL SECURITY;
ALTER TABLE bucket_list.pins FORCE ROW LEVEL SECURITY;
REVOKE ALL ON bucket_list.pins FROM PUBLIC;
CREATE UNIQUE INDEX pin_cover ON bucket_list.pins(item_id) WHERE cover;
CREATE INDEX pins_order ON bucket_list.pins(item_id,evidence_for,position);
CREATE UNIQUE INDEX pins_identity ON bucket_list.pins(item_id,coalesce(evidence_for,item_id),kind,source_id);

-- Read the published projection for a viewer, never draft pages. M08
-- eligibility is read-only here: viewing a board cannot trigger a reveal.
CREATE FUNCTION bucket_list.board_source(h text,k text,src uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  title_value text;
  mime text;
BEGIN
  IF k IN ('note','url') THEN RETURN '{}'::jsonb; END IF;
  IF k='capsule' THEN
    SELECT c.title INTO title_value FROM app_internal.available_time_capsules(h,src) a
      JOIN special_moments.time_capsules c ON c.id=a.id WHERE a.opened;
  ELSIF NOT app_internal.can_read_resource(h,src) THEN RETURN NULL;
  ELSIF k='surprise' THEN
    SELECT s.title INTO title_value FROM special_moments.secret_surprises s
      WHERE s.id=src AND s.state='revealed' AND s.revealed_at IS NOT NULL
        AND s.reveal_at<=statement_timestamp();
  ELSIF k='media' THEN
    SELECT coalesce(nullif(m.title,''),'Tư liệu'),m.mime_type INTO title_value,mime
      FROM media_library.media m WHERE m.id=src;
  ELSIF k='diary' THEN
    SELECT coalesce(nullif(d->>'title',''),'Nhật ký') INTO title_value
      FROM app_internal.browse_diary(h,jsonb_build_object('entryId',src,'status','active')) d
      WHERE d->>'id'=src::text;
  ELSIF k='book' THEN
    SELECT b.title INTO title_value FROM app_internal.read_photobook(h,src) b
      WHERE b.status NOT IN ('archived','trashed');
  ELSIF k='trip' THEN
    SELECT title INTO title_value FROM travel_planner.trips WHERE id=src;
  ELSIF k='place' THEN
    SELECT name INTO title_value FROM food_places.places WHERE id=src;
  ELSIF k='visit' THEN
    SELECT 'Lần ghé '||visited_on::text INTO title_value FROM food_places.visits
      WHERE id=src AND app_internal.can_read_resource(h,place_id);
  END IF;
  IF title_value IS NULL THEN RETURN NULL; END IF;
  RETURN jsonb_strip_nulls(jsonb_build_object('source',src,'title',title_value,'mime',mime));
END $$;

CREATE FUNCTION bucket_list.board_options(h text,k text)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT coalesce(jsonb_agg(v ORDER BY v->>'title',v->>'source') FILTER(WHERE v IS NOT NULL),'[]')
  FROM (
    SELECT bucket_list.board_source(h,k,r.id) v FROM account_platform.resources r
    WHERE r.deleted_at IS NULL AND (r.module,r.kind) IN (
      SELECT m,t FROM (VALUES ('M01','diary_entry','diary'),('M01','photobook','book'),
        ('M03','place','place'),('M03','visit','visit'),('M04','trip','trip'),
        ('M08','surprise','surprise'),('M08','time_capsule','capsule')) x(m,t,kind)
        WHERE x.kind=k)
  ) choices
$$;

CREATE FUNCTION bucket_list.board_pin(h text,p bucket_list.pins)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE src jsonb;
BEGIN
  IF NOT app_internal.can_read_resource(h,p.item_id) THEN RETURN NULL; END IF;
  IF p.kind<>'media' OR EXISTS(SELECT FROM media_library.media_usage_links u
    WHERE u.id=p.usage_id AND u.media_id=p.source_id AND u.placement_id=p.id
      AND u.consumer_resource_id=p.item_id AND u.consumer_module='M06' AND u.revoked_at IS NULL)
  THEN src:=bucket_list.board_source(h,p.kind,p.source_id); END IF;
  IF src IS NULL THEN
    IF p.creator<>app_internal.session_actor(h) THEN RETURN NULL; END IF;
    RETURN jsonb_build_object('id',p.id,'revision',p.revision,'unavailable',true,'evidence',p.evidence_for);
  END IF;
  RETURN src||jsonb_build_object('id',p.id,'kind',p.kind,'revision',p.revision,
    'description',p.description,'url',p.url,'cover',p.cover,'evidence',p.evidence_for);
END $$;

CREATE FUNCTION bucket_list.board(h text,target uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  WITH visible AS MATERIALIZED (
    SELECT p.position,p.id,bucket_list.board_pin(h,p) v
    FROM bucket_list.pins p WHERE p.item_id=target
  )
  SELECT coalesce(jsonb_agg(v ORDER BY position,id) FILTER(WHERE v IS NOT NULL),'[]') FROM visible
$$;

CREATE FUNCTION bucket_list.unlink_pin(h text,p bucket_list.pins)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF p.kind='media' AND EXISTS(SELECT FROM media_library.media_usage_links
    WHERE id=p.usage_id AND revoked_at IS NULL) THEN
    PERFORM app_internal.revoke_media_usage_link_by_consumer(h,gen_random_uuid(),
      p.usage_id,'M06',p.item_id,p.id,true);
  END IF;
END $$;

-- A shared item version or history entry for each invisible pin would
-- disclose the number of private attachments. Use per-pin revisions instead.
CREATE FUNCTION bucket_list.change_board(h text,actor uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  op text:=q->>'op';
  item_key uuid:=(q->>'id')::uuid;
  r account_platform.resources;
  p bucket_list.pins;
  other bucket_list.pins;
  evidence uuid:=(q->>'evidence')::uuid;
  k text:=q->>'kind';
  src uuid:=(q->>'source')::uuid;
  descr text:=btrim(coalesce(q->>'description',''));
  location text:=nullif(btrim(q->>'url'),'');
  projection jsonb;
BEGIN
  r:=bucket_list.require_item_access(h,item_key,'edit');
  IF r.version IS DISTINCT FROM (q->>'version')::bigint THEN
    RAISE EXCEPTION 'conflict' USING ERRCODE='40001'; END IF;
  IF EXISTS(SELECT FROM bucket_list.items WHERE id=item_key AND is_archived)
    OR (evidence IS NOT NULL AND NOT EXISTS(SELECT FROM bucket_list.achievements
      WHERE id=evidence AND (goal_id=item_key OR wish_id=item_key)))
    THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF op='pin.add' THEN
    IF k IS NULL OR (k NOT IN ('note','url') AND src IS NULL)
      OR bucket_list.board_source(h,k,src) IS NULL
      THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    p.id:=gen_random_uuid();
    IF k='media' THEN
      p.usage_id:=app_internal.register_media_usage_link(h,gen_random_uuid(),src,NULL,
        'M06',item_key,p.id,'inspiration',true);
    END IF;
    SELECT coalesce(max(position),0)+1 INTO p.position FROM bucket_list.pins WHERE item_id=item_key;
    INSERT INTO bucket_list.pins(id,item_id,evidence_for,creator,kind,source_id,usage_id,description,url,position)
      VALUES(p.id,item_key,evidence,actor,k,src,p.usage_id,descr,location,p.position);
    RETURN item_key;
  END IF;

  SELECT * INTO p FROM bucket_list.pins WHERE item_id=item_key AND id=(q->>'pin')::uuid FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  projection:=bucket_list.board_pin(h,p);
  IF projection IS NULL OR (projection ? 'unavailable' AND op<>'pin.remove') THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF p.revision IS DISTINCT FROM (q->>'revision')::bigint THEN
    RAISE EXCEPTION 'conflict' USING ERRCODE='40001'; END IF;
  IF op='pin.remove' THEN
    PERFORM bucket_list.unlink_pin(h,p);
    DELETE FROM bucket_list.pins WHERE id=p.id;
  ELSIF op='pin.edit' THEN
    UPDATE bucket_list.pins SET description=descr,url=location,revision=revision+1 WHERE id=p.id;
  ELSIF op='pin.cover' AND r.owner_id=actor AND p.kind='media' AND p.evidence_for IS NULL
    AND projection->>'mime' LIKE 'image/%' THEN
    UPDATE bucket_list.pins SET cover=false,revision=revision+1 WHERE item_id=item_key AND cover AND id<>p.id;
    UPDATE bucket_list.pins SET cover=NOT cover,revision=revision+1 WHERE id=p.id;
  ELSIF op='pin.move' THEN
    SELECT * INTO other FROM bucket_list.pins WHERE item_id=item_key AND id=(q->>'other')::uuid
      AND id<>p.id AND evidence_for IS NOT DISTINCT FROM p.evidence_for FOR UPDATE;
    IF NOT FOUND OR bucket_list.board_pin(h,other) IS NULL THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF other.revision IS DISTINCT FROM (q->>'otherRevision')::bigint THEN
      RAISE EXCEPTION 'conflict' USING ERRCODE='40001'; END IF;
    UPDATE bucket_list.pins SET position=CASE WHEN id=p.id THEN other.position ELSE p.position END,
      revision=revision+1 WHERE id IN (p.id,other.id);
  ELSE RAISE EXCEPTION 'invalid pin' USING ERRCODE='22023';
  END IF;
  RETURN item_key;
EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'pin conflict' USING ERRCODE='40001';
END $$;

ALTER FUNCTION bucket_list.change_item(text,uuid,jsonb) RENAME TO change_without_pins;
CREATE FUNCTION bucket_list.change_item(h text,actor uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  p bucket_list.pins;
  item_key uuid:=(q->>'id')::uuid;
BEGIN
  IF q->>'op' LIKE 'pin.%' THEN RETURN bucket_list.change_board(h,actor,q); END IF;
  IF q->>'op'='achievement.delete' THEN
    PERFORM bucket_list.require_item_access(h,item_key,'edit');
    FOR p IN SELECT * FROM bucket_list.pins WHERE item_id=item_key
      AND evidence_for=(q->>'achievement')::uuid LOOP
      PERFORM bucket_list.unlink_pin(h,p);
    END LOOP;
  END IF;
  RETURN bucket_list.change_without_pins(h,actor,q);
END $$;

ALTER FUNCTION bucket_list.project_item(text,jsonb) RENAME TO project_without_pins;
CREATE FUNCTION bucket_list.project_item(h text,entry jsonb)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT bucket_list.project_without_pins(h,entry)||CASE WHEN entry ? 'deleted'
    THEN '{}'::jsonb ELSE jsonb_build_object('pins',bucket_list.board(h,(entry->>'id')::uuid)) END
$$;

CREATE OR REPLACE FUNCTION app_internal.read_bucket_list(h text,q jsonb)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT CASE WHEN q->>'view'='boardSources' THEN bucket_list.board_options(h,q->>'kind')
    WHEN q->>'view'='boardMedia' THEN coalesce((
      SELECT to_jsonb(p.source_id) FROM bucket_list.pins p
        WHERE p.id=(q->>'pin')::uuid AND p.item_id=(q->>'id')::uuid AND p.kind='media'
          AND (bucket_list.board_pin(h,p)->>'source')::uuid=p.source_id),'null'::jsonb)
    WHEN q->>'view'='sources' THEN (
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'name',title) ORDER BY title,id),'[]')
    FROM (
      SELECT p.id,p.name AS title FROM food_places.places p
        WHERE q->>'kind'='place' AND app_internal.can_read_resource(h,p.id)
      UNION ALL
      SELECT t.id,t.title FROM travel_planner.trips t
        WHERE q->>'kind'='trip' AND app_internal.can_read_resource(h,t.id)
    ) visible
  ) ELSE (
  SELECT coalesce(jsonb_agg(bucket_list.project_item(h,entry) ORDER BY n),'[]')
  FROM jsonb_array_elements(bucket_list.read_items(h,coalesce(q,'{}'))) WITH ORDINALITY t(entry,n)
  ) END
$$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA bucket_list FROM PUBLIC;
