CREATE TABLE app_internal.photobook_template_recoveries (
  recovery_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  book_id uuid NOT NULL REFERENCES m01.photobooks(id) ON DELETE RESTRICT,
  page_id uuid NOT NULL REFERENCES m01.pages(id) ON DELETE RESTRICT,
  applied_by uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  prior_content jsonb NOT NULL,
  prior_media_usage_links jsonb NOT NULL DEFAULT '[]'::jsonb,
  applied_page_version bigint NOT NULL CHECK (applied_page_version>0),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  expires_at timestamptz NOT NULL DEFAULT (clock_timestamp()+interval '30 days'),
  restored_at timestamptz,
  restored_by uuid REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  restored_page_version bigint,
  CHECK ((restored_at IS NULL)=(restored_by IS NULL)),
  CHECK ((restored_at IS NULL)=(restored_page_version IS NULL))
);
ALTER TABLE app_internal.photobook_template_recoveries ENABLE ROW LEVEL SECURITY;
ALTER TABLE app_internal.photobook_template_recoveries FORCE ROW LEVEL SECURITY;
REVOKE ALL ON app_internal.photobook_template_recoveries FROM PUBLIC;
CREATE INDEX photobook_template_recovery_active_page_idx
  ON app_internal.photobook_template_recoveries(page_id,created_at DESC)
  WHERE restored_at IS NULL;

