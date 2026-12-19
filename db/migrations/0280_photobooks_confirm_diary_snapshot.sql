-- DI-04. The same projection is used to preview and to recheck consent at insertion.
CREATE FUNCTION app_internal.preview_diary_snapshot(
  p_session_hash text, p_entry uuid, p_book uuid, p_page uuid, p_media uuid[]
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid := app_internal.session_actor(p_session_hash);
  entry photobooks.diary_entries%ROWTYPE;
  book photobooks.photobooks%ROWTYPE;
  page photobooks.pages%ROWTYPE;
  readers uuid[];
  audience jsonb;
  attachments jsonb;
  state jsonb;
BEGIN
  IF actor IS NULL OR p_entry IS NULL OR p_book IS NULL OR p_media IS NULL
    OR cardinality(p_media)>30
    OR cardinality(p_media)<>(SELECT count(DISTINCT id) FROM unnest(p_media) AS selected(id)) THEN
    RAISE EXCEPTION 'invalid snapshot preview' USING ERRCODE='22023';
  END IF;
  SELECT e.* INTO entry FROM photobooks.diary_entries e
    JOIN account_platform.resources r ON r.id=e.id
    WHERE e.id=p_entry AND r.module='M01' AND r.kind='diary_entry'
      AND e.owner_id=actor AND r.owner_id=actor AND r.deleted_at IS NULL
      AND e.status NOT IN ('archived','trashed');
  IF NOT FOUND THEN RAISE EXCEPTION 'snapshot source denied' USING ERRCODE='42501'; END IF;

  SELECT b.* INTO book FROM photobooks.photobooks b
    WHERE b.id=p_book AND b.status NOT IN ('archived','trashed')
      AND app_internal.can_read_resource(p_session_hash,b.id)
      AND (b.owner_id=actor OR EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
        WHERE g.resource_id=b.id AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL
      ));
  IF NOT FOUND THEN RAISE EXCEPTION 'snapshot book denied' USING ERRCODE='42501'; END IF;
  IF p_page IS NOT NULL THEN
    SELECT p.* INTO page FROM photobooks.pages p
      JOIN account_platform.resources r ON r.id=p.id AND r.deleted_at IS NULL
      WHERE p.id=p_page AND p.book_id=p_book
        AND app_internal.can_read_photobook_page(p_session_hash,p_book,p_page)
        AND (book.owner_id=actor OR p.access_mode='inherited' OR EXISTS (
          SELECT FROM account_platform.resource_grants g
          JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
          WHERE g.resource_id=p.id AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL
        ));
    IF NOT FOUND THEN RAISE EXCEPTION 'snapshot page denied' USING ERRCODE='42501'; END IF;
  END IF;

  SELECT array_agg(a.id ORDER BY a.id), jsonb_agg(jsonb_build_object(
      'self',a.id=actor, 'owner',a.id=book.owner_id,
      'name',coalesce(profile.display_name,'Người đồng hành')
    ) ORDER BY a.id) INTO readers,audience
    FROM account_platform.accounts a
    LEFT JOIN account_platform.profiles profile ON profile.user_id=a.id
    WHERE a.state='active' AND CASE WHEN p_page IS NULL
      THEN app_internal.resource_actor_can_read(a.id,p_book)
      ELSE app_internal.photobook_actor_can_read_page(a.id,p_book,p_page) END;
  IF readers IS NULL OR NOT (actor=ANY(readers)) THEN
    RAISE EXCEPTION 'snapshot audience denied' USING ERRCODE='42501';
  END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id',u.id,'mediaId',u.media_id,'variantId',u.variant_id,'title',u.media_title
    ) ORDER BY u.id),'[]'::jsonb) INTO attachments
    FROM app_internal.read_diary_media_usage_links(p_session_hash,p_entry) u
    WHERE u.id=ANY(p_media) AND NOT EXISTS (
      SELECT FROM unnest(readers) AS reader(id)
      WHERE NOT app_internal.media_actor_can_read(reader.id,u.media_id)
    );
  IF jsonb_array_length(attachments)<>cardinality(p_media) THEN
    RAISE EXCEPTION 'snapshot media denied' USING ERRCODE='42501';
  END IF;
  state := jsonb_build_object('entryVersion',entry.version,'bookVersion',book.version::text,
    'pageVersion',page.version,'accessMode',coalesce(page.access_mode,'inherited'),
    'title',coalesce(page.title,'Page mới'), 'bookTitle',book.title,'readers',audience,
    'text',entry.event_date::text||E'\n'||coalesce(entry.title,'')||E'\n\n'||entry.body,
    'media',attachments);
  RETURN state || jsonb_build_object('confirmation',encode(sha256(convert_to(
    jsonb_build_array(actor,p_entry,p_book,p_page,readers,state)::text,'UTF8')),'hex'));
