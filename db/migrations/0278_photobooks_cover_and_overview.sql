-- PB-02: keep the original transaction private and route both signatures through
-- the same cover identity check, including clients retrying a pre-0278 command.
ALTER FUNCTION app_internal.register_photobook_with_presentation(text,uuid,text,text,text,text,text,text,jsonb)
  RENAME TO register_photobook_presentation_base;
REVOKE ALL ON FUNCTION app_internal.register_photobook_presentation_base(text,uuid,text,text,text,text,text,text,jsonb)
  FROM PUBLIC, ourspace_runtime;

CREATE FUNCTION app_internal.register_photobook_with_presentation(
  p_session_hash text, p_command uuid, p_title text, p_description text,
  p_orientation text, p_theme text, p_template_id text, p_share_role text,
  p_template_elements jsonb, p_cover uuid
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid := app_internal.session_actor(p_session_hash);
  target uuid;
  replay boolean;
  media_owner uuid;
  audience uuid;
  source_space uuid;
BEGIN
  IF actor IS NULL OR p_command IS NULL THEN
    RAISE EXCEPTION 'invalid book session or command' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  SELECT EXISTS (SELECT FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command) INTO replay;

  target := app_internal.register_photobook_presentation_base(
    p_session_hash,p_command,p_title,p_description,p_orientation,p_theme,p_template_id,
    p_share_role,p_template_elements);
  IF replay THEN
    -- An exact retry never adds a new link or resurrects a revoked one.
    IF p_cover IS DISTINCT FROM (SELECT u.media_id FROM media_library.media_usage_links u
        WHERE u.consumer_module='M01' AND u.consumer_resource_id=target
          AND u.placement_id=target AND u.usage_type='cover') THEN
      RAISE EXCEPTION 'photobook command conflict' USING ERRCODE='22023';
    END IF;
    RETURN target;
  END IF;
  IF p_cover IS NULL THEN RETURN target; END IF;

  SELECT r.owner_id INTO media_owner FROM account_platform.resources r
    WHERE r.id=p_cover AND r.module='M02' AND r.kind='media'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
      AND EXISTS (SELECT FROM app_internal.read_media_preview_source(p_session_hash,p_cover))
    FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'cover denied' USING ERRCODE='42501'; END IF;

  -- Creating a Book never implicitly grants access to its M02 source.
  FOR audience IN SELECT actor UNION SELECT g.grantee_id FROM account_platform.resource_grants g
    WHERE g.resource_id=target AND g.revoked_at IS NULL
  LOOP
    IF audience=media_owner THEN CONTINUE; END IF;
    SELECT g.space_id INTO source_space FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
      WHERE g.resource_id=p_cover AND g.grantee_id=audience AND g.revoked_at IS NULL
        AND g.role IN ('viewer','commenter','editor') FOR SHARE OF g,s;
    IF NOT FOUND THEN RAISE EXCEPTION 'cover denied' USING ERRCODE='42501'; END IF;
    PERFORM app_internal.lock_active_space_write(p_session_hash,source_space);
  END LOOP;
  INSERT INTO media_library.media_usage_links(
    media_id,consumer_module,consumer_resource_id,placement_id,usage_type,created_by
  ) VALUES(p_cover,'M01',target,target,'cover',actor);
  RETURN target;
END;
$fn$;

CREATE FUNCTION app_internal.register_photobook_with_presentation(
  text,uuid,text,text,text,text,text,text,jsonb
) RETURNS uuid LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT app_internal.register_photobook_with_presentation($1,$2,$3,$4,$5,$6,$7,$8,$9,NULL::uuid)
$fn$;

-- PB-03: a reader gets only the current publication's activity. Theme and
-- cover are creation choices. No Page content, event payload or storage key
-- is returned, even when the caller has edit access.
CREATE FUNCTION app_internal.photobook_presentation(p_session_hash text,p_book uuid,p_source text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  WITH access AS (
    SELECT b.*, p.publication_version,p.published_at,
      (b.owner_id=actor.id OR (g.role='editor' AND b.status<>'archived')) AS editable,
      g.role, g.grantee_id
    FROM photobooks.photobooks b
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS id) actor
    LEFT JOIN photobooks.photobook_publications p
      ON p.book_id=b.id AND p.id=b.published_publication_id
    LEFT JOIN LATERAL (
      SELECT grant_row.role,grant_row.grantee_id FROM account_platform.resource_grants grant_row
      JOIN account_platform.couple_spaces space ON space.id=grant_row.space_id AND space.state='active'
      WHERE grant_row.resource_id=b.id AND grant_row.revoked_at IS NULL
        AND grant_row.role IN ('viewer','commenter','editor')
        AND (actor.id=b.owner_id OR grant_row.grantee_id=actor.id)
      LIMIT 1
    ) g ON true
    WHERE b.id=p_book AND b.status<>'trashed'
      AND (b.owner_id=actor.id OR g.grantee_id=actor.id)
      AND app_internal.can_read_resource(p_session_hash,b.id)
  )
  SELECT jsonb_build_object(
    'theme',b.theme,
    'owner',coalesce(owner_profile.display_name,'Người dùng OurSpace'),
    'collaborator',CASE WHEN b.role IS NOT NULL THEN jsonb_build_object(
      'name',coalesce(partner.display_name,'Người đồng hành'),'role',b.role) END,
    'publicationVersion',b.publication_version::text,
    'coverMediaId',(
      SELECT u.media_id FROM media_library.media_usage_links u
      WHERE u.consumer_module='M01' AND u.consumer_resource_id=b.id AND u.placement_id=b.id
        AND u.usage_type='cover' AND u.revoked_at IS NULL
        AND EXISTS (SELECT FROM app_internal.read_media_preview_source(p_session_hash,u.media_id))
    ),
    'activity',CASE WHEN b.editable AND p_source<>'published' THEN (
      SELECT coalesce(jsonb_agg(jsonb_build_object('action',a.action,'at',a.recorded_at)
        ORDER BY a.recorded_at DESC),'[]'::jsonb)
      FROM (SELECT action,recorded_at FROM app_internal.audit_events
        WHERE module='M01' AND resource_id=b.id
          AND action IN ('photobook.register','photobook.duplicate','photobook.publish',
            'photobook.orientation','photobook.orientation_restore')
        ORDER BY recorded_at DESC LIMIT 3) a
    ) ELSE jsonb_build_array(jsonb_build_object('action','photobook.publish','at',b.published_at)) END
  )
  FROM access b
  LEFT JOIN account_platform.profiles owner_profile ON owner_profile.user_id=b.owner_id
  LEFT JOIN account_platform.profiles partner ON partner.user_id=b.grantee_id
  WHERE (p_source IN ('current','draft') AND b.editable)
    OR (p_source IN ('current','published') AND b.publication_version IS NOT NULL)
$fn$;

REVOKE ALL ON FUNCTION
  app_internal.register_photobook_with_presentation(text,uuid,text,text,text,text,text,text,jsonb),
  app_internal.register_photobook_with_presentation(text,uuid,text,text,text,text,text,text,jsonb,uuid),
  app_internal.photobook_presentation(text,uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION
  app_internal.register_photobook_with_presentation(text,uuid,text,text,text,text,text,text,jsonb),
  app_internal.register_photobook_with_presentation(text,uuid,text,text,text,text,text,text,jsonb,uuid),
  app_internal.photobook_presentation(text,uuid,text) TO ourspace_runtime;
