CREATE FUNCTION app_internal.set_photobook_page_background_choice(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_background jsonb,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_resource record;
  current_book record;
  page_resource record;
  current_page record;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  updated_content jsonb;
  book_revision bigint;
  background_type text;
  media_id uuid;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version<1
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook background request' USING ERRCODE='22023';
  END IF;

  IF p_background IS NOT NULL THEN
    IF jsonb_typeof(p_background)<>'object' THEN
      RAISE EXCEPTION 'invalid photobook background request' USING ERRCODE='22023';
    END IF;
    background_type:=p_background->>'type';
    IF background_type='background' THEN
      IF (p_background - 'type' - 'color')<>'{}'::jsonb
        OR coalesce(p_background->>'color','') !~ '^#[0-9A-Fa-f]{6}$' THEN
        RAISE EXCEPTION 'invalid photobook background request' USING ERRCODE='22023';
      END IF;
      p_background:=jsonb_set(p_background,'{color}',to_jsonb(upper(p_background->>'color')),true);
    ELSIF background_type='pattern' THEN
      IF (p_background - 'type' - 'pattern' - 'color' - 'backgroundColor')<>'{}'::jsonb
        OR coalesce(p_background->>'pattern','') NOT IN ('dots','grid','stripes')
        OR coalesce(p_background->>'color','') !~ '^#[0-9A-Fa-f]{6}$'
        OR coalesce(p_background->>'backgroundColor','') !~ '^#[0-9A-Fa-f]{6}$' THEN
        RAISE EXCEPTION 'invalid photobook background request' USING ERRCODE='22023';
      END IF;
      p_background:=jsonb_set(p_background,'{color}',to_jsonb(upper(p_background->>'color')),true);
      p_background:=jsonb_set(p_background,'{backgroundColor}',to_jsonb(upper(p_background->>'backgroundColor')),true);
    ELSIF background_type='image' THEN
      IF (p_background - 'type' - 'mediaId')<>'{}'::jsonb
        OR NOT coalesce(pg_input_is_valid(p_background->>'mediaId','uuid'),false) THEN
        RAISE EXCEPTION 'invalid photobook background request' USING ERRCODE='22023';
      END IF;
      media_id:=(p_background->>'mediaId')::uuid;
    ELSE
      RAISE EXCEPTION 'invalid photobook background request' USING ERRCODE='22023';
    END IF;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_page_id,
    p_expected_page_version,p_background,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.background' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook background command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  -- Check mutable asset access after the receipt lookup so a replay of a
  -- committed command still resolves if the source grant changed meanwhile.
  IF background_type='image' AND (
    NOT EXISTS (SELECT 1 FROM media_library.media media WHERE media.id=media_id)
    OR NOT app_internal.can_read_resource(p_session_hash,media_id)
  ) THEN
    RAISE EXCEPTION 'photobook background asset denied' USING ERRCODE='42501';
  END IF;

  SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook background denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM photobooks.photobooks b WHERE b.id=p_book_id AND b.status='draft' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook background denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND NOT EXISTS (
    SELECT 1 FROM account_platform.resource_grants g
      JOIN account_platform.couple_memberships m ON m.space_id=g.space_id AND m.account_id=g.grantee_id
      JOIN account_platform.accounts a ON a.id=m.account_id
      WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND a.state='active'
  ) THEN RAISE EXCEPTION 'photobook background denied' USING ERRCODE='42501'; END IF;

  SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id=p_page_id AND r.module='M01' AND r.kind='page'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook background denied' USING ERRCODE='42501'; END IF;
  SELECT p.* INTO current_page FROM photobooks.pages p WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook background denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND current_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM account_platform.resource_grants g
      JOIN account_platform.couple_memberships m ON m.space_id=g.space_id AND m.account_id=g.grantee_id
      JOIN account_platform.accounts a ON a.id=m.account_id
      WHERE g.resource_id=p_page_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND a.state='active'
  ) THEN RAISE EXCEPTION 'photobook background denied' USING ERRCODE='42501'; END IF;
  IF current_page.version<>p_expected_page_version THEN
    RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001';
  END IF;
  IF jsonb_typeof(coalesce(current_page.content,'{}'::jsonb))<>'object' THEN
    RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE='22023';
  END IF;

  updated_content:=coalesce(current_page.content,'{}'::jsonb);
  IF p_background IS NOT NULL AND background_type='image'
    AND NOT app_internal.can_read_resource(p_session_hash,media_id) THEN
    RAISE EXCEPTION 'photobook background asset denied' USING ERRCODE='42501';
  END IF;
  IF p_background IS NULL THEN
    updated_content:=updated_content-'background';
  ELSE
    updated_content:=jsonb_set(updated_content,'{background}',p_background,true);
  END IF;
  UPDATE media_library.media_usage_links SET revoked_at=clock_timestamp(),revoked_by=actor
    WHERE consumer_module='M01' AND consumer_resource_id=p_page_id
      AND placement_id=p_page_id AND usage_type='photobook_page' AND revoked_at IS NULL;
  UPDATE photobooks.pages SET content=updated_content,updated_at=clock_timestamp(),version=version+1 WHERE id=p_page_id;
  IF p_background IS NOT NULL AND background_type='image' THEN
    INSERT INTO media_library.media_usage_links(
      media_id,consumer_module,consumer_resource_id,placement_id,usage_type,created_by
    ) VALUES (media_id,'M01',p_page_id,p_page_id,'photobook_page',actor);
  END IF;
  UPDATE photobooks.photobooks SET updated_at=clock_timestamp(),version=version+1
    WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE account_platform.resources SET version=version+1 WHERE id IN (p_book_id,p_page_id);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.background',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.background',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.background_set');
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.set_photobook_page_background_choice(text,uuid,uuid,uuid,bigint,jsonb,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.set_photobook_page_background_choice(text,uuid,uuid,uuid,bigint,jsonb,boolean)
  TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.set_photobook_page_background_choice(text,uuid,uuid,uuid,bigint,jsonb,boolean)
      TO ourspace_runtime;
  END IF;
END $$;

CREATE FUNCTION app_internal.replace_photobook_page_sticker(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_element_id uuid,
  p_emoji text,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_resource record;
  current_book record;
  page_resource record;
  current_page record;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  elements jsonb;
  updated_elements jsonb;
  book_revision bigint;
  match_count integer;
  element_id_count integer;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version<1 OR p_element_id IS NULL
    OR p_emoji IS NULL OR p_emoji NOT IN ('❤️','✨','🌸','🌙','☀️','🎈','🌿','⭐')
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook sticker request' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_page_id,
    p_expected_page_version,p_element_id,p_emoji,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.sticker_replace' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook sticker command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM photobooks.photobooks b WHERE b.id=p_book_id AND b.status='draft' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND NOT EXISTS (
    SELECT 1 FROM account_platform.resource_grants g
      JOIN account_platform.couple_memberships m ON m.space_id=g.space_id AND m.account_id=g.grantee_id
      JOIN account_platform.accounts a ON a.id=m.account_id
      WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND a.state='active'
  ) THEN RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE='42501'; END IF;

  SELECT r.* INTO page_resource FROM account_platform.resources r
    WHERE r.id=p_page_id AND r.module='M01' AND r.kind='page'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE='42501'; END IF;
  SELECT p.* INTO current_page FROM photobooks.pages p WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND current_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM account_platform.resource_grants g
      JOIN account_platform.couple_memberships m ON m.space_id=g.space_id AND m.account_id=g.grantee_id
      JOIN account_platform.accounts a ON a.id=m.account_id
      WHERE g.resource_id=p_page_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND a.state='active'
  ) THEN RAISE EXCEPTION 'photobook sticker denied' USING ERRCODE='42501'; END IF;
  IF current_page.version<>p_expected_page_version THEN
    RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001';
  END IF;

  elements:=coalesce(current_page.content->'elements','[]'::jsonb);
  IF jsonb_typeof(elements)<>'array' THEN
    RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE='22023';
  END IF;
  SELECT count(*) FILTER (WHERE item.value->>'type'='sticker'),count(*)
    INTO match_count,element_id_count
    FROM jsonb_array_elements(elements) item(value)
    WHERE item.value->>'id'=p_element_id::text;
  IF match_count<>1 OR element_id_count<>1 THEN
    RAISE EXCEPTION 'photobook sticker unavailable' USING ERRCODE='42501';
  END IF;
  SELECT coalesce(jsonb_agg(CASE WHEN item.value->>'id'=p_element_id::text
    THEN jsonb_set(item.value,'{emoji}',to_jsonb(p_emoji),true) ELSE item.value END ORDER BY item.ordinal),'[]'::jsonb)
    INTO updated_elements
    FROM jsonb_array_elements(elements) WITH ORDINALITY item(value,ordinal);

  UPDATE photobooks.pages SET content=jsonb_set(coalesce(current_page.content,'{}'::jsonb),'{elements}',updated_elements,true),
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_page_id;
  UPDATE photobooks.photobooks SET updated_at=clock_timestamp(),version=version+1
    WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE account_platform.resources SET version=version+1 WHERE id IN (p_book_id,p_page_id);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.sticker_replace',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.sticker_replace',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.sticker_replaced');
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.replace_photobook_page_sticker(text,uuid,uuid,uuid,bigint,uuid,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.replace_photobook_page_sticker(text,uuid,uuid,uuid,bigint,uuid,text,boolean)
  TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.replace_photobook_page_sticker(text,uuid,uuid,uuid,bigint,uuid,text,boolean)
      TO ourspace_runtime;
  END IF;
END $$;
