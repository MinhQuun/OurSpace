-- Stage 13.07: Cross-module Storage Overview (ST-18), My/Shared Export with live download ACL recheck (ST-19),
-- and Automated Backup & Controlled System Restore with D31 dual-control approval (ST-20).
-- Covers M10 D30, D31, P0-M10-07, P0-M10-08, AC-M10-67..78, QA-21..25, QA-32, CT-07, REV-0101.

-- 1. ST-18 Cross-module Storage Overview (strictly ACL + standard + non-deleted before summing/counting).
CREATE FUNCTION app_internal.read_storage_overview(p_session_hash text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_media jsonb;
  v_modules jsonb;
  v_trash_count bigint := 0;
BEGIN
  IF v_actor IS NULL THEN
    RETURN NULL;
  END IF;

  -- Reuse M02 owner-only storage dashboard (never leaks Partner bytes or Secret assets).
  SELECT jsonb_build_object(
    'photoCount', coalesce(d.photo_count, 0),
    'videoCount', coalesce(d.video_count, 0),
    'logicalAssetCount', coalesce(d.logical_asset_count, 0),
    'trashAssetCount', coalesce(d.trash_asset_count, 0),
    'originalBytes', coalesce(d.original_bytes, 0),
    'previewVariantBytes', coalesce(d.preview_variant_bytes, 0),
    'trashBytes', coalesce(d.trash_bytes, 0),
    'totalBytes', coalesce(d.total_bytes, 0)
  )
  INTO v_media
  FROM app_internal.media_storage_dashboard(p_session_hash) d;
  IF v_media IS NULL THEN
    v_media := jsonb_build_object(
      'photoCount', 0, 'videoCount', 0, 'logicalAssetCount', 0, 'trashAssetCount', 0,
      'originalBytes', 0, 'previewVariantBytes', 0, 'trashBytes', 0, 'totalBytes', 0
    );
  END IF;

  -- Cross-module visible item counts (strictly excludes unauthorized, deleted, and conditional/Secret items).
  WITH counts AS (
    SELECT r.module, count(*)::bigint AS item_count
    FROM account_platform.resources r
    WHERE r.deleted_at IS NULL
      AND r.access_mode = 'standard'
      AND app_internal.can_read_resource(p_session_hash, r.id)
      AND (
        r.module <> 'M01'
        OR r.kind <> 'photobook'
        OR r.owner_id = v_actor
        OR EXISTS (
          SELECT 1 FROM photobooks.photobooks pb
          WHERE pb.id = r.id AND pb.status = 'published' AND pb.published_publication_id IS NOT NULL
        )
        OR EXISTS (
          SELECT 1 FROM account_platform.resource_grants g
          JOIN account_platform.couple_spaces s ON s.id = g.space_id
          LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
          WHERE g.resource_id = r.id AND g.grantee_id = v_actor
            AND g.role = 'editor' AND g.revoked_at IS NULL
            AND (
              s.state = 'active'
              OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > clock_timestamp())
            )
        )
      )
      AND (
        r.module <> 'M01'
        OR r.kind <> 'diary_entry'
        OR r.owner_id = v_actor
        OR EXISTS (
          SELECT 1 FROM photobooks.diary_entries de
          WHERE de.id = r.id AND de.status = 'published'
        )
      )
    GROUP BY r.module
  ),
  mods(module) AS (
    VALUES ('M01'),('M02'),('M03'),('M04'),('M05'),('M06'),('M07'),('M08')
  )
  SELECT jsonb_object_agg(m.module, coalesce(c.item_count, 0) ORDER BY m.module)
  INTO v_modules
  FROM mods m
  LEFT JOIN counts c ON c.module = m.module;

  -- M09 visible comments count (caller's own active comments on currently readable targets).
  v_modules := v_modules || jsonb_build_object(
    'M09',
    (
      SELECT count(*)::bigint
      FROM couple_interaction.comments cm
      WHERE cm.author_id = v_actor
        AND cm.state = 'active'
        AND app_internal.m09_target_extra_acl(v_actor, cm.source_module, cm.target_type, cm.target_id)
        AND EXISTS (
          SELECT 1
          FROM app_internal.m09_resolve_target(p_session_hash, cm.source_module, cm.target_type, cm.target_id) rt
          WHERE rt.allowed_view
        )
    )
  );

  SELECT count(*)::bigint INTO v_trash_count
  FROM account_platform.trashed_items t
  WHERE t.owner_id = v_actor AND t.state = 'trashed';

  RETURN jsonb_build_object(
    'accountId', v_actor,
    'media', v_media,
    'moduleCounts', v_modules,
    'trashCount', v_trash_count,
    'excludesPartnerPrivate', true,
    'excludesUnopenedSecrets', true
  );
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_storage_overview(text) FROM PUBLIC;

-- 2. ST-19 My Data & Shared Data Export manifests & live download ACL recheck.
CREATE TABLE account_platform.export_manifests (
  job_id uuid PRIMARY KEY REFERENCES account_platform.export_jobs(id) ON DELETE RESTRICT,
  account_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  scope text NOT NULL CHECK (scope IN ('personal', 'shared')),
  space_id uuid REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT,
  resource_ids uuid[] NOT NULL DEFAULT ARRAY[]::uuid[],
  manifest_sha256 text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  expires_at timestamptz NOT NULL DEFAULT (clock_timestamp() + interval '1 hour'),
  CHECK (expires_at > created_at)
);
ALTER TABLE account_platform.export_manifests ENABLE ROW LEVEL SECURITY;
ALTER TABLE account_platform.export_manifests FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE account_platform.export_manifests FROM PUBLIC;

-- Internal helper to assemble live ACL-filtered export bundle (excludes secrets & unopened Sealed items).
CREATE FUNCTION app_internal.build_live_export_bundle(
  p_session_hash text,
  p_job account_platform.export_jobs,
  p_manifest account_platform.export_manifests
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_profile jsonb;
  v_prefs jsonb;
  v_allowed_ids uuid[] := ARRAY[]::uuid[];
  v_revoked_excluded integer := 0;
  v_rid uuid;
  v_m01_books jsonb;
  v_m01_diary jsonb;
  v_m02_media jsonb;
  v_m03_places jsonb;
  v_m04_trips jsonb;
  v_m05_events jsonb;
  v_m05_anniv jsonb;
  v_m06_goals jsonb;
  v_m07_expenses jsonb;
  v_m07_funds jsonb;
  v_m08_moments jsonb;
  v_m08_letters jsonb;
  v_m08_capsules jsonb;
  v_m09_comments jsonb;
  v_trash jsonb;
BEGIN
  IF v_actor IS NULL OR p_job.account_id <> v_actor THEN
    RETURN NULL;
  END IF;

  -- Re-check every snapshotted resource ID against LIVE ACL, deletion, and scope rules!
  FOREACH v_rid IN ARRAY p_manifest.resource_ids LOOP
    IF EXISTS (
      SELECT 1
      FROM account_platform.resources r
      WHERE r.id = v_rid
        AND r.deleted_at IS NULL
        AND (
          r.access_mode = 'standard'
          OR (
            r.module = 'M08' AND r.kind = 'capsule'
            AND EXISTS (
              SELECT 1 FROM app_internal.available_time_capsules(p_session_hash, r.id)
            )
            AND EXISTS (
              SELECT 1 FROM special_moments.time_capsule_recipients rr
              WHERE rr.capsule_id = r.id AND rr.recipient_id = v_actor AND rr.opened_at IS NOT NULL
            )
          )
        )
        AND (
          (p_manifest.scope = 'personal' AND r.owner_id = v_actor)
          OR (p_manifest.scope = 'shared' AND (
            (r.owner_id = v_actor AND EXISTS (
              SELECT 1 FROM account_platform.resource_grants g
              WHERE g.resource_id = r.id AND g.space_id = p_manifest.space_id AND g.revoked_at IS NULL
            ))
            OR (r.owner_id <> v_actor AND EXISTS (
              SELECT 1 FROM account_platform.resource_grants g
              WHERE g.resource_id = r.id AND g.space_id = p_manifest.space_id
                AND g.grantee_id = v_actor AND g.revoked_at IS NULL
            ))
          ))
        )
        AND app_internal.can_read_resource(p_session_hash, r.id)
    ) THEN
      v_allowed_ids := array_append(v_allowed_ids, v_rid);
    ELSE
      -- Count silently without leaking resource ID, title, or module!
      v_revoked_excluded := v_revoked_excluded + 1;
    END IF;
  END LOOP;

  SELECT jsonb_build_object(
    'userId', p.user_id,
    'displayName', p.display_name,
    'nickname', p.nickname,
    'birthday', to_char(p.birthday, 'YYYY-MM-DD'),
    'bio', p.bio
  ) INTO v_profile
  FROM account_platform.profiles p
  WHERE p.user_id = v_actor;

  SELECT jsonb_build_object(
    'theme', pp.theme,
    'language', pp.language,
    'timezone', pp.timezone,
    'dateFormat', pp.date_format,
    'hourCycle', pp.hour_cycle,
    'reducedMotion', pp.reduced_motion,
    'fontScale', pp.font_scale
  ) INTO v_prefs
  FROM account_platform.personal_preferences pp
  WHERE pp.user_id = v_actor;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', pb.id,
    'title', CASE WHEN pb.owner_id = v_actor THEN pb.title ELSE coalesce(pub.title, pb.title) END,
    'status', CASE WHEN pb.owner_id = v_actor THEN pb.status ELSE 'published' END,
    'orientation', CASE WHEN pb.owner_id = v_actor THEN pb.orientation ELSE coalesce(pub.orientation, pb.orientation) END,
    'published', pb.published_publication_id IS NOT NULL
  ) ORDER BY pb.id), '[]'::jsonb)
  INTO v_m01_books
  FROM photobooks.photobooks pb
  LEFT JOIN photobooks.photobook_publications pub ON pub.id = pb.published_publication_id AND pub.book_id = pb.id
  WHERE pb.id = ANY(v_allowed_ids)
    AND (pb.owner_id = v_actor OR (pb.status = 'published' AND pub.id IS NOT NULL));

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', de.id,
    'eventDate', to_char(de.event_date, 'YYYY-MM-DD'),
    'title', de.title,
    'body', de.body,
    'status', de.status
  ) ORDER BY de.id), '[]'::jsonb)
  INTO v_m01_diary
  FROM photobooks.diary_entries de
  WHERE de.id = ANY(v_allowed_ids)
    AND (de.owner_id = v_actor OR de.status = 'published');

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', m.id,
    'title', m.title,
    'mimeType', m.mime_type,
    'createdAt', m.created_at
  ) ORDER BY m.id), '[]'::jsonb)
  INTO v_m02_media
  FROM media_library.media m
  WHERE m.id = ANY(v_allowed_ids);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', pl.id,
    'name', pl.name,
    'categories', pl.categories,
    'isArchived', pl.is_archived
  ) ORDER BY pl.id), '[]'::jsonb)
  INTO v_m03_places
  FROM food_places.places pl
  WHERE pl.id = ANY(v_allowed_ids);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', tr.id,
    'title', tr.title
  ) ORDER BY tr.id), '[]'::jsonb)
  INTO v_m04_trips
  FROM travel_planner.trips tr
  WHERE tr.id = ANY(v_allowed_ids);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', ev.id,
    'title', ev.title,
    'category', ev.category,
    'status', ev.status,
    'isAllDay', ev.is_all_day,
    'startDate', to_char(ev.start_date, 'YYYY-MM-DD'),
    'endDate', to_char(ev.end_date, 'YYYY-MM-DD'),
    'timeZone', ev.time_zone
  ) ORDER BY ev.id), '[]'::jsonb)
  INTO v_m05_events
  FROM couple_calendar.events ev
  WHERE ev.id = ANY(v_allowed_ids);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', an.id,
    'name', an.name,
    'originalDate', to_char(an.original_date, 'YYYY-MM-DD'),
    'referenceTimezone', an.reference_timezone,
    'feb29Policy', an.feb_29_policy
  ) ORDER BY an.id), '[]'::jsonb)
  INTO v_m05_anniv
  FROM couple_calendar.anniversaries an
  WHERE an.id = ANY(v_allowed_ids);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', g.id,
    'title', i.title,
    'state', g.state,
    'method', g.method,
    'target', g.target,
    'currentValue', g.current_value,
    'unit', g.unit
  ) ORDER BY g.id), '[]'::jsonb)
  INTO v_m06_goals
  FROM bucket_list.goals g
  JOIN bucket_list.items i ON i.id = g.id
  WHERE g.id = ANY(v_allowed_ids);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', ex.id,
    'title', ex.title,
    'amount', ex.amount,
    'currency', ex.currency,
    'spentOn', to_char(ex.spent_on, 'YYYY-MM-DD'),
    'status', ex.status
  ) ORDER BY ex.id), '[]'::jsonb)
  INTO v_m07_expenses
  FROM budget_savings.expenses ex
  WHERE ex.id = ANY(v_allowed_ids)
    AND (p_manifest.scope = 'personal' OR ex.status = 'confirmed');

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', f.id,
    'title', f.title,
    'currency', f.currency,
    'target', f.target,
    'state', f.state
  ) ORDER BY f.id), '[]'::jsonb)
  INTO v_m07_funds
  FROM budget_savings.funds f
  WHERE f.id = ANY(v_allowed_ids);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', sm.id,
    'title', sm.title,
    'occurredOn', to_char(sm.occurred_on, 'YYYY-MM-DD'),
    'state', sm.state
  ) ORDER BY sm.id), '[]'::jsonb)
  INTO v_m08_moments
  FROM special_moments.moments sm
  WHERE sm.id = ANY(v_allowed_ids);

  -- M08 letters: ONLY delivered letters with opened state or authored by caller (never unreleased secret bodies).
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', l.id,
    'title', l.title,
    'state', l.state,
    'deliveredAt', l.delivered_at
  ) ORDER BY l.id), '[]'::jsonb)
  INTO v_m08_letters
  FROM special_moments.love_letters l
  WHERE l.id = ANY(v_allowed_ids)
    AND (
      l.author_id = v_actor
      OR (l.state = 'delivered' AND EXISTS (
        SELECT 1 FROM special_moments.letter_recipient_state rs
        WHERE rs.letter_id = l.id AND rs.recipient_id = v_actor AND rs.opened_at IS NOT NULL
      ))
    );

  -- M08 capsules: ONLY opened metadata (NEVER unopened Sealed content or secret metadata!).
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', c.id,
    'state', c.state,
    'unlockAt', c.unlock_at,
    'opened', true
  ) ORDER BY c.id), '[]'::jsonb)
  INTO v_m08_capsules
  FROM special_moments.time_capsules c
  WHERE c.id = ANY(v_allowed_ids)
    AND EXISTS (
      SELECT 1 FROM special_moments.time_capsule_recipients rr
      WHERE rr.capsule_id = c.id AND rr.recipient_id = v_actor AND rr.opened_at IS NOT NULL
    );

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', cm.id,
    'sourceModule', cm.source_module,
    'targetType', cm.target_type,
    'targetId', cm.target_id,
    'body', cm.body,
    'createdAt', cm.created_at
  ) ORDER BY cm.id), '[]'::jsonb)
  INTO v_m09_comments
  FROM couple_interaction.comments cm
  WHERE cm.author_id = v_actor
    AND cm.state = 'active'
    AND cm.target_id = ANY(v_allowed_ids)
    AND app_internal.m09_target_extra_acl(v_actor, cm.source_module, cm.target_type, cm.target_id)
    AND EXISTS (
      SELECT 1 FROM app_internal.m09_resolve_target(p_session_hash, cm.source_module, cm.target_type, cm.target_id) rt
      WHERE rt.allowed_view
    );

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', t.id,
    'sourceModule', t.source_module,
    'sourceType', t.source_type,
    'state', t.state,
    'expiresAt', t.expires_at
  ) ORDER BY t.id), '[]'::jsonb)
  INTO v_trash
  FROM account_platform.trashed_items t
  WHERE t.owner_id = v_actor AND t.state = 'trashed';

  RETURN jsonb_build_object(
    'manifest', jsonb_build_object(
      'jobId', p_job.id,
      'scope', p_manifest.scope,
      'accountId', v_actor,
      'spaceId', p_manifest.space_id,
      'generatedAt', clock_timestamp(),
      'revokedExcludedCount', v_revoked_excluded,
      'excludesSecrets', true,
      'excludesCredentials', true,
      'excludesUnopenedSealed', true,
      'includedCounts', jsonb_build_object(
        'photobooks', jsonb_array_length(v_m01_books),
        'diaryEntries', jsonb_array_length(v_m01_diary),
        'media', jsonb_array_length(v_m02_media),
        'places', jsonb_array_length(v_m03_places),
        'trips', jsonb_array_length(v_m04_trips),
        'events', jsonb_array_length(v_m05_events),
        'anniversaries', jsonb_array_length(v_m05_anniv),
        'goals', jsonb_array_length(v_m06_goals),
        'expenses', jsonb_array_length(v_m07_expenses),
        'funds', jsonb_array_length(v_m07_funds),
        'moments', jsonb_array_length(v_m08_moments),
        'letters', jsonb_array_length(v_m08_letters),
        'capsules', jsonb_array_length(v_m08_capsules),
        'comments', jsonb_array_length(v_m09_comments)
      )
    ),
    'profile', v_profile,
    'preferences', v_prefs,
    'modules', jsonb_build_object(
      'M01', jsonb_build_object('photobooks', v_m01_books, 'diaryEntries', v_m01_diary),
      'M02', jsonb_build_object('media', v_m02_media),
      'M03', jsonb_build_object('places', v_m03_places),
      'M04', jsonb_build_object('trips', v_m04_trips),
      'M05', jsonb_build_object('events', v_m05_events, 'anniversaries', v_m05_anniv),
      'M06', jsonb_build_object('goals', v_m06_goals),
      'M07', jsonb_build_object('expenses', v_m07_expenses, 'funds', v_m07_funds),
      'M08', jsonb_build_object('moments', v_m08_moments, 'letters', v_m08_letters, 'capsules', v_m08_capsules),
      'M09', jsonb_build_object('comments', v_m09_comments)
    ),
    'trashSummary', v_trash
  );
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.build_live_export_bundle(text, account_platform.export_jobs, account_platform.export_manifests) FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.create_export_job(
  p_session_hash text,
  p_command uuid,
  p_scope text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid;
  v_prior app_internal.command_receipts%ROWTYPE;
  v_fingerprint text;
  v_space uuid := NULL;
  v_ids uuid[] := ARRAY[]::uuid[];
  v_job_id uuid;
  v_sha text;
BEGIN
  IF p_command IS NULL OR p_scope NOT IN ('personal', 'shared') THEN
    RAISE EXCEPTION 'invalid export job' USING ERRCODE = '22023';
  END IF;
  v_actor := app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.accounts WHERE id = v_actor AND state = 'active' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = v_actor
      AND revoked_at IS NULL AND expires_at > clock_timestamp()
    FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  v_fingerprint := encode(sha256(convert_to(jsonb_build_array('export.v2', p_scope)::text, 'UTF8')), 'hex');
  SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M10' OR v_prior.action <> 'export.job.create' OR v_prior.request_hash <> v_fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
    END IF;
    RETURN v_prior.result_ref;
  END IF;

  IF p_scope = 'shared' THEN
    SELECT s.id INTO v_space
    FROM account_platform.couple_spaces s
    JOIN account_platform.couple_memberships m ON m.space_id = s.id AND m.account_id = v_actor
    LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
    WHERE s.state = 'active'
       OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > clock_timestamp())
    ORDER BY (s.state = 'active') DESC, s.created_at DESC, s.id DESC
    LIMIT 1;
    IF v_space IS NULL THEN
      RAISE EXCEPTION 'no eligible space for shared export' USING ERRCODE = '42501';
    END IF;
  END IF;

  SELECT coalesce(array_agg(r.id ORDER BY r.id), ARRAY[]::uuid[])
  INTO v_ids
  FROM account_platform.resources r
  WHERE r.deleted_at IS NULL
    AND r.access_mode = 'standard'
    AND app_internal.can_read_resource(p_session_hash, r.id)
    AND (
      (p_scope = 'personal' AND r.owner_id = v_actor)
      OR (p_scope = 'shared' AND (
        (r.owner_id = v_actor AND EXISTS (
          SELECT 1 FROM account_platform.resource_grants g
          WHERE g.resource_id = r.id AND g.space_id = v_space AND g.revoked_at IS NULL
        ))
        OR (r.owner_id <> v_actor AND EXISTS (
          SELECT 1 FROM account_platform.resource_grants g
          WHERE g.resource_id = r.id AND g.space_id = v_space
            AND g.grantee_id = v_actor AND g.revoked_at IS NULL
        ))
      ))
    );

  v_job_id := gen_random_uuid();
  v_sha := encode(
    sha256(convert_to(jsonb_build_object('jobId', v_job_id, 'scope', p_scope, 'spaceId', v_space, 'ids', v_ids)::text, 'UTF8')),
    'hex'
  );

  INSERT INTO account_platform.export_jobs(id, account_id, scope, status, result_ref, created_at, completed_at)
  VALUES(v_job_id, v_actor, p_scope, 'completed', v_sha, clock_timestamp(), clock_timestamp());

  INSERT INTO account_platform.export_manifests(job_id, account_id, scope, space_id, resource_ids, manifest_sha256)
  VALUES(v_job_id, v_actor, p_scope, v_space, v_ids, v_sha);

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES(v_actor, p_command, 'M10', 'export.job.create', v_fingerprint, v_job_id);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
  VALUES(gen_random_uuid(), v_actor, p_command, 'M10', 'export.job.create', v_job_id);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
  VALUES(gen_random_uuid(), v_actor, p_command, 'M10', v_job_id, 1, 'export.job.created');

  RETURN v_job_id;
