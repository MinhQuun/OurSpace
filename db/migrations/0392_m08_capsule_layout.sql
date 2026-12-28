-- Preset covers never reference a private M02 asset. The sealed manifest keeps
-- the reviewed order, and the snapshot hash also covers the selected design.
ALTER TABLE special_moments.time_capsules ADD COLUMN cover text NOT NULL DEFAULT 'paper'
  CHECK (cover IN ('paper','blossom','night'));

CREATE FUNCTION app_internal.m08_guard_capsule_cover()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF OLD.state NOT IN ('draft','ready') OR NEW.state NOT IN ('draft','ready') THEN
    RAISE EXCEPTION 'sealed' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER check_capsule_cover BEFORE UPDATE OF cover ON special_moments.time_capsules
  FOR EACH ROW WHEN (NEW.cover IS DISTINCT FROM OLD.cover)
  EXECUTE FUNCTION app_internal.m08_guard_capsule_cover();

-- Runs before fill_capsule_snapshot_hash.
CREATE FUNCTION app_internal.m08_capture_cover()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  NEW.snapshot:=NEW.snapshot||jsonb_build_object('cover',
    (SELECT c.cover FROM special_moments.time_capsules c WHERE c.id=NEW.capsule_id));
  RETURN NEW;
END $$;
CREATE TRIGGER capture_capsule_cover BEFORE INSERT ON special_moments.time_capsule_snapshots
  FOR EACH ROW EXECUTE FUNCTION app_internal.m08_capture_cover();
REVOKE ALL ON FUNCTION app_internal.m08_capture_cover(),app_internal.m08_guard_capsule_cover() FROM PUBLIC;

CREATE FUNCTION app_internal.m08_capsule_layout(h text,cmd uuid,target uuid,revision bigint,
  design text,first_pos integer,second_pos integer)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); c special_moments.time_capsules%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE; fingerprint text;
BEGIN
  IF actor IS NULL OR cmd IS NULL OR target IS NULL OR revision IS NULL OR revision<1 OR
    (design IS NOT NULL AND (design NOT IN ('paper','blossom','night') OR first_pos IS NOT NULL OR second_pos IS NOT NULL)) OR
    (design IS NULL AND (first_pos IS NULL OR second_pos IS NULL OR first_pos=second_pos
      OR first_pos NOT BETWEEN 0 AND 99 OR second_pos NOT BETWEEN 0 AND 99)) THEN
    RAISE EXCEPTION 'invalid layout' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||cmd::text,0));
  SELECT * INTO c FROM special_moments.time_capsules WHERE id=target FOR UPDATE;
  IF NOT FOUND OR NOT app_internal.m08_capsule_writable(h,target) THEN
    RAISE EXCEPTION 'draft unavailable' USING ERRCODE='42501';
  END IF;
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(target,revision,design,first_pos,second_pos)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.layout' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF c.version<>revision THEN RAISE EXCEPTION 'conflict' USING ERRCODE='40001'; END IF;
  IF design IS NULL THEN
    IF (SELECT count(*) FROM special_moments.time_capsule_items
        WHERE capsule_id=target AND position IN (first_pos,second_pos))<>2 THEN
      RAISE EXCEPTION 'invalid order' USING ERRCODE='22023';
    END IF;
    -- The unique constraint is immediate. Position 100 is never a client slot.
    UPDATE special_moments.time_capsule_items SET position=100 WHERE capsule_id=target AND position=first_pos;
    UPDATE special_moments.time_capsule_items SET position=first_pos WHERE capsule_id=target AND position=second_pos;
    UPDATE special_moments.time_capsule_items SET position=second_pos WHERE capsule_id=target AND position=100;
  END IF;
  UPDATE special_moments.time_capsules SET cover=coalesce(design,cover),state='draft' WHERE id=target;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M08','capsule.layout',fingerprint,target);
  PERFORM app_internal.m08_audit(actor,cmd,'capsule.layout',target);
  RETURN target;
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_capsule_layout(text,uuid,uuid,bigint,text,integer,integer) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.read_my_capsule(p_session text,p_capsule uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT jsonb_build_object(
    'id',c.id,'cover',c.cover,'owner_id',c.owner_id,'title',c.title,'state',c.state,'reveal_mode',c.reveal_mode,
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
