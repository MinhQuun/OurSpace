DO $migration$
DECLARE
  definition text;
  original text;
  replacement text;
  marker text;
BEGIN
  -- Draft and publication read models expose an image background only while
  -- the requesting account can still read that source media.
  SELECT pg_get_functiondef('app_internal.read_photobook_source(text,uuid,text)'::regprocedure)
    INTO definition;
  original := $old$'background',snapshot.value#>'{content,background}'$old$;
  replacement := $new$'background',CASE
        WHEN (snapshot.value#>'{content,background}')->>'type'='image'
          AND NOT EXISTS (
            SELECT 1 FROM media_library.media media
            WHERE media.id=CASE WHEN pg_input_is_valid((snapshot.value#>'{content,background}')->>'mediaId','uuid')
              THEN ((snapshot.value#>'{content,background}')->>'mediaId')::uuid END
              AND app_internal.can_read_resource(p_session_hash,media.id)
          ) THEN NULL
        ELSE snapshot.value#>'{content,background}' END$new$;
  IF length(definition)-length(replace(definition,original,'')) <> 2*length(original) THEN
    RAISE EXCEPTION 'photobook source projection background markers changed';
  END IF;
  definition:=replace(definition,original,replacement);
  EXECUTE definition;

  SELECT pg_get_functiondef('app_internal.read_owned_photobook_draft_revision(text,uuid,uuid)'::regprocedure)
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
    RAISE EXCEPTION 'photobook draft revision background marker changed';
  END IF;
  definition:=replace(definition,original,replacement);
  EXECUTE definition;

  -- Publication is allowed only when each existing page audience can also
  -- read an image used as that page's background.
  SELECT pg_get_functiondef('app_internal.publish_photobook(text,uuid,uuid,bigint,boolean)'::regprocedure)
    INTO definition;
  marker := 'publication_id:=gen_random_uuid();';
  replacement := $publish$
  IF EXISTS (
    SELECT 1 FROM photobooks.pages page
    CROSS JOIN LATERAL (SELECT page.content->'background' AS background) choice
    LEFT JOIN media_library.media media ON media.id=CASE
      WHEN pg_input_is_valid(choice.background->>'mediaId','uuid') THEN (choice.background->>'mediaId')::uuid END
    LEFT JOIN account_platform.resources media_resource ON media_resource.id=media.id
    WHERE page.book_id=p_book_id AND choice.background->>'type'='image'
      AND (media.id IS NULL OR NOT app_internal.can_read_resource(p_session_hash,media.id))
  ) THEN
    RAISE EXCEPTION 'photobook publication background is no longer readable' USING ERRCODE='42501';
  END IF;
  IF EXISTS (
    SELECT 1 FROM photobooks.pages page
    CROSS JOIN LATERAL (SELECT page.content->'background' AS background) choice
    JOIN media_library.media media ON media.id=CASE
      WHEN pg_input_is_valid(choice.background->>'mediaId','uuid') THEN (choice.background->>'mediaId')::uuid END
    JOIN account_platform.resources media_resource ON media_resource.id=media.id
    WHERE page.book_id=p_book_id AND choice.background->>'type'='image'
      AND EXISTS (
        SELECT 1 FROM account_platform.resource_grants audience
        JOIN account_platform.couple_memberships audience_membership
          ON audience_membership.space_id=audience.space_id AND audience_membership.account_id=audience.grantee_id
        WHERE audience.resource_id=CASE WHEN page.access_mode='private' THEN page.id ELSE p_book_id END
          AND audience.role IN ('viewer','commenter','editor') AND audience.revoked_at IS NULL
          AND audience_membership.space_state='active'
          AND audience.grantee_id<>media_resource.owner_id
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
    RAISE EXCEPTION 'photobook publication background is not shared with current page readers' USING ERRCODE='42501';
  END IF;
  publication_id:=gen_random_uuid();$publish$;
  IF position(marker IN definition)=0 THEN
    RAISE EXCEPTION 'photobook publish background marker changed';
  END IF;
  definition:=replace(definition,marker,replacement);
  EXECUTE definition;

  -- Publication restore uses the same audience check before restoring its
  -- immutable snapshot into a new Draft revision.
  SELECT pg_get_functiondef('app_internal.restore_photobook_draft_revision(text,uuid,uuid,uuid,bigint,boolean)'::regprocedure)
    INTO definition;
  marker := '  SELECT count(*) INTO page_count FROM photobooks.pages WHERE book_id=p_book_id;';
  replacement := $restore$
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(target.pages) page
    JOIN photobooks.pages live_page ON live_page.id=CASE WHEN pg_input_is_valid(page->>'id','uuid') THEN (page->>'id')::uuid END
      AND live_page.book_id=p_book_id
    CROSS JOIN LATERAL (SELECT page#>'{content,background}' AS background) choice
    JOIN media_library.media media ON media.id=CASE
      WHEN pg_input_is_valid(choice.background->>'mediaId','uuid') THEN (choice.background->>'mediaId')::uuid END
    JOIN account_platform.resources media_resource ON media_resource.id=media.id
    WHERE choice.background->>'type'='image'
      AND NOT app_internal.can_read_resource(p_session_hash,media.id)
  ) THEN
    RAISE EXCEPTION 'photobook restore background is no longer readable' USING ERRCODE='42501';
  END IF;
  IF EXISTS (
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
          AND audience_membership.space_state='active'
          AND audience.grantee_id<>media_resource.owner_id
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
    RAISE EXCEPTION 'photobook restore background marker changed';
  END IF;
  definition:=replace(definition,marker,replacement);
  EXECUTE definition;
END;
$migration$;
