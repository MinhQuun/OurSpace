-- M01 §6.5/§8.8: personal history for copied elements, including linked images.
ALTER TABLE photobooks.canvas_element_copies
  ADD COLUMN is_present boolean NOT NULL DEFAULT true,
  ADD COLUMN history_version bigint NOT NULL DEFAULT 1 CHECK (history_version>0),
  ADD COLUMN previous_element_id uuid,
  ADD COLUMN next_element_id uuid,
  ADD COLUMN restore_ordinal bigint;

-- Only the actor who removed their own copied element can lease its absent ID.
-- Preserve existing Page ACL, active-session, live-element and recovery checks.
DO $migration$
DECLARE v_function regprocedure; v_definition text; v_existing text;
BEGIN
  FOREACH v_function IN ARRAY ARRAY[
    'app_internal.acquire_photobook_element_edit_lease(text,uuid,uuid,uuid,text)'::regprocedure,
    'app_internal.renew_photobook_element_edit_lease(text,uuid,uuid,uuid,text)'::regprocedure
  ] LOOP
    v_definition:=pg_get_functiondef(v_function);
    v_existing:=substring(v_definition FROM
      'EXISTS \(\s*SELECT 1 FROM app_internal\.photobook_canvas_element_recovery recovery\s*WHERE recovery\.book_id=p_book_id AND recovery\.page_id=p_page_id\s*AND recovery\.element_id=p_element_id AND recovery\.actor_id=access_row\.actor_id\s*AND recovery\.expires_at>clock_timestamp\(\)\s*\)');
    IF v_existing IS NULL THEN RAISE EXCEPTION 'copy history recovery lease predicate missing'; END IF;
    v_definition:=replace(v_definition,v_existing,'('||v_existing||' OR EXISTS (
      SELECT 1 FROM photobooks.canvas_element_copies copied
      WHERE copied.book_id=p_book_id AND copied.page_id=p_page_id
        AND copied.element_id=p_element_id AND copied.actor_id=access_row.actor_id
        AND NOT copied.is_present
    ))');
    EXECUTE v_definition;
  END LOOP;

  -- Inserting a restored copy before a locked peer shifts its array ordinal but
  -- leaves that peer's payload and order relative to surviving elements intact.
  v_definition:=pg_get_functiondef('app_internal.enforce_photobook_locked_elements()'::regprocedure);
  v_existing:='SELECT count(*)::bigint+1 + (';
  IF position(v_existing IN v_definition)=0 THEN RAISE EXCEPTION 'copy history locked-element predicate missing'; END IF;
  v_definition:=replace(v_definition,v_existing,'SELECT count(*)::bigint+1 + (
    SELECT count(*)::bigint FROM photobooks.canvas_element_copies copied
    WHERE copied.page_id=OLD.id AND NOT copied.is_present
      AND copied.restore_ordinal<=old_item.ordinality
      AND EXISTS (SELECT 1 FROM jsonb_array_elements(NEW.content->''elements'') restored(value)
        WHERE restored.value=copied.element_payload)
  ) + (');
  EXECUTE v_definition;
END;
$migration$;

CREATE FUNCTION app_internal.set_photobook_copy_presence(
  p_session_hash text,p_command uuid,p_book_id uuid,p_page_id uuid,
  p_expected_page_version bigint,p_copy_command uuid,p_expected_history_version bigint,
  p_is_present boolean,p_confirmed boolean,p_lease_token_hash text
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  v_actor uuid; v_session uuid; v_session_expiry timestamptz; v_lease_expiry timestamptz;
  v_prior app_internal.command_receipts%ROWTYPE; v_replay boolean; v_fingerprint text;
  v_copy photobooks.canvas_element_copies%ROWTYPE;
  v_resource account_platform.resources%ROWTYPE; v_page photobooks.pages%ROWTYPE;
  v_elements jsonb; v_current jsonb; v_updated jsonb; v_count integer; v_ordinal bigint;
  v_media uuid; v_variant uuid; v_media_owner uuid; v_usage record; v_revision bigint;
BEGIN
  v_actor:=app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN RAISE EXCEPTION 'copy history denied' USING ERRCODE='42501'; END IF;
  IF p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL OR p_copy_command IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version<1
    OR p_expected_history_version IS NULL OR p_expected_history_version<1
    OR p_is_present IS NULL OR p_confirmed IS DISTINCT FROM true
    OR p_lease_token_hash IS NULL OR p_lease_token_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'invalid copy history' USING ERRCODE='22023';
  END IF;
  SELECT id,expires_at INTO v_session,v_session_expiry FROM account_platform.sessions
    WHERE token_hash=p_session_hash AND account_id=v_actor AND revoked_at IS NULL
      AND expires_at>clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'copy history denied' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::text||':'||p_command::text,0));
  v_fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_page_id,
    p_expected_page_version,p_copy_command,p_expected_history_version,p_is_present,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id=v_actor AND command_id=p_command;
  v_replay:=FOUND;
  IF v_replay AND (v_prior.module<>'M01' OR v_prior.action<>'photobook.canvas_copy.presence'
    OR v_prior.request_hash<>v_fingerprint) THEN
    RAISE EXCEPTION 'copy history command conflict' USING ERRCODE='22023';
  END IF;
  SELECT * INTO v_copy FROM photobooks.canvas_element_copies
    WHERE command_id=p_copy_command AND actor_id=v_actor AND book_id=p_book_id AND page_id=p_page_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'copy history denied' USING ERRCODE='42501'; END IF;
  IF NOT v_replay THEN
    SELECT expires_at INTO v_lease_expiry FROM photobooks.photobook_element_edit_leases
      WHERE page_id=p_page_id AND element_id=v_copy.element_id AND actor_id=v_actor
        AND session_id=v_session AND lease_token_hash=p_lease_token_hash
        AND expires_at>clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'copy history lease denied' USING ERRCODE='42501'; END IF;
  END IF;
  SELECT * INTO v_resource FROM account_platform.resources
    WHERE id=p_book_id AND module='M01' AND kind='photobook'
      AND deleted_at IS NULL AND access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'copy history denied' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM photobooks.photobooks WHERE id=p_book_id AND status IN ('draft','published') FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'copy history denied' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM account_platform.resources WHERE id=p_page_id AND module='M01' AND kind='page'
    AND deleted_at IS NULL AND access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'copy history denied' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_page FROM photobooks.pages WHERE id=p_page_id AND book_id=p_book_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'copy history denied' USING ERRCODE='42501'; END IF;
  IF v_resource.owner_id<>v_actor AND (NOT EXISTS (
    SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_book_id AND g.grantee_id=v_actor AND g.role='editor'
      AND g.revoked_at IS NULL AND s.state='active'
  ) OR (v_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_page_id AND g.grantee_id=v_actor AND g.role='editor'
      AND g.revoked_at IS NULL AND s.state='active'
  ))) THEN RAISE EXCEPTION 'copy history denied' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_copy FROM photobooks.canvas_element_copies WHERE command_id=p_copy_command FOR UPDATE;

  -- Redo restores the frozen copy, independent of later source edits/deletion.
  -- Its destination audience and linked media must still be authorized now.
  IF p_is_present AND v_copy.element_payload->>'type'='image' THEN
    v_media:=(v_copy.element_payload->>'mediaId')::uuid;
    v_variant:=(v_copy.element_payload->>'variantId')::uuid;
    SELECT r.owner_id INTO v_media_owner FROM account_platform.resources r
      JOIN media_library.media m ON m.id=r.id
      WHERE r.id=v_media AND r.module='M02' AND r.kind='media'
        AND r.deleted_at IS NULL AND r.access_mode='standard'
        AND app_internal.can_read_resource(p_session_hash,r.id) FOR SHARE OF r;
    IF NOT FOUND THEN RAISE EXCEPTION 'copy history media denied' USING ERRCODE='42501'; END IF;
    IF v_variant IS NOT NULL THEN
      PERFORM 1 FROM media_library.media_variants WHERE id=v_variant AND media_id=v_media AND state='ready' FOR SHARE;
      IF NOT FOUND THEN RAISE EXCEPTION 'copy history variant denied' USING ERRCODE='42501'; END IF;
    END IF;
    IF EXISTS (
      SELECT 1 FROM (
        SELECT v_resource.owner_id AS id UNION SELECT g.grantee_id FROM account_platform.resource_grants g
          JOIN account_platform.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=CASE WHEN v_page.access_mode='private' THEN p_page_id ELSE p_book_id END
            AND g.role IN ('viewer','commenter','editor') AND g.revoked_at IS NULL AND s.state='active'
      ) audience WHERE audience.id<>v_media_owner AND NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=v_media AND g.grantee_id=audience.id
          AND g.role IN ('viewer','commenter','editor') AND g.revoked_at IS NULL AND s.state='active'
      )
    ) THEN RAISE EXCEPTION 'copy history media audience denied' USING ERRCODE='42501'; END IF;
  END IF;
  IF v_session_expiry<=clock_timestamp() THEN RAISE EXCEPTION 'copy history session expired' USING ERRCODE='42501'; END IF;
  IF v_replay THEN RETURN v_prior.result_ref; END IF;
  IF v_page.version<>p_expected_page_version OR v_copy.history_version<>p_expected_history_version
    OR v_copy.is_present=p_is_present THEN RAISE EXCEPTION 'stale copy history' USING ERRCODE='40001'; END IF;
  v_elements:=v_page.content->'elements';
  IF jsonb_typeof(v_elements) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid copy history page' USING ERRCODE='22023'; END IF;
  SELECT count(*),min(ord),(jsonb_agg(item ORDER BY ord)->0) INTO v_count,v_ordinal,v_current
    FROM jsonb_array_elements(v_elements) WITH ORDINALITY entry(item,ord)
    WHERE item->>'id'=v_copy.element_id::text;
  IF p_is_present THEN
    IF v_count<>0 THEN RAISE EXCEPTION 'copy history target already exists' USING ERRCODE='40001'; END IF;
    SELECT ord INTO v_ordinal FROM jsonb_array_elements(v_elements) WITH ORDINALITY entry(item,ord)
      WHERE item->>'id'=v_copy.next_element_id::text;
    IF v_ordinal IS NULL THEN
      SELECT ord+1 INTO v_ordinal FROM jsonb_array_elements(v_elements) WITH ORDINALITY entry(item,ord)
        WHERE item->>'id'=v_copy.previous_element_id::text;
    END IF;
    v_ordinal:=coalesce(v_ordinal,jsonb_array_length(v_elements)+1);
    UPDATE photobooks.canvas_element_copies SET restore_ordinal=v_ordinal WHERE command_id=p_copy_command;
    SELECT jsonb_agg(item ORDER BY position) INTO v_updated FROM (
      SELECT item,ord*2 AS position FROM jsonb_array_elements(v_elements) WITH ORDINALITY entry(item,ord)
      UNION ALL SELECT v_copy.element_payload,v_ordinal*2-1
    ) restored;
    IF v_media IS NOT NULL THEN
      PERFORM app_internal.register_media_usage_link(p_session_hash,
        md5(p_command::text||':m02-copy-redo')::uuid,v_media,v_variant,'M01',p_page_id,
        v_copy.element_id,'photobook_page',true);
    END IF;
  ELSE
    IF v_count<>1 OR v_current IS DISTINCT FROM v_copy.element_payload THEN
      RAISE EXCEPTION 'copy history target changed' USING ERRCODE='40001';
    END IF;
    UPDATE photobooks.canvas_element_copies SET
      previous_element_id=CASE WHEN v_ordinal>1 THEN (v_elements->(v_ordinal::integer-2)->>'id')::uuid END,
      next_element_id=(v_elements->v_ordinal::integer->>'id')::uuid,
      restore_ordinal=v_ordinal WHERE command_id=p_copy_command;
    -- A copied locked element can undo its own creation. Unlock only this exact
    -- actor-owned frozen payload inside the same transaction before removal.
    IF v_current->>'locked'='true' THEN
      UPDATE photobooks.pages SET content=jsonb_set(content,
        ARRAY['elements',(v_ordinal-1)::text,'locked'],'false'::jsonb) WHERE id=p_page_id;
    END IF;
    SELECT coalesce(jsonb_agg(item ORDER BY ord),'[]'::jsonb) INTO v_updated
      FROM jsonb_array_elements(v_elements) WITH ORDINALITY entry(item,ord)
      WHERE item->>'id'<>v_copy.element_id::text;
    FOR v_usage IN SELECT id FROM media_library.media_usage_links WHERE consumer_module='M01'
      AND consumer_resource_id=p_page_id AND placement_id=v_copy.element_id AND revoked_at IS NULL ORDER BY id
    LOOP
      PERFORM app_internal.revoke_media_usage_link_by_consumer(p_session_hash,
        md5(p_command::text||':'||v_usage.id::text)::uuid,v_usage.id,'M01',p_page_id,v_copy.element_id,true);
    END LOOP;
  END IF;
  UPDATE photobooks.pages SET content=jsonb_set(content,'{elements}',v_updated),
    version=version+1,updated_at=clock_timestamp() WHERE id=p_page_id;
  UPDATE photobooks.canvas_element_copies SET is_present=p_is_present,history_version=history_version+1
    WHERE command_id=p_copy_command;
  UPDATE photobooks.photobooks SET status='draft',version=version+1,updated_at=clock_timestamp()
    WHERE id=p_book_id RETURNING version INTO v_revision;
  UPDATE account_platform.resources SET version=version+1 WHERE id IN (p_book_id,p_page_id);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(v_actor,p_command,'M01','photobook.canvas_copy.presence',v_fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),v_actor,p_command,'M01','photobook.canvas_copy.presence',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),v_actor,p_command,'M01',p_book_id,v_revision,'photobook.canvas.copy_presence_changed');
  IF v_session_expiry<=clock_timestamp() OR v_lease_expiry<=clock_timestamp() THEN
    RAISE EXCEPTION 'copy history session or lease expired' USING ERRCODE='42501';
  END IF;
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.set_photobook_copy_presence(text,uuid,uuid,uuid,bigint,uuid,bigint,boolean,boolean,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.set_photobook_copy_presence(text,uuid,uuid,uuid,bigint,uuid,bigint,boolean,boolean,text)
  TO ourspace_owner,ourspace_runtime;
