-- M02 owns reusable media references so consumers can track usage without copying source files.
CREATE TABLE m02.media_usage_links (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  media_id uuid NOT NULL REFERENCES m02.media(id) ON DELETE RESTRICT,
  variant_id uuid REFERENCES m02.media_variants(id) ON DELETE RESTRICT,
  consumer_module text NOT NULL CHECK (consumer_module IN ('M01','M03','M04','M05','M08','M10')),
  consumer_resource_id uuid NOT NULL REFERENCES m10.resources(id) ON DELETE RESTRICT,
  placement_id uuid NOT NULL,
  usage_type text NOT NULL CHECK (usage_type IN (
    'photobook_page','diary_entry','place','visit','date_plan','trip','activity',
    'trip_recap','event','anniversary','moment','capsule','avatar','cover'
  )),
  created_by uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  revoked_at timestamptz,
  revoked_by uuid REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  CHECK ((revoked_at IS NULL) = (revoked_by IS NULL))
);

ALTER TABLE m02.media_usage_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE m02.media_usage_links FORCE ROW LEVEL SECURITY;
REVOKE ALL ON m02.media_usage_links FROM PUBLIC;

CREATE UNIQUE INDEX m02_media_usage_active_identity
  ON m02.media_usage_links(
    media_id,
    coalesce(variant_id,'00000000-0000-0000-0000-000000000000'::uuid),
    consumer_module,
    consumer_resource_id,
    placement_id,
    usage_type
  ) WHERE revoked_at IS NULL;
CREATE INDEX m02_media_usage_media_active
  ON m02.media_usage_links(media_id,created_at DESC,id DESC) WHERE revoked_at IS NULL;
CREATE INDEX m02_media_usage_consumer_active
  ON m02.media_usage_links(consumer_module,consumer_resource_id,placement_id)
  WHERE revoked_at IS NULL;

CREATE FUNCTION app_internal.can_read_media_usage_consumer(
  p_session_hash text,
  p_consumer_module text,
  p_consumer_resource_id uuid
)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT CASE
    WHEN p_consumer_module='M01' THEN EXISTS (
      SELECT 1
      FROM m01.pages p
      WHERE p.id=p_consumer_resource_id
        AND app_internal.can_read_photobook_page(p_session_hash,p.book_id,p.id)
    )
    ELSE app_internal.can_read_resource(p_session_hash,p_consumer_resource_id)
  END
$function$;
REVOKE ALL ON FUNCTION app_internal.can_read_media_usage_consumer(text,text,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.can_write_media_usage_consumer(
  p_session_hash text,
  p_consumer_module text,
  p_consumer_resource_id uuid
)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT CASE
    WHEN p_consumer_module='M01' THEN EXISTS (
      SELECT 1
      FROM m01.pages p
      JOIN m01.photobooks b ON b.id=p.book_id
      JOIN m10.resources r ON r.id=b.id
      CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
      WHERE p.id=p_consumer_resource_id
        AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)
        AND (
          r.owner_id=caller.actor
          OR EXISTS (
            SELECT 1 FROM m10.resource_grants g
            JOIN m10.couple_spaces s ON s.id=g.space_id
            WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
              AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
          )
        )
    )
    ELSE EXISTS (
      SELECT 1 FROM m10.resources r
      CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
      WHERE r.id=p_consumer_resource_id AND r.module=p_consumer_module
        AND r.deleted_at IS NULL AND r.access_mode='standard'
        AND app_internal.can_read_resource(p_session_hash,r.id)
        AND (
          r.owner_id=caller.actor
          OR EXISTS (
            SELECT 1 FROM m10.resource_grants g
            JOIN m10.couple_spaces s ON s.id=g.space_id
            WHERE g.resource_id=r.id AND g.grantee_id=caller.actor
              AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
          )
        )
    )
  END