CREATE FUNCTION app_internal.apply_photobook_template_to_page(
  p_session_hash text,p_command uuid,p_book_id uuid,p_page_id uuid,
  p_expected_book_version bigint,p_expected_page_version bigint,
  p_template_id text,p_template_elements jsonb,p_confirmed boolean
)
RETURNS TABLE(recovery_id uuid,page_version bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book m01.photobooks%ROWTYPE;
  page m01.pages%ROWTYPE;
  book_resource m10.resources%ROWTYPE;
  page_resource m10.resources%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  request_hash text;
  new_recovery_id uuid;
  new_page_version bigint;
  book_revision bigint;
  valid_elements integer;
  template_content jsonb;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_book_version IS NULL OR p_expected_book_version<1
    OR p_expected_page_version IS NULL OR p_expected_page_version<1
    OR p_template_id NOT IN (
      'blank-canvas','one-hero-photo','two-polaroids','memory-collage','diary-photo',
      'minimal-magazine','travel-memory','letter-to-you','four-photo-grid','celebration'
    ) OR jsonb_typeof(p_template_elements)<>'array'
    OR jsonb_array_length(p_template_elements)>32 OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid current Page template request' USING ERRCODE='22023';
  END IF;
  SELECT count(*)::integer INTO valid_elements
  FROM jsonb_array_elements(p_template_elements) AS item(value)
  WHERE jsonb_typeof(value)='object' AND value->>'role'='canvas'
    AND jsonb_typeof(value->'layout')='object'
    AND jsonb_typeof(value->'layout'->'x')='number'
    AND jsonb_typeof(value->'layout'->'y')='number'
    AND jsonb_typeof(value->'layout'->'width')='number'
    AND jsonb_typeof(value->'layout'->'height')='number'
    AND (value->'layout'->>'x')::numeric>=0 AND (value->'layout'->>'y')::numeric>=0
    AND (value->'layout'->>'width')::numeric>0 AND (value->'layout'->>'height')::numeric>0
    AND (value->'layout'->>'x')::numeric+(value->'layout'->>'width')::numeric<=1
    AND (value->'layout'->>'y')::numeric+(value->'layout'->>'height')::numeric<=1
    AND NOT (value ?| ARRAY['id','mediaId','variantId','crop','hidden','locked'])
    AND ((value->>'type'='text' AND jsonb_typeof(value->'text')='string'
          AND length(value->>'text') BETWEEN 1 AND 500)
      OR (value->>'type'='shape' AND value->>'shape'='rectangle'
          AND value->>'fillColor' ~ '^#[0-9A-Fa-f]{6}$'
          AND value->>'borderColor' ~ '^#[0-9A-Fa-f]{6}$'
          AND (value->>'borderWidth')::numeric BETWEEN 0 AND 16
          AND (value->>'opacity')::numeric BETWEEN 0 AND 1));
  IF valid_elements<>jsonb_array_length(p_template_elements) THEN
    RAISE EXCEPTION 'invalid current Page template elements' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  request_hash:=encode(sha256(convert_to(jsonb_build_array(
    p_book_id,p_page_id,p_expected_book_version,p_expected_page_version,
    p_template_id,p_template_elements,p_confirmed
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.template_replace'
      OR prior.request_hash<>request_hash THEN
      RAISE EXCEPTION 'current Page template command conflict' USING ERRCODE='22023';
    END IF;
    SELECT r.recovery_id,r.applied_page_version INTO new_recovery_id,new_page_version
      FROM app_internal.photobook_template_recoveries r
      WHERE r.recovery_id=prior.result_ref;
    RETURN QUERY SELECT prior.result_ref,coalesce(new_page_version,p_expected_page_version+1);
    RETURN;
  END IF;

  SELECT r.* INTO book_resource FROM m10.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  SELECT b.* INTO book FROM m01.photobooks b
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') FOR UPDATE;
  IF NOT FOUND OR book_resource.id IS NULL OR NOT app_internal.can_read_resource(p_session_hash,p_book_id)
    OR (book_resource.owner_id<>actor AND NOT EXISTS (
      SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
    )) THEN RAISE EXCEPTION 'current Page template denied' USING ERRCODE='42501'; END IF;
  IF book.version<>p_expected_book_version THEN
    RAISE EXCEPTION 'stale photobook version' USING ERRCODE='40001';
  END IF;

  SELECT r.* INTO page_resource FROM m10.resources r
    WHERE r.id=p_page_id AND r.module='M01' AND r.kind='page'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  SELECT p.* INTO page FROM m01.pages p WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  IF NOT FOUND OR page_resource.id IS NULL OR NOT app_internal.can_read_photobook_page(p_session_hash,p_book_id,p_page_id)
    OR (page.access_mode='private' AND book_resource.owner_id<>actor AND NOT EXISTS (
      SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_page_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
    )) THEN RAISE EXCEPTION 'current Page template denied' USING ERRCODE='42501'; END IF;
  IF page.version<>p_expected_page_version THEN
    RAISE EXCEPTION 'stale current Page version' USING ERRCODE='40001';
  END IF;

  DELETE FROM app_internal.photobook_template_recoveries
    WHERE expires_at<=clock_timestamp();
  UPDATE app_internal.photobook_template_recoveries
    SET expires_at=clock_timestamp()
    WHERE page_id=p_page_id AND restored_at IS NULL AND expires_at>clock_timestamp();
  new_recovery_id:=gen_random_uuid();
  INSERT INTO app_internal.photobook_template_recoveries(
    recovery_id,book_id,page_id,applied_by,prior_content,prior_media_usage_links,applied_page_version
  ) VALUES (
    new_recovery_id,p_book_id,p_page_id,actor,page.content,
    coalesce((SELECT jsonb_agg(jsonb_build_object(
      'mediaId',u.media_id,'variantId',u.variant_id,'placementId',u.placement_id,'usageType',u.usage_type
    ) ORDER BY u.id) FROM m02.media_usage_links u
      WHERE u.consumer_module='M01' AND u.consumer_resource_id=p_page_id AND u.revoked_at IS NULL),'[]'::jsonb),
    page.version+1
  );

  UPDATE m02.media_usage_links SET revoked_at=clock_timestamp(),revoked_by=actor
    WHERE consumer_module='M01' AND consumer_resource_id=p_page_id AND revoked_at IS NULL;
  template_content:=jsonb_build_object(
    'templateId',p_template_id,
    'elements',coalesce((SELECT jsonb_agg(jsonb_set(value,'{id}',to_jsonb(gen_random_uuid()::text),true)
      ORDER BY ordinality) FROM jsonb_array_elements(p_template_elements)
      WITH ORDINALITY AS item(value,ordinality)),'[]'::jsonb)
  );
  UPDATE m01.pages SET content=template_content,updated_at=clock_timestamp(),version=version+1
    WHERE id=p_page_id RETURNING version INTO new_page_version;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1,
    status=CASE WHEN published_publication_id IS NOT NULL THEN 'draft' ELSE status END
    WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;
  UPDATE app_internal.photobook_template_recoveries AS r
    SET applied_page_version=new_page_version WHERE r.recovery_id=new_recovery_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.template_replace',request_hash,new_recovery_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.template_replace',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.template.replaced');
  RETURN QUERY SELECT new_recovery_id,new_page_version;
END;
$function$;

CREATE FUNCTION app_internal.restore_photobook_page_template(
  p_session_hash text,p_command uuid,p_book_id uuid,p_page_id uuid,
  p_recovery_id uuid,p_expected_book_version bigint,p_expected_page_version bigint,p_confirmed boolean
)
RETURNS TABLE(recovery_id uuid,page_version bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book m01.photobooks%ROWTYPE;
  page m01.pages%ROWTYPE;
  page_resource m10.resources%ROWTYPE;
  book_resource m10.resources%ROWTYPE;
  recovery app_internal.photobook_template_recoveries%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  request_hash text;
  next_version bigint;
  book_revision bigint;
  link record;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_recovery_id IS NULL OR p_expected_book_version IS NULL OR p_expected_book_version<1
    OR p_expected_page_version IS NULL OR p_expected_page_version<1 OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid current Page template recovery request' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  request_hash:=encode(sha256(convert_to(jsonb_build_array(
    p_book_id,p_page_id,p_recovery_id,p_expected_book_version,p_expected_page_version,p_confirmed
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.template_restore'
      OR prior.request_hash<>request_hash THEN
      RAISE EXCEPTION 'current Page template recovery conflict' USING ERRCODE='22023';
    END IF;
    SELECT r.restored_page_version INTO next_version
      FROM app_internal.photobook_template_recoveries r WHERE r.recovery_id=p_recovery_id;
    RETURN QUERY SELECT p_recovery_id,coalesce(next_version,p_expected_page_version+1);
    RETURN;
  END IF;
  SELECT r.* INTO book_resource FROM m10.resources r WHERE r.id=p_book_id
    AND r.module='M01' AND r.kind='photobook' AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  SELECT b.* INTO book FROM m01.photobooks b WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') FOR UPDATE;
  IF NOT FOUND OR book_resource.id IS NULL OR NOT app_internal.can_read_resource(p_session_hash,p_book_id)
    OR (book_resource.owner_id<>actor AND NOT EXISTS (
      SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
    )) THEN RAISE EXCEPTION 'current Page template restore denied' USING ERRCODE='42501'; END IF;
  IF book.version<>p_expected_book_version THEN RAISE EXCEPTION 'stale photobook version' USING ERRCODE='40001'; END IF;
  SELECT r.* INTO page_resource FROM m10.resources r WHERE r.id=p_page_id
    AND r.module='M01' AND r.kind='page' AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  SELECT p.* INTO page FROM m01.pages p WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  IF NOT FOUND OR page_resource.id IS NULL OR NOT app_internal.can_read_photobook_page(p_session_hash,p_book_id,p_page_id)
    OR (page.access_mode='private' AND book_resource.owner_id<>actor AND NOT EXISTS (
      SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_page_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
    )) THEN RAISE EXCEPTION 'current Page template restore denied' USING ERRCODE='42501'; END IF;
  IF page.version<>p_expected_page_version THEN RAISE EXCEPTION 'stale current Page version' USING ERRCODE='40001'; END IF;
  SELECT * INTO recovery FROM app_internal.photobook_template_recoveries r
    WHERE r.recovery_id=p_recovery_id AND r.book_id=p_book_id AND r.page_id=p_page_id
      AND r.restored_at IS NULL AND r.expires_at>clock_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'current Page template recovery expired' USING ERRCODE='42501'; END IF;

  UPDATE m02.media_usage_links SET revoked_at=clock_timestamp(),revoked_by=actor
    WHERE consumer_module='M01' AND consumer_resource_id=p_page_id AND revoked_at IS NULL;
  FOR link IN SELECT * FROM jsonb_to_recordset(recovery.prior_media_usage_links)
    AS saved("mediaId" uuid,"variantId" uuid,"placementId" uuid,"usageType" text)
  LOOP
    PERFORM app_internal.register_media_usage_link(
      p_session_hash,gen_random_uuid(),link."mediaId",link."variantId",
      'M01',p_page_id,link."placementId",link."usageType",true
    );
  END LOOP;
  UPDATE m01.pages SET content=recovery.prior_content,updated_at=clock_timestamp(),version=version+1
    WHERE id=p_page_id RETURNING version INTO next_version;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1,
    status=CASE WHEN published_publication_id IS NOT NULL THEN 'draft' ELSE status END
    WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;
  UPDATE app_internal.photobook_template_recoveries AS r
    SET restored_at=clock_timestamp(),restored_by=actor,restored_page_version=next_version
    WHERE r.recovery_id=p_recovery_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.template_restore',request_hash,p_recovery_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.template_restore',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.template.restored');
  RETURN QUERY SELECT p_recovery_id,next_version;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.apply_photobook_template_to_page(text,uuid,uuid,uuid,bigint,bigint,text,jsonb,boolean),
  app_internal.restore_photobook_page_template(text,uuid,uuid,uuid,uuid,bigint,bigint,boolean) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.apply_photobook_template_to_page(text,uuid,uuid,uuid,bigint,bigint,text,jsonb,boolean),
      app_internal.restore_photobook_page_template(text,uuid,uuid,uuid,uuid,bigint,bigint,boolean) TO ourspace_runtime;
  END IF;
END;
$runtime$;
