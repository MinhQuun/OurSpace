DO $migration$
DECLARE
  definition text;
  original text;
  replacement text;
  marker text;
BEGIN
  SELECT pg_get_functiondef('app_internal.read_owned_photobook_publication(text,uuid,uuid)'::regprocedure)
    INTO definition;
  original := $old$'background', snapshot.value#>'{content,background}'$old$;
  replacement := $new$'background', CASE
          WHEN (snapshot.value#>'{content,background}')->>'type'='image'
            AND NOT EXISTS (
              SELECT 1 FROM media_library.media media
              WHERE media.id=CASE WHEN pg_input_is_valid((snapshot.value#>'{content,background}')->>'mediaId','uuid')
                THEN ((snapshot.value#>'{content,background}')->>'mediaId')::uuid END
                AND app_internal.can_read_resource(p_session_hash,media.id)
            ) THEN NULL
          ELSE snapshot.value#>'{content,background}' END$new$;
  IF position(original IN definition)=0 THEN
    RAISE EXCEPTION 'photobook publication history background marker changed';
  END IF;
  definition:=replace(definition,original,replacement);
  EXECUTE definition;

  -- The compatibility publication restore entry point must enforce the same
  -- current asset ACL that the draft-revision restore path enforces.
  SELECT pg_get_functiondef('app_internal.restore_photobook_publication(text,uuid,uuid,uuid,bigint,boolean)'::regprocedure)
    INTO definition;
  marker := '  SELECT count(*) INTO page_count FROM photobooks.pages WHERE book_id=p_book_id;';
  replacement := $restore$
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(target.pages) page
    JOIN photobooks.pages live_page ON live_page.id=CASE WHEN pg_input_is_valid(page->>'id','uuid') THEN (page->>'id')::uuid END
      AND live_page.book_id=p_book_id
    CROSS JOIN LATERAL (SELECT page#>'{content,background}' AS background) choice
    LEFT JOIN media_library.media media ON media.id=CASE
      WHEN pg_input_is_valid(choice.background->>'mediaId','uuid') THEN (choice.background->>'mediaId')::uuid END
    WHERE choice.background->>'type'='image'
      AND (media.id IS NULL OR NOT app_internal.can_read_resource(p_session_hash,media.id))
  ) OR EXISTS (
    SELECT 1 FROM jsonb_array_elements(target.pages) page
    JOIN photobooks.pages live_page ON live_page.id=CASE WHEN pg_input_is_valid(page->>'id','uuid') THEN (page->>'id')::uuid END
      AND live_page.book_id=p_book_id
    CROSS JOIN LATERAL (SELECT page#>'{content,background}' AS background) choice
    JOIN media_library.media media ON media.id=CASE
      WHEN pg_input_is_valid(choice.background->>'mediaId','uuid') THEN (choice.background->>'mediaId')::uuid END
    JOIN account_platform.resources media_resource ON media_resource.id=media.id
    WHERE choice.background->>'type'='image'
      AND EXISTS (
        SELECT 1 FROM account_platform.resource_grants audience
        JOIN account_platform.couple_memberships audience_membership
          ON audience_membership.space_id=audience.space_id AND audience_membership.account_id=audience.grantee_id
        WHERE audience.resource_id=CASE WHEN coalesce(page->>'accessMode',live_page.access_mode)='private' THEN live_page.id ELSE p_book_id END
          AND audience.role IN ('viewer','commenter','editor') AND audience.revoked_at IS NULL
          AND audience_membership.space_state='active' AND audience.grantee_id<>media_resource.owner_id
          AND NOT EXISTS (
            SELECT 1 FROM account_platform.resource_grants source_grant
            JOIN account_platform.couple_memberships source_membership
              ON source_membership.space_id=source_grant.space_id AND source_membership.account_id=source_grant.grantee_id
            WHERE source_grant.resource_id=media.id AND source_grant.grantee_id=audience.grantee_id
              AND source_grant.role IN ('viewer','commenter','editor') AND source_grant.revoked_at IS NULL
              AND source_membership.space_state='active'
          )
      )
  ) THEN
    RAISE EXCEPTION 'photobook restore background is not shared with current page readers' USING ERRCODE='42501';
  END IF;
  SELECT count(*) INTO page_count FROM photobooks.pages WHERE book_id=p_book_id;$restore$;
  IF position(marker IN definition)=0 THEN
    RAISE EXCEPTION 'photobook publication restore background marker changed';
  END IF;
  definition:=replace(definition,marker,replacement);
  EXECUTE definition;

  -- Publication restore revokes stale media placements before rebuilding
  -- active links from its snapshot. Treat an image background as a placement
  -- owned by the page so media deletion/usage views continue to account for it.
  SELECT pg_get_functiondef('app_internal.restore_photobook_draft_revision(text,uuid,uuid,uuid,bigint,boolean)'::regprocedure)
    INTO definition;
  marker := $marker$  UPDATE photobooks.photobooks SET title=target.title,description=target.description,$marker$;
  replacement := $restore$
  FOR media_record IN
    SELECT (page->>'id')::uuid AS page_id,
      (page#>>'{content,background,mediaId}')::uuid AS media_id
    FROM jsonb_array_elements(target.pages) page
    WHERE page#>>'{content,background,type}'='image'
      AND pg_input_is_valid(page#>>'{content,background,mediaId}','uuid')
      AND NOT EXISTS (
        SELECT 1 FROM media_library.media_usage_links usage
        WHERE usage.media_id=(page#>>'{content,background,mediaId}')::uuid
          AND usage.variant_id IS NULL AND usage.consumer_module='M01'
          AND usage.consumer_resource_id=(page->>'id')::uuid
          AND usage.placement_id=(page->>'id')::uuid
          AND usage.usage_type='photobook_page' AND usage.revoked_at IS NULL
      )
  LOOP
    PERFORM app_internal.register_media_usage_link(
      p_session_hash,
      md5(p_command::text||':restore-background:'||media_record.page_id::text)::uuid,
      media_record.media_id,NULL,'M01',media_record.page_id,media_record.page_id,'photobook_page',true
    );
  END LOOP;

  UPDATE photobooks.photobooks SET title=target.title,description=target.description,$restore$;
  IF position(marker IN definition)=0 THEN
    RAISE EXCEPTION 'photobook restore background usage marker changed';
  END IF;
  definition:=replace(definition,marker,replacement);
  EXECUTE definition;

  SELECT pg_get_functiondef('app_internal.restore_photobook_publication(text,uuid,uuid,uuid,bigint,boolean)'::regprocedure)
    INTO definition;
  marker := $marker$  UPDATE photobooks.photobooks SET title=target.title,description=target.description,$marker$;
  IF position(marker IN definition)=0 THEN
    RAISE EXCEPTION 'photobook publication restore background usage marker changed';
  END IF;
  definition:=replace(definition,marker,replacement);
  EXECUTE definition;
END;
$migration$;
