CREATE FUNCTION app_internal.create_photobook_page(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_expected_book_version bigint,
  p_source_page_id uuid DEFAULT NULL,
  p_expected_page_version bigint DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  owner_id uuid;
  current_book m01.photobooks%ROWTYPE;
  source_page m01.pages%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  page_id uuid;
  page_position bigint;
  page_title text := 'Page mới';
  page_content jsonb := '{"elements":[]}'::jsonb;
  page_access text := 'inherited';
  request_hash text;
  event_revision bigint;
  action_name text;
  event_name text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL
    OR p_expected_book_version IS NULL OR p_expected_book_version<1
    OR ((p_source_page_id IS NULL)<>(p_expected_page_version IS NULL))
    OR (p_expected_page_version IS NOT NULL AND p_expected_page_version<1) THEN
    RAISE EXCEPTION 'invalid photobook page creation' USING ERRCODE='22023';
  END IF;

  action_name:=CASE WHEN p_source_page_id IS NULL THEN 'photobook.page.add' ELSE 'photobook.page.duplicate' END;
  event_name:=CASE WHEN p_source_page_id IS NULL THEN 'photobook.page.added' ELSE 'photobook.page.duplicated' END;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text,0));
  request_hash:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_expected_book_version,
    p_source_page_id,p_expected_page_version)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>action_name OR prior.request_hash<>request_hash THEN
      RAISE EXCEPTION 'photobook page command conflict' USING ERRCODE='22023';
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
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook page creation denied' USING ERRCODE='42501'; END IF;
  owner_id:=current_book.owner_id;
  IF current_book.version<p_expected_book_version THEN
    RAISE EXCEPTION 'future photobook version' USING ERRCODE='22023';
  END IF;

  IF p_source_page_id IS NOT NULL THEN
    SELECT p.* INTO source_page FROM m01.pages p
    JOIN m10.resources pr ON pr.id=p.id
    WHERE p.id=p_source_page_id AND p.book_id=p_book_id AND pr.deleted_at IS NULL
      AND app_internal.can_read_photobook_page(p_session_hash,p_book_id,p.id)
    FOR UPDATE OF p,pr;
    IF NOT FOUND THEN RAISE EXCEPTION 'photobook source page denied' USING ERRCODE='42501'; END IF;
    IF source_page.version<>p_expected_page_version THEN
      RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001';
    END IF;
    page_title:=source_page.title;
    page_access:=source_page.access_mode;
    page_content:=jsonb_set(
      source_page.content,
      '{elements}',
      coalesce((
        SELECT jsonb_agg(
          CASE WHEN jsonb_typeof(item.value)='object'
            THEN jsonb_set(item.value,'{id}',to_jsonb(gen_random_uuid()::text),true)
            ELSE item.value END
          ORDER BY item.ordinality
        )
        FROM jsonb_array_elements(coalesce(source_page.content->'elements','[]'::jsonb))
          WITH ORDINALITY AS item(value,ordinality)
      ),'[]'::jsonb),
      true
    );
  END IF;

  SELECT coalesce(max(p.page_order),0)+1 INTO page_position
  FROM m01.pages p JOIN m10.resources pr ON pr.id=p.id
  WHERE p.book_id=p_book_id AND pr.deleted_at IS NULL;
  page_id:=gen_random_uuid();
  INSERT INTO m10.resources(id,module,kind,owner_id,access_mode)
    VALUES(page_id,'M01','page',owner_id,'standard');
  INSERT INTO m01.pages(id,book_id,owner_id,page_order,title,content,access_mode)
    VALUES(page_id,p_book_id,owner_id,page_position,page_title,page_content,page_access);
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1,
    status=CASE WHEN published_publication_id IS NOT NULL THEN 'draft' ELSE status END
    WHERE id=p_book_id RETURNING version INTO event_revision;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;

  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01',action_name,request_hash,page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01',action_name,page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,event_revision,event_name);
  RETURN page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.create_photobook_page(text,uuid,uuid,bigint,uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.create_photobook_page(text,uuid,uuid,bigint,uuid,bigint)
  TO ourspace_runtime;