$function$;
REVOKE ALL ON FUNCTION app_internal.can_write_media_usage_consumer(text,text,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.register_media_usage_link(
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
    FROM m02.media m JOIN m10.resources r ON r.id=m.id
    WHERE m.id=p_media_id AND r.module='M02' AND r.kind='media'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
      AND app_internal.can_read_resource(p_session_hash,m.id)
    FOR SHARE OF r;
  IF NOT FOUND THEN RAISE EXCEPTION 'media usage source denied' USING ERRCODE='42501'; END IF;
  IF p_variant_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM m02.media_variants v
    WHERE v.id=p_variant_id AND v.media_id=p_media_id AND v.state='ready'
  ) THEN
    RAISE EXCEPTION 'media usage variant unavailable' USING ERRCODE='22023';
  END IF;

  SELECT r.module INTO resolved_consumer_module FROM m10.resources r
    WHERE r.id=p_consumer_resource_id AND r.module=p_consumer_module
      AND r.deleted_at IS NULL AND r.access_mode='standard'
      AND app_internal.can_write_media_usage_consumer(
        p_session_hash,p_consumer_module,p_consumer_resource_id
      )
    FOR SHARE OF r;
  IF NOT FOUND THEN RAISE EXCEPTION 'media usage consumer denied' USING ERRCODE='42501'; END IF;

  SELECT id INTO usage_id FROM m02.media_usage_links
    WHERE m02.media_usage_links.media_id=p_media_id
      AND m02.media_usage_links.variant_id IS NOT DISTINCT FROM p_variant_id
      AND m02.media_usage_links.consumer_module=p_consumer_module
      AND m02.media_usage_links.consumer_resource_id=p_consumer_resource_id
      AND m02.media_usage_links.placement_id=p_placement_id
      AND m02.media_usage_links.usage_type=p_usage_type
      AND m02.media_usage_links.revoked_at IS NULL
    FOR UPDATE;
  IF NOT FOUND THEN
    usage_id:=gen_random_uuid();
    INSERT INTO m02.media_usage_links(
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

CREATE FUNCTION app_internal.read_media_usage_links(p_session_hash text,p_media_id uuid)
RETURNS TABLE(
  id uuid,media_id uuid,variant_id uuid,consumer_module text,consumer_resource_id uuid,
  placement_id uuid,usage_type text,created_at timestamptz
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT u.id,u.media_id,u.variant_id,u.consumer_module,u.consumer_resource_id,u.placement_id,u.usage_type,u.created_at
  FROM m02.media_usage_links u
  JOIN m10.resources source_resource ON source_resource.id=u.media_id
  JOIN m10.resources consumer_resource ON consumer_resource.id=u.consumer_resource_id
  WHERE u.media_id=p_media_id AND u.revoked_at IS NULL
    AND source_resource.deleted_at IS NULL AND source_resource.access_mode='standard'
    AND consumer_resource.deleted_at IS NULL AND consumer_resource.access_mode='standard'
    AND app_internal.can_read_resource(p_session_hash,u.media_id)
    AND app_internal.can_read_media_usage_consumer(p_session_hash,u.consumer_module,u.consumer_resource_id)
  ORDER BY u.created_at,u.id
$function$;

CREATE FUNCTION app_internal.revoke_media_usage_link(
  p_session_hash text,p_command_id uuid,p_usage_id uuid,p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  usage_row m02.media_usage_links%ROWTYPE;
  media_owner uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command_id IS NULL OR p_usage_id IS NULL OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid media usage revoke' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command_id::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_usage_id,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command_id;
  IF FOUND THEN
    IF prior.module<>'M02' OR prior.action<>'media.usage.revoke' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'media usage command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT u.* INTO usage_row FROM m02.media_usage_links u WHERE u.id=p_usage_id FOR UPDATE;
  IF NOT FOUND OR usage_row.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'media usage revoke denied' USING ERRCODE='42501';
  END IF;
  SELECT r.owner_id INTO media_owner FROM m10.resources r
    WHERE r.id=usage_row.media_id AND r.deleted_at IS NULL;
  IF NOT FOUND OR (actor<>media_owner AND actor<>usage_row.created_by) THEN
    RAISE EXCEPTION 'media usage revoke denied' USING ERRCODE='42501';
  END IF;
  UPDATE m02.media_usage_links SET revoked_at=clock_timestamp(),revoked_by=actor WHERE id=p_usage_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command_id,'M02','media.usage.revoke',fingerprint,p_usage_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command_id,'M02','media.usage.revoke',usage_row.media_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command_id,'M02',usage_row.id,1,'media.usage.revoked');
  RETURN p_usage_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.can_write_media_usage_consumer(text,text,uuid),
  app_internal.register_media_usage_link(text,uuid,uuid,uuid,text,uuid,uuid,text,boolean),
  app_internal.read_media_usage_links(text,uuid),
  app_internal.revoke_media_usage_link(text,uuid,uuid,boolean) FROM PUBLIC;