END;
$fn$;

CREATE FUNCTION app_internal.download_export_job(
  p_session_hash text,
  p_job_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_job account_platform.export_jobs%ROWTYPE;
  v_manifest account_platform.export_manifests%ROWTYPE;
BEGIN
  IF v_actor IS NULL OR p_job_id IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT * INTO v_job FROM account_platform.export_jobs
    WHERE id = p_job_id AND account_id = v_actor AND status = 'completed';
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  SELECT * INTO v_manifest FROM account_platform.export_manifests
    WHERE job_id = p_job_id AND account_id = v_actor AND expires_at > clock_timestamp();
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  RETURN app_internal.build_live_export_bundle(p_session_hash, v_job, v_manifest);
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.download_export_job(text, uuid) FROM PUBLIC;

-- 3. ST-20 Automated Backup & Controlled System Restore (D31 dual-control).
CREATE TABLE account_platform.backup_manifests (
  job_id uuid PRIMARY KEY REFERENCES account_platform.backup_jobs(id) ON DELETE RESTRICT,
  account_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  scope text NOT NULL CHECK (scope IN ('personal', 'shared', 'full_system')),
  space_id uuid REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT,
  manifest jsonb NOT NULL CHECK (jsonb_typeof(manifest) = 'object'),
  manifest_sha256 text NOT NULL,
  dependency_count integer NOT NULL DEFAULT 0 CHECK (dependency_count >= 0),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE account_platform.backup_manifests ENABLE ROW LEVEL SECURITY;
ALTER TABLE account_platform.backup_manifests FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE account_platform.backup_manifests FROM PUBLIC;

DO $alter_restore$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'account_platform.restore_jobs'::regclass
      AND conname = 'restore_jobs_status_check'
  ) THEN
    ALTER TABLE account_platform.restore_jobs DROP CONSTRAINT restore_jobs_status_check;
  END IF;
  ALTER TABLE account_platform.restore_jobs
    ADD CONSTRAINT restore_jobs_status_check
    CHECK (status IN ('pending', 'pending_approval', 'approved', 'completed', 'failed'));
END;
$alter_restore$;

ALTER TABLE account_platform.restore_jobs
  ADD COLUMN IF NOT EXISTS space_id uuid REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS approved_by uuid REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS approved_at timestamptz,
  ADD COLUMN IF NOT EXISTS integrity_verified boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION app_internal.create_backup_job(
  p_session_hash text,
  p_command uuid,
  p_scope text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid;
  v_prior app_internal.command_receipts%ROWTYPE;
  v_fingerprint text;
  v_space uuid := NULL;
  v_job_id uuid;
  v_manifest jsonb;
  v_sha text;
  v_dep_count integer := 0;
  v_m01_pub bigint;
  v_m02_media bigint;
  v_m05_events bigint;
  v_m06_links bigint;
  v_m07_exp bigint;
  v_m07_set bigint;
  v_m07_funds bigint;
  v_m08_capsules jsonb;
  v_m09_comments bigint;
  v_active_grants bigint;
  v_trash_count bigint;
BEGIN
  IF p_command IS NULL OR p_scope NOT IN ('personal', 'shared', 'full_system') THEN
    RAISE EXCEPTION 'invalid backup job' USING ERRCODE = '22023';
  END IF;
  v_actor := app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.accounts WHERE id = v_actor AND state = 'active' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = v_actor
      AND revoked_at IS NULL AND expires_at > clock_timestamp()
    FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  v_fingerprint := encode(sha256(convert_to(jsonb_build_array('backup.v2', p_scope)::text, 'UTF8')), 'hex');
  SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M10' OR v_prior.action <> 'backup.job.create' OR v_prior.request_hash <> v_fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
    END IF;
    RETURN v_prior.result_ref;
  END IF;

  IF p_scope IN ('shared', 'full_system') THEN
    SELECT s.id INTO v_space
    FROM account_platform.couple_spaces s
    JOIN account_platform.couple_memberships m ON m.space_id = s.id AND m.account_id = v_actor
    LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
    WHERE s.state = 'active'
       OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > clock_timestamp())
    ORDER BY (s.state = 'active') DESC, s.created_at DESC, s.id DESC
    LIMIT 1;
    IF v_space IS NULL THEN
      RAISE EXCEPTION 'space required for shared or full_system backup' USING ERRCODE = '42501';
    END IF;
  ELSE
    v_space := NULL;
  END IF;

  SELECT count(*)::bigint INTO v_m01_pub
  FROM photobooks.photobooks pb
  JOIN account_platform.resources r ON r.id = pb.id AND r.deleted_at IS NULL
  WHERE pb.published_publication_id IS NOT NULL
    AND app_internal.can_read_resource(p_session_hash, pb.id);

  SELECT count(*)::bigint INTO v_m02_media
  FROM media_library.media m
  JOIN account_platform.resources r ON r.id = m.id AND r.deleted_at IS NULL
  WHERE app_internal.can_read_resource(p_session_hash, m.id);

  SELECT count(*)::bigint INTO v_m05_events
  FROM couple_calendar.events e
  JOIN account_platform.resources r ON r.id = e.id AND r.deleted_at IS NULL AND r.access_mode = 'standard'
  WHERE app_internal.can_read_resource(p_session_hash, e.id);

  SELECT count(*)::bigint INTO v_m06_links
  FROM bucket_list.calendar_links cl
  JOIN account_platform.resources r ON r.id = cl.goal_id AND r.deleted_at IS NULL
  WHERE app_internal.can_read_resource(p_session_hash, cl.goal_id);

  SELECT count(*)::bigint INTO v_m07_exp
  FROM budget_savings.expenses ex
  JOIN account_platform.resources r ON r.id = ex.id AND r.deleted_at IS NULL
  WHERE ex.status = 'confirmed' AND app_internal.can_read_resource(p_session_hash, ex.id);

  SELECT count(*)::bigint INTO v_m07_set
  FROM budget_savings.settlements st
  WHERE (v_space IS NOT NULL AND st.space_id = v_space)
     OR st.sender_id = v_actor OR st.receiver_id = v_actor;

  SELECT count(*)::bigint INTO v_m07_funds
  FROM budget_savings.funds f
  JOIN account_platform.resources r ON r.id = f.id AND r.deleted_at IS NULL
  WHERE app_internal.can_read_resource(p_session_hash, f.id);

  -- M08 sealed/paused metadata ONLY (owner-scoped; zero plaintext body!).
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', c.id,
    'state', c.state,
    'unlockAt', c.unlock_at,
    'version', c.version
  ) ORDER BY c.id), '[]'::jsonb)
  INTO v_m08_capsules
  FROM special_moments.time_capsules c
  JOIN account_platform.resources r ON r.id = c.id AND r.deleted_at IS NULL
  WHERE c.owner_id = v_actor;

  SELECT count(*)::bigint INTO v_m09_comments
  FROM couple_interaction.comments cm
  WHERE cm.author_id = v_actor AND cm.state = 'active';

  SELECT count(*)::bigint INTO v_active_grants
  FROM account_platform.resource_grants g
  JOIN account_platform.resources r ON r.id = g.resource_id AND r.owner_id = v_actor
  WHERE g.revoked_at IS NULL;

  SELECT count(*)::bigint INTO v_trash_count
  FROM account_platform.trashed_items t
  WHERE t.owner_id = v_actor AND t.state = 'trashed';

  v_dep_count := (v_m01_pub + v_m02_media + v_m05_events + v_m06_links + v_m07_exp + v_m07_set + v_m07_funds + jsonb_array_length(v_m08_capsules) + v_m09_comments + v_active_grants + v_trash_count)::integer;

  v_job_id := gen_random_uuid();
  v_manifest := jsonb_build_object(
    'version', 2,
    'jobId', v_job_id,
    'scope', p_scope,
    'accountId', v_actor,
    'spaceId', v_space,
    'createdAt', clock_timestamp(),
    'excludesPlaintextSecrets', true,
    'modules', jsonb_build_object(
      'M01_published', v_m01_pub,
      'M02_media', v_m02_media,
      'M05_events', v_m05_events,
      'M06_calendar_links', v_m06_links,
      'M07_confirmed_expenses', v_m07_exp,
      'M07_settlements', v_m07_set,
      'M07_funds', v_m07_funds,
      'M08_sealed_metadata', v_m08_capsules,
      'M09_comments', v_m09_comments,
      'M10_active_grants', v_active_grants,
      'M10_tombstones', v_trash_count
    ),
    'dependencyCount', v_dep_count
  );
  v_sha := encode(sha256(convert_to(v_manifest::text, 'UTF8')), 'hex');

  INSERT INTO account_platform.backup_jobs(id, account_id, scope, status, result_ref, created_at, completed_at)
  VALUES(v_job_id, v_actor, p_scope, 'completed', v_sha, clock_timestamp(), clock_timestamp());

  INSERT INTO account_platform.backup_manifests(job_id, account_id, scope, space_id, manifest, manifest_sha256, dependency_count)
  VALUES(v_job_id, v_actor, p_scope, v_space, v_manifest, v_sha, v_dep_count);

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES(v_actor, p_command, 'M10', 'backup.job.create', v_fingerprint, v_job_id);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
  VALUES(gen_random_uuid(), v_actor, p_command, 'M10', 'backup.job.create', v_job_id);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
  VALUES(gen_random_uuid(), v_actor, p_command, 'M10', v_job_id, 1, 'backup.job.created');

  RETURN v_job_id;
