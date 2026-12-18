-- M01 PB-02: explicitly grant the active partner a selected Book role at creation.
CREATE FUNCTION app_internal.register_photobook_with_presentation(
  p_session_hash text,
  p_command uuid,
  p_title text,
  p_description text,
  p_orientation text,
  p_theme text,
  p_template_id text,
  p_share_role text,
  p_template_elements jsonb
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_id uuid;
  page_id uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  element_count integer;
  share_space uuid;
  share_partner uuid;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_title IS NULL OR p_orientation IS NULL
    OR p_theme IS NULL OR p_template_id IS NULL OR p_share_role IS NULL OR p_template_elements IS NULL
    OR jsonb_typeof(p_template_elements)<>'array' THEN
    RAISE EXCEPTION 'invalid photobook registration' USING ERRCODE='22023';
  END IF;
  IF length(btrim(p_title)) < 1 OR p_orientation NOT IN ('portrait', 'landscape')
    OR p_theme NOT IN ('classic', 'warm', 'minimal')
    OR p_template_id NOT IN (
      'blank-canvas','one-hero-photo','two-polaroids','memory-collage','diary-photo',
      'minimal-magazine','travel-memory','letter-to-you','four-photo-grid','celebration'
    ) OR p_share_role NOT IN ('private','viewer','commenter','editor')
    OR jsonb_array_length(p_template_elements)>32
    OR (p_template_id IN (
      'one-hero-photo','two-polaroids','memory-collage','diary-photo','letter-to-you','celebration'
    ) AND p_orientation<>'portrait')
    OR (p_template_id IN ('minimal-magazine','travel-memory','four-photo-grid')
      AND p_orientation<>'landscape')
    OR (p_template_id='blank-canvas' AND jsonb_array_length(p_template_elements)<>0)
    OR (p_template_id<>'blank-canvas' AND jsonb_array_length(p_template_elements)=0) THEN
    RAISE EXCEPTION 'invalid photobook fields' USING ERRCODE='22023';
  END IF;

  SELECT count(*)::integer INTO element_count
  FROM jsonb_array_elements(p_template_elements) AS element(value)
  WHERE jsonb_typeof(value)='object'
    AND value->>'role'='canvas'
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
  IF element_count<>jsonb_array_length(p_template_elements) THEN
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

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text, 0));
  fingerprint := encode(sha256(convert_to(jsonb_build_array(
    p_title, p_description, p_orientation, p_theme, p_template_id, p_share_role, p_template_elements
  )::text, 'UTF8')), 'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module <> 'M01' OR prior.action <> 'photobook.register.presentation'
      OR prior.request_hash <> fingerprint THEN
      RAISE EXCEPTION 'photobook command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  IF p_share_role <> 'private' THEN
    SELECT mine.space_id INTO share_space
    FROM account_platform.couple_memberships mine
    JOIN account_platform.couple_spaces space ON space.id=mine.space_id AND space.state='active'
    WHERE mine.account_id=actor AND mine.space_state='active';
    IF share_space IS NULL THEN
      RAISE EXCEPTION 'active partner required for photobook sharing' USING ERRCODE='42501';
    END IF;
    PERFORM app_internal.lock_active_space_write(p_session_hash, share_space);
    SELECT partner.account_id INTO share_partner
    FROM account_platform.couple_memberships partner
    JOIN account_platform.accounts account ON account.id=partner.account_id AND account.state='active'
    WHERE partner.space_id=share_space AND partner.space_state='active' AND partner.account_id<>actor;
    IF share_partner IS NULL OR NOT EXISTS (
      SELECT 1 FROM app_internal.resource_role_policies policy
      WHERE policy.module='M01' AND policy.kind='photobook' AND policy.role=p_share_role
    ) THEN
      RAISE EXCEPTION 'active partner or supported photobook role required' USING ERRCODE='42501';
    END IF;
  END IF;

  book_id := gen_random_uuid();
  page_id := gen_random_uuid();
  INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (book_id, 'M01', 'photobook', actor, 'standard');
  INSERT INTO photobooks.photobooks(id, owner_id, title, description, orientation, theme)
    VALUES (book_id, actor, btrim(p_title), p_description, p_orientation, p_theme);
  IF p_share_role <> 'private' THEN
    INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
      VALUES (gen_random_uuid(),book_id,actor,share_partner,share_space,p_share_role);
  END IF;
  INSERT INTO account_platform.resources(id, module, kind, owner_id, access_mode)
    VALUES (page_id, 'M01', 'page', actor, 'standard');
  INSERT INTO photobooks.pages(id, book_id, owner_id, page_order, title, content)
    VALUES (page_id, book_id, actor, 1, 'Page 1', jsonb_build_object(
      'templateId', p_template_id,
      'elements', coalesce((
        SELECT jsonb_agg(jsonb_set(value, '{id}', to_jsonb(gen_random_uuid()::text), true)
          ORDER BY ordinality)
        FROM jsonb_array_elements(p_template_elements) WITH ORDINALITY AS item(value, ordinality)
      ), '[]'::jsonb)
    ));

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.register.presentation', fingerprint, book_id);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.register', book_id);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', book_id, 1, 'photobook.registered');
  RETURN book_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.register_photobook_with_presentation(text,uuid,text,text,text,text,text,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.register_photobook_with_presentation(text,uuid,text,text,text,text,text,text,jsonb) TO ourspace_runtime;