END;
$fn$;

CREATE FUNCTION app_internal.insert_confirmed_diary_snapshot(
  p_session_hash text, p_command uuid, p_entry uuid, p_book uuid, p_page uuid,
  p_media uuid[], p_confirmation text
) RETURNS TABLE(snapshot_id uuid, page_id uuid, page_version bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid := app_internal.session_actor(p_session_hash);
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  preview jsonb;
  target_page uuid := p_page;
  target_version bigint;
  result record;
BEGIN
  IF actor IS NULL OR p_command IS NULL OR p_confirmation IS NULL OR p_confirmation !~ '^[a-f0-9]{64}$'
    OR p_entry IS NULL OR p_book IS NULL OR p_media IS NULL THEN
    RAISE EXCEPTION 'invalid snapshot confirmation' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint := encode(sha256(convert_to(jsonb_build_array(
    p_entry,p_book,p_page,p_media,p_confirmation
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'diary.snapshot.confirm' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'snapshot command conflict' USING ERRCODE='22023';
    END IF;
    RETURN QUERY SELECT d.id,p.id,p.version FROM photobooks.diary_snapshot_provenance d
      JOIN photobooks.pages p ON p.id=d.page_id
      WHERE d.id=prior.result_ref AND d.snapshot_by=actor AND p.book_id=p_book
        AND app_internal.can_read_photobook_page(p_session_hash,p_book,p.id);
    IF NOT FOUND THEN RAISE EXCEPTION 'snapshot replay denied' USING ERRCODE='42501'; END IF;
    RETURN;
  END IF;

  -- Check access before locking the destination. Recompute after taking the
  -- same resource locks used by grant, revoke and Page privacy commands.
  PERFORM app_internal.preview_diary_snapshot(p_session_hash,p_entry,p_book,p_page,p_media);
  PERFORM FROM photobooks.diary_entries WHERE id=p_entry FOR SHARE;
  PERFORM FROM account_platform.resources WHERE id=p_book FOR UPDATE;
  PERFORM FROM photobooks.photobooks WHERE id=p_book FOR UPDATE;
  IF p_page IS NOT NULL THEN
    PERFORM FROM account_platform.resources WHERE id=p_page FOR UPDATE;
    PERFORM FROM photobooks.pages WHERE id=p_page FOR UPDATE;
  END IF;
  PERFORM FROM account_platform.resources r
    JOIN app_internal.read_diary_media_usage_links(p_session_hash,p_entry) u ON u.media_id=r.id
    WHERE u.id=ANY(p_media) ORDER BY r.id FOR SHARE OF r;
  preview := app_internal.preview_diary_snapshot(p_session_hash,p_entry,p_book,p_page,p_media);
  IF preview->>'confirmation' IS DISTINCT FROM p_confirmation THEN
    RAISE EXCEPTION 'snapshot confirmation stale' USING ERRCODE='40001';
  END IF;
  IF target_page IS NULL THEN
    target_page := app_internal.create_photobook_page(
      p_session_hash,gen_random_uuid(),p_book,(preview->>'bookVersion')::bigint,NULL,NULL);
    SELECT version INTO target_version FROM photobooks.pages WHERE id=target_page;
  ELSE
    target_version := (preview->>'pageVersion')::bigint;
  END IF;
  SELECT * INTO STRICT result FROM app_internal.create_diary_photobook_snapshot(
    p_session_hash,gen_random_uuid(),p_entry,(preview->>'entryVersion')::bigint,
    p_book,target_page,target_version,p_media,true);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','diary.snapshot.confirm',fingerprint,result.snapshot_id);
  RETURN QUERY SELECT result.snapshot_id,target_page,result.page_version;
END;
$fn$;

REVOKE EXECUTE ON FUNCTION app_internal.create_diary_photobook_snapshot(text,uuid,uuid,bigint,uuid,uuid,bigint,uuid[],boolean)
  FROM ourspace_runtime;
REVOKE ALL ON FUNCTION app_internal.preview_diary_snapshot(text,uuid,uuid,uuid,uuid[]),
  app_internal.insert_confirmed_diary_snapshot(text,uuid,uuid,uuid,uuid,uuid[],text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.preview_diary_snapshot(text,uuid,uuid,uuid,uuid[]),
  app_internal.insert_confirmed_diary_snapshot(text,uuid,uuid,uuid,uuid,uuid[],text) TO ourspace_runtime;
