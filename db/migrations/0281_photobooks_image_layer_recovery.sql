-- M01 PB-07 AC-21/32. Use the same short-lived, actor-bound recovery records
-- as the other Canvas layers. Keep removal on the audited M02 unlink path.
DO $migration$
DECLARE
  definition text;
  anchor text;
BEGIN
  definition := pg_get_functiondef(
    'app_internal.unlink_photobook_page_media(text,uuid,uuid,uuid,bigint,uuid,boolean)'::regprocedure
  );
  anchor := $sql$usage_command:=md5(p_command::text||':m02-photobook-page-media-unlink')::uuid;$sql$;
  IF strpos(definition,anchor)=0 THEN RAISE EXCEPTION 'Missing image unlink boundary'; END IF;
  EXECUTE replace(definition,anchor,$patch$
  IF (SELECT count(*) FROM jsonb_array_elements(elements) e WHERE e->>'id'=p_element_id::text)<>1 THEN
    RAISE EXCEPTION 'Ambiguous image placement' USING ERRCODE='40001';
  END IF;
  DELETE FROM app_internal.photobook_canvas_element_recovery WHERE expires_at<=clock_timestamp();
  INSERT INTO app_internal.photobook_canvas_element_recovery
    (delete_command_id,actor_id,book_id,page_id,element_id,element_payload,element_ordinal,expires_at)
  SELECT p_command,actor,p_book_id,p_page_id,p_element_id,entry.item,entry.ord,clock_timestamp()+interval '30 minutes'
  FROM jsonb_array_elements(elements) WITH ORDINALITY entry(item,ord)
  WHERE entry.item->>'id'=p_element_id::text AND entry.item->>'type'='image'
    AND entry.item->>'locked' IS DISTINCT FROM 'true';
  IF NOT FOUND THEN RAISE EXCEPTION 'Image removal denied' USING ERRCODE='42501'; END IF;
  $patch$ || anchor);

  -- The existing public-facing restore requires a lease and dispatches to this
  -- internal function only for the authorized actor and exact removed layer.
  definition := pg_get_functiondef(
    'app_internal.restore_photobook_canvas_element(text,uuid,uuid,uuid,bigint,uuid,boolean)'::regprocedure
  );
  anchor := $sql$IF element_count<>0 THEN RAISE EXCEPTION 'photobook canvas element already exists' USING ERRCODE='40001'; END IF;$sql$;
  IF strpos(definition,anchor)=0 THEN RAISE EXCEPTION 'Missing element restore boundary'; END IF;
  EXECUTE replace(definition,anchor,anchor || $patch$
  IF recovery.element_payload->>'type'='image' THEN
    DECLARE
      v_media uuid := (recovery.element_payload->>'mediaId')::uuid;
      v_variant uuid := (recovery.element_payload->>'variantId')::uuid;
      v_owner uuid;
      v_audience uuid;
    BEGIN
      SELECT r.owner_id INTO v_owner
      FROM account_platform.resources r JOIN media_library.media m ON m.id=r.id
      WHERE r.id=v_media AND r.module='M02' AND r.kind='media'
        AND r.deleted_at IS NULL AND r.access_mode='standard'
        AND app_internal.can_read_resource(p_session_hash,r.id)
      FOR SHARE OF r,m;
      IF NOT FOUND THEN RAISE EXCEPTION 'Image recovery denied' USING ERRCODE='42501'; END IF;
      IF v_variant IS NOT NULL THEN
        PERFORM 1 FROM media_library.media_variants
          WHERE id=v_variant AND media_id=v_media AND state='ready' FOR SHARE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Image variant unavailable' USING ERRCODE='42501'; END IF;
      END IF;

      -- Never widen the source ACL as a side effect of Undo.
      FOR v_audience IN
        SELECT book_resource.owner_id
        UNION SELECT g.grantee_id FROM account_platform.resource_grants g
          JOIN account_platform.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=CASE WHEN current_page.access_mode='private' THEN p_page_id ELSE p_book_id END
            AND g.role IN ('viewer','commenter','editor') AND g.revoked_at IS NULL AND s.state='active'
      LOOP
        IF v_audience<>v_owner THEN
          PERFORM 1 FROM account_platform.resource_grants g
            JOIN account_platform.couple_spaces s ON s.id=g.space_id
            WHERE g.resource_id=v_media AND g.grantee_id=v_audience
              AND g.role IN ('viewer','commenter','editor') AND g.revoked_at IS NULL AND s.state='active'
            FOR SHARE OF g,s;
          IF NOT FOUND THEN RAISE EXCEPTION 'Image audience denied' USING ERRCODE='42501'; END IF;
        END IF;
      END LOOP;
      PERFORM app_internal.register_media_usage_link(
        p_session_hash,md5(p_command::text||':m02-photobook-image-restore')::uuid,
        v_media,v_variant,'M01',p_page_id,recovery.element_id,'photobook_page',true
      );
    END;
  END IF;
  $patch$);
END;
$migration$;
