CREATE FUNCTION app_internal.create_photobook_page_from_template(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_expected_book_version bigint,
  p_template_id text,
  p_template_elements jsonb
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  owner_id uuid;
  current_book m01.photobooks%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  page_id uuid;
  page_position bigint;
  event_revision bigint;
  request_hash text;
  page_content jsonb;
  template_count integer;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL
    OR p_expected_book_version IS NULL OR p_expected_book_version<1
    OR p_template_id IS NULL OR p_template_id NOT IN (
      'blank-canvas','one-hero-photo','two-polaroids','memory-collage','diary-photo',
      'minimal-magazine','travel-memory','letter-to-you','four-photo-grid','celebration'
    ) OR jsonb_typeof(p_template_elements)<>'array'
    OR jsonb_array_length(p_template_elements)>32 THEN
    RAISE EXCEPTION 'invalid photobook template request' USING ERRCODE='22023';
  END IF;

  SELECT count(*)::integer INTO template_count
  FROM jsonb_array_elements(p_template_elements) AS element(value)
  WHERE jsonb_typeof(value)='object'
    AND value->>'role'='canvas'
    AND value ? 'layout'
    AND jsonb_typeof(value->'layout')='object'
    AND jsonb_typeof(value->'layout'->'x')='number'
    AND jsonb_typeof(value->'layout'->'y')='number'
    AND jsonb_typeof(value->'layout'->'width')='number'
    AND jsonb_typeof(value->'layout'->'height')='number'
    AND (value->'layout'->>'x')::numeric>=0
    AND (value->'layout'->>'y')::numeric>=0
    AND (value->'layout'->>'width')::numeric>0
    AND (value->'layout'->>'height')::numeric>0
    AND (value->'layout'->>'x')::numeric+(value->'layout'->>'width')::numeric<=1
    AND (value->'layout'->>'y')::numeric+(value->'layout'->>'height')::numeric<=1
    AND NOT (value ?| ARRAY['id','mediaId','variantId','crop','hidden','locked']);
  IF template_count<>jsonb_array_length(p_template_elements) THEN
    RAISE EXCEPTION 'invalid photobook template elements' USING ERRCODE='22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_template_elements) AS element(value)
    WHERE NOT (
      (value->>'type'='text' AND jsonb_typeof(value->'text')='string'
        AND length(value->>'text') BETWEEN 1 AND 500
        AND value - 'type' - 'role' - 'text' - 'layout' - 'typography'='{}'::jsonb
        AND (NOT (value ? 'typography') OR (
          jsonb_typeof(value->'typography')='object'
          AND value->'typography'->>'fontFamily' IN ('Arial','Georgia','Trebuchet MS')
          AND (value->'typography'->>'fontSize')::integer BETWEEN 8 AND 96
          AND value->'typography'->>'color' ~ '^#[0-9A-Fa-f]{6}$'
          AND value->'typography'->>'textAlign' IN ('left','center','right')
          AND (value->'typography') - 'fontFamily'::text - 'fontSize'::text - 'color'::text - 'textAlign'::text='{}'::jsonb
        )))
      OR
      (value->>'type'='shape' AND value->>'shape'='rectangle'
        AND value->>'fillColor' ~ '^#[0-9A-Fa-f]{6}$'
        AND value->>'borderColor' ~ '^#[0-9A-Fa-f]{6}$'
        AND (value->>'borderWidth')::numeric BETWEEN 0 AND 16
        AND (value->>'opacity')::numeric BETWEEN 0 AND 1
        AND value - 'type' - 'role' - 'shape' - 'fillColor' - 'borderColor'
          - 'borderWidth' - 'opacity' - 'layout'='{}'::jsonb)
    )
  ) THEN
    RAISE EXCEPTION 'invalid photobook template elements' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text,0));
  request_hash:=encode(sha256(convert_to(jsonb_build_array(
    p_book_id,p_expected_book_version,p_template_id,p_template_elements
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.template_add'
      OR prior.request_hash<>request_hash THEN
      RAISE EXCEPTION 'photobook template command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT b.* INTO current_book
  FROM m01.photobooks b JOIN m10.resources r ON r.id=b.id
  WHERE b.id=p_book_id AND r.module='M01' AND r.kind='photobook'
    AND r.deleted_at IS NULL AND r.access_mode='standard'
    AND b.status NOT IN ('archived','trashed')
    AND app_internal.can_read_resource(p_session_hash,b.id)
    AND (r.owner_id=actor OR EXISTS (
      SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=b.id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
    ))
  FOR UPDATE OF b,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook template create denied' USING ERRCODE='42501'; END IF;
  owner_id:=current_book.owner_id;
  IF current_book.version<>p_expected_book_version THEN
    RAISE EXCEPTION 'stale photobook version' USING ERRCODE='40001';
  END IF;

  page_content:=jsonb_build_object(
    'templateId',p_template_id,
    'elements',coalesce((
      SELECT jsonb_agg(jsonb_set(value,'{id}',to_jsonb(gen_random_uuid()::text),true)
        ORDER BY ordinality)
      FROM jsonb_array_elements(p_template_elements) WITH ORDINALITY AS item(value,ordinality)
    ),'[]'::jsonb)
  );
  SELECT coalesce(max(p.page_order),0)+1 INTO page_position
  FROM m01.pages p JOIN m10.resources pr ON pr.id=p.id
  WHERE p.book_id=p_book_id AND pr.deleted_at IS NULL;
  page_id:=gen_random_uuid();
  INSERT INTO m10.resources(id,module,kind,owner_id,access_mode)
    VALUES(page_id,'M01','page',owner_id,'standard');
  INSERT INTO m01.pages(id,book_id,owner_id,page_order,title,content,access_mode)
    VALUES(page_id,p_book_id,owner_id,page_position,'Page mới',page_content,'inherited');
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1,
    status=CASE WHEN published_publication_id IS NOT NULL THEN 'draft' ELSE status END
    WHERE id=p_book_id RETURNING version INTO event_revision;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;

  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.template_add',request_hash,page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.template_add',page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,event_revision,'photobook.page.template_added');
  RETURN page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.create_photobook_page_from_template(text,uuid,uuid,bigint,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.create_photobook_page_from_template(text,uuid,uuid,bigint,text,jsonb)
  TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.create_photobook_page_from_template(text,uuid,uuid,bigint,text,jsonb)
      TO ourspace_runtime;
  END IF;
END $$;