END;
$fn$;

CREATE OR REPLACE FUNCTION app_internal.create_restore_job(
  p_session_hash text,
  p_command uuid,
  p_scope text,
  p_source_job uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid;
  v_prior app_internal.command_receipts%ROWTYPE;
  v_fingerprint text;
  v_src_job account_platform.backup_jobs%ROWTYPE;
  v_manifest account_platform.backup_manifests%ROWTYPE;
  v_computed_sha text;
  v_job_id uuid;
  v_status text;
  v_completed_at timestamptz := NULL;
  v_integrity boolean := false;
BEGIN
  IF p_command IS NULL OR p_source_job IS NULL OR p_scope NOT IN ('personal', 'shared', 'full_system') THEN
    RAISE EXCEPTION 'invalid restore job' USING ERRCODE = '22023';
  END IF;
  v_actor := app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.accounts WHERE id = v_actor AND state = 'active' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = v_actor
      AND revoked_at IS NULL AND expires_at > clock_timestamp()
    FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  v_fingerprint := encode(sha256(convert_to(jsonb_build_array('restore.v2', p_scope, p_source_job)::text, 'UTF8')), 'hex');
  SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M10' OR v_prior.action <> 'restore.job.create' OR v_prior.request_hash <> v_fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
    END IF;
    RETURN v_prior.result_ref;
  END IF;

  SELECT * INTO v_src_job FROM account_platform.backup_jobs
    WHERE id = p_source_job AND status = 'completed';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'source backup unavailable' USING ERRCODE = '23505';
  END IF;
  SELECT * INTO v_manifest FROM account_platform.backup_manifests
    WHERE job_id = p_source_job;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'source backup manifest missing' USING ERRCODE = '23505';
  END IF;
  IF v_src_job.scope = 'personal' THEN
    IF v_src_job.account_id <> v_actor THEN
      RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    IF p_scope <> 'personal' THEN
      RAISE EXCEPTION 'restore scope mismatch' USING ERRCODE = '22023';
    END IF;
  ELSE
    IF p_scope <> v_src_job.scope THEN
      RAISE EXCEPTION 'restore scope mismatch' USING ERRCODE = '22023';
    END IF;
    IF v_src_job.account_id <> v_actor AND NOT EXISTS (
      SELECT 1 FROM account_platform.couple_memberships m
      JOIN account_platform.couple_spaces s ON s.id = m.space_id
      WHERE m.space_id = v_manifest.space_id AND m.account_id = v_actor
        AND s.state IN ('active', 'disconnecting', 'frozen')
    ) THEN
      RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
  END IF;

  -- Verify manifest SHA-256 integrity (rejects tampered/corrupt backups).
  v_computed_sha := encode(sha256(convert_to(v_manifest.manifest::text, 'UTF8')), 'hex');
  IF v_computed_sha <> v_manifest.manifest_sha256 OR v_src_job.result_ref <> v_manifest.manifest_sha256 THEN
    RAISE EXCEPTION 'source backup manifest corrupted' USING ERRCODE = '23505';
  END IF;
  v_integrity := true;

  -- D31: Personal restore verifies integrity safely without touching Partner data;
  --      Shared / full_system restore ALWAYS requires second-member approval (never unilateral!).
  IF p_scope = 'personal' THEN
    v_status := 'completed';
    v_completed_at := clock_timestamp();
  ELSE
    IF v_manifest.space_id IS NULL THEN
      RAISE EXCEPTION 'space required for dual-control restore' USING ERRCODE = '22023';
    END IF;
    v_status := 'pending_approval';
  END IF;

  v_job_id := gen_random_uuid();
  INSERT INTO account_platform.restore_jobs(
    id, account_id, scope, source_job_id, status, result_ref,
    created_at, completed_at, space_id, integrity_verified
  )
  VALUES(
    v_job_id, v_actor, p_scope, p_source_job, v_status, v_computed_sha,
    clock_timestamp(), v_completed_at, v_manifest.space_id, v_integrity
  );

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES(v_actor, p_command, 'M10', 'restore.job.create', v_fingerprint, v_job_id);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
  VALUES(gen_random_uuid(), v_actor, p_command, 'M10', 'restore.job.create', v_job_id);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
  VALUES(gen_random_uuid(), v_actor, p_command, 'M10', v_job_id, 1, 'restore.job.created');

  RETURN v_job_id;
END;
$fn$;

CREATE FUNCTION app_internal.approve_restore_job(
  p_session_hash text,
  p_command uuid,
  p_restore_job uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
DECLARE
  v_actor uuid;
  v_prior app_internal.command_receipts%ROWTYPE;
  v_fingerprint text;
  v_job account_platform.restore_jobs%ROWTYPE;
  v_src_job account_platform.backup_jobs%ROWTYPE;
  v_manifest account_platform.backup_manifests%ROWTYPE;
  v_computed_sha text;
BEGIN
  IF p_command IS NULL OR p_restore_job IS NULL THEN
    RAISE EXCEPTION 'invalid restore approval' USING ERRCODE = '22023';
  END IF;
  v_actor := app_internal.session_actor(p_session_hash);
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.accounts WHERE id = v_actor AND state = 'active' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM account_platform.sessions
    WHERE token_hash = p_session_hash AND account_id = v_actor
      AND revoked_at IS NULL AND expires_at > clock_timestamp()
    FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  v_fingerprint := encode(sha256(convert_to(jsonb_build_array('restore.approve', p_restore_job)::text, 'UTF8')), 'hex');
  SELECT * INTO v_prior FROM app_internal.command_receipts
    WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M10' OR v_prior.action <> 'restore.job.approve' OR v_prior.request_hash <> v_fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '22023';
    END IF;
    RETURN v_prior.result_ref;
  END IF;

  SELECT * INTO v_job FROM account_platform.restore_jobs WHERE id = p_restore_job FOR UPDATE;
  IF NOT FOUND OR v_job.status <> 'pending_approval' OR v_job.space_id IS NULL THEN
    RAISE EXCEPTION 'restore job unavailable' USING ERRCODE = '23505';
  END IF;

  -- D31: requester CANNOT approve their own shared/full_system restore!
  IF v_job.account_id = v_actor THEN
    RAISE EXCEPTION 'dual control required' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM account_platform.couple_memberships m
    JOIN account_platform.couple_spaces s ON s.id = m.space_id
    WHERE m.space_id = v_job.space_id AND m.account_id = v_actor
      AND s.state IN ('active', 'disconnecting', 'frozen')
  ) THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_src_job FROM account_platform.backup_jobs
    WHERE id = v_job.source_job_id AND status = 'completed';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'source backup unavailable' USING ERRCODE = '23505';
  END IF;
  SELECT * INTO v_manifest FROM account_platform.backup_manifests WHERE job_id = v_job.source_job_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'source backup manifest missing' USING ERRCODE = '23505';
  END IF;
  v_computed_sha := encode(sha256(convert_to(v_manifest.manifest::text, 'UTF8')), 'hex');
  IF v_computed_sha <> v_manifest.manifest_sha256 OR v_src_job.result_ref <> v_manifest.manifest_sha256 THEN
    RAISE EXCEPTION 'source backup manifest corrupted' USING ERRCODE = '23505';
  END IF;

  UPDATE account_platform.restore_jobs
  SET status = 'approved',
      approved_by = v_actor,
      approved_at = clock_timestamp(),
      integrity_verified = true
  WHERE id = p_restore_job;

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES(v_actor, p_command, 'M10', 'restore.job.approve', v_fingerprint, p_restore_job);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
  VALUES(gen_random_uuid(), v_actor, p_command, 'M10', 'restore.job.approve', p_restore_job);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
  VALUES(gen_random_uuid(), v_actor, p_command, 'M10', p_restore_job, 1, 'restore.job.approved');

  RETURN p_restore_job;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.approve_restore_job(text, uuid, uuid) FROM PUBLIC;

-- Keep list_restore_jobs compatible while exposing Space-shared pending approvals.
CREATE OR REPLACE FUNCTION app_internal.list_restore_jobs(p_session_hash text)
RETURNS TABLE(
  id uuid,
  scope text,
  source_job_id uuid,
  status text,
  result_ref text,
  created_at timestamptz,
  completed_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
  SELECT r.id, r.scope, r.source_job_id, r.status, r.result_ref, r.created_at, r.completed_at
  FROM account_platform.restore_jobs r
  WHERE r.account_id = app_internal.session_actor(p_session_hash)
     OR (
       r.space_id IS NOT NULL
       AND r.scope IN ('shared', 'full_system')
       AND EXISTS (
         SELECT 1 FROM account_platform.couple_memberships m
         JOIN account_platform.couple_spaces s ON s.id = m.space_id
         WHERE m.space_id = r.space_id
           AND m.account_id = app_internal.session_actor(p_session_hash)
           AND s.state IN ('active', 'disconnecting', 'frozen')
       )
     )
  ORDER BY r.created_at DESC, r.id DESC;
$fn$;

CREATE FUNCTION app_internal.list_restore_jobs_detailed(p_session_hash text)
RETURNS TABLE(
  id uuid,
  scope text,
  source_job_id uuid,
  status text,
  result_ref text,
  created_at timestamptz,
  completed_at timestamptz,
  requested_by uuid,
  space_id uuid,
  approved_by uuid,
  approved_at timestamptz,
  integrity_verified boolean,
  can_approve boolean
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $fn$
  WITH me AS (SELECT app_internal.session_actor(p_session_hash) AS actor)
  SELECT
    r.id, r.scope, r.source_job_id, r.status, r.result_ref, r.created_at, r.completed_at,
    r.account_id AS requested_by, r.space_id, r.approved_by, r.approved_at, r.integrity_verified,
    (
      r.status = 'pending_approval'
      AND r.space_id IS NOT NULL
      AND r.account_id <> me.actor
      AND EXISTS (
        SELECT 1 FROM account_platform.couple_memberships m
        JOIN account_platform.couple_spaces s ON s.id = m.space_id
        WHERE m.space_id = r.space_id AND m.account_id = me.actor
          AND s.state IN ('active', 'disconnecting', 'frozen')
      )
    ) AS can_approve
  FROM account_platform.restore_jobs r
  CROSS JOIN me
  WHERE me.actor IS NOT NULL
    AND (
      r.account_id = me.actor
      OR (
        r.space_id IS NOT NULL
        AND r.scope IN ('shared', 'full_system')
        AND EXISTS (
          SELECT 1 FROM account_platform.couple_memberships m
          JOIN account_platform.couple_spaces s ON s.id = m.space_id
          WHERE m.space_id = r.space_id AND m.account_id = me.actor
            AND s.state IN ('active', 'disconnecting', 'frozen')
        )
      )
    )
  ORDER BY r.created_at DESC, r.id DESC;
$fn$;
REVOKE ALL ON FUNCTION app_internal.list_restore_jobs_detailed(text) FROM PUBLIC;

-- 4. Rate-limit policies & least-privilege runtime grants.
DO $policy$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def
  FROM pg_constraint
  WHERE conrelid = 'app_internal.pairing_request_policies'::regclass
    AND conname = 'pairing_request_policies_action_check';
  IF v_def IS NOT NULL AND position('storage_overview' in v_def) = 0 THEN
    ALTER TABLE app_internal.pairing_request_policies
      DROP CONSTRAINT pairing_request_policies_action_check;
    EXECUTE format(
      'ALTER TABLE app_internal.pairing_request_policies ADD CONSTRAINT pairing_request_policies_action_check CHECK ((%s) OR action IN (''storage_overview'',''export_job_download'',''restore_jobs_approve''))',
      substring(v_def from 'CHECK \((.*)\)')
    );
  END IF;
END;
$policy$;

INSERT INTO app_internal.pairing_request_policies(action, max_requests, window_seconds)
VALUES
  ('storage_overview', 60, 60),
  ('export_job_download', 30, 60),
  ('restore_jobs_approve', 20, 60)
ON CONFLICT(action) DO NOTHING;

REVOKE ALL ON FUNCTION
  app_internal.create_export_job(text, uuid, text),
  app_internal.create_backup_job(text, uuid, text),
  app_internal.create_restore_job(text, uuid, text, uuid),
  app_internal.list_restore_jobs(text)
FROM PUBLIC;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION
      app_internal.read_storage_overview(text),
      app_internal.download_export_job(text, uuid),
      app_internal.approve_restore_job(text, uuid, uuid),
      app_internal.list_restore_jobs_detailed(text)
    TO ourspace_runtime;
  END IF;
END;
$runtime$;
