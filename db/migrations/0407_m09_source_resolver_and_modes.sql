-- M09 Source Resolver (20 allowlisted P0 targets across M01–M08),
-- Interaction Modes (both / reactions_only / comments_only / read_only),
-- and explicit per-target capabilities (Viewer/Editor NEVER auto-imply comment/react).
-- Enforces BRD M09 §2.2, §2.3, §5, §10, §12, DEC-02.A4, DEC-05, and M10 D35.

-- Helper: check if an account can read a standard resource (mirrors can_read_resource for server-side account checks).
CREATE FUNCTION app_internal.m09_account_can_read_resource(p_actor uuid, p_resource uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1 FROM account_platform.resources r
    WHERE r.id = p_resource
      AND p_actor IS NOT NULL
      AND r.deleted_at IS NULL
      AND r.access_mode = 'standard'
      AND (r.module <> 'M07' OR NOT EXISTS (
        SELECT 1 FROM account_platform.resource_grants mg
        WHERE mg.resource_id = r.id AND mg.revoked_at IS NULL
          AND NOT budget_savings.reconciliation_open(
            mg.space_id,
            CASE WHEN r.kind = 'expense' THEN (
              SELECT e.confirmed_at FROM budget_savings.expenses e
              WHERE e.id = r.id AND e.status = 'confirmed'
            ) ELSE '-infinity'::timestamptz END
          )
      ))
      AND (
        r.owner_id = p_actor
        OR EXISTS (
          SELECT 1 FROM account_platform.resource_grants g
          JOIN account_platform.couple_spaces s ON s.id = g.space_id
          LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
          WHERE g.resource_id = r.id
            AND g.grantee_id = p_actor
            AND g.revoked_at IS NULL
            AND g.role IN ('viewer','commenter','editor')
            AND (
              s.state = 'active'
              OR (s.state IN ('disconnecting','frozen') AND d.processing_until > statement_timestamp())
            )
        )
      )
  );
$$;
REVOKE ALL ON FUNCTION app_internal.m09_account_can_read_resource(uuid, uuid) FROM PUBLIC;

-- Helper: check active couple space membership between two accounts (D35).
CREATE FUNCTION app_internal.m09_active_partner(p_actor uuid)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
  SELECT m2.account_id
  FROM account_platform.couple_memberships m1
  JOIN account_platform.couple_spaces s ON s.id = m1.space_id AND s.state = 'active'
  JOIN account_platform.couple_memberships m2 ON m2.space_id = m1.space_id AND m2.account_id <> m1.account_id
  JOIN account_platform.accounts a ON a.id = m2.account_id AND a.state = 'active'
  WHERE m1.account_id = p_actor
  LIMIT 1;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_active_partner(uuid) FROM PUBLIC;

-- Helper: check if an actor has an active space for mutations on a resource.
CREATE FUNCTION app_internal.m09_actor_active_in_resource_space(p_actor uuid, p_owner uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
  SELECT CASE
    WHEN p_actor = p_owner THEN true
    ELSE EXISTS (
      SELECT 1 FROM account_platform.couple_memberships m1
      JOIN account_platform.couple_spaces s ON s.id = m1.space_id AND s.state = 'active'
      JOIN account_platform.couple_memberships m2 ON m2.space_id = m1.space_id AND m2.account_id = p_owner
      JOIN account_platform.accounts a1 ON a1.id = p_actor AND a1.state = 'active'
      JOIN account_platform.accounts a2 ON a2.id = p_owner AND a2.state = 'active'
      WHERE m1.account_id = p_actor
    )
  END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_actor_active_in_resource_space(uuid, uuid) FROM PUBLIC;

-- Helper: per-account M08 Time Capsule DEC-02.A4 visibility check (mirrors 0405 without needing partner's session token).
CREATE FUNCTION app_internal.m09_m08_capsule_visible_for_account(p_actor uuid, p_capsule_id uuid)
RETURNS boolean
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_space uuid;
  v_cap special_moments.time_capsules%ROWTYPE;
  v_rec special_moments.time_capsule_recipients%ROWTYPE;
  v_snap special_moments.time_capsule_snapshots%ROWTYPE;
  v_media jsonb;
  v_item jsonb;
  v_media_id uuid;
BEGIN
  IF p_actor IS NULL OR p_capsule_id IS NULL THEN
    RETURN false;
  END IF;
  SELECT * INTO v_cap FROM special_moments.time_capsules c
  JOIN account_platform.resources r ON r.id = c.id AND r.module = 'M08' AND r.kind = 'time_capsule' AND r.deleted_at IS NULL
  WHERE c.id = p_capsule_id;
  IF NOT FOUND THEN
    RETURN false;
  END IF;
  -- Must be sealed, not cancelled, not revoked, past trusted unlock time.
  IF v_cap.state <> 'sealed' OR v_cap.cancelled_at IS NOT NULL OR v_cap.revoked_at IS NOT NULL THEN
    RETURN false;
  END IF;
  IF app_internal.m08_now() < v_cap.unlock_at THEN
    RETURN false;
  END IF;
  -- Live active space and consent check (D35).
  v_space := app_internal.m08_capsule_space(p_capsule_id);
  IF v_space IS NULL THEN
    RETURN false;
  END IF;
  -- Recipient must have individually OPENED this capsule (DEC-02.A4).
  SELECT * INTO v_rec FROM special_moments.time_capsule_recipients tr
  WHERE tr.capsule_id = p_capsule_id AND tr.recipient_id = p_actor AND tr.opened_at IS NOT NULL;
  IF NOT FOUND THEN
    RETURN false;
  END IF;
  -- Every pinned media asset in snapshot must still be readable by p_actor.
  IF v_cap.content IS NULL THEN
    SELECT * INTO v_snap FROM special_moments.time_capsule_snapshots s WHERE s.capsule_id = p_capsule_id;
    IF NOT FOUND THEN
      RETURN false;
    END IF;
    v_media := v_snap.snapshot->'media';
    IF jsonb_typeof(v_media) <> 'array' THEN
      RETURN false;
    END IF;
    FOR v_item IN SELECT value FROM jsonb_array_elements(v_media) LOOP
      v_media_id := NULLIF(v_item->>'media_id', '')::uuid;
      IF v_media_id IS NULL THEN
        v_media_id := NULLIF(v_item->>'id', '')::uuid;
      END IF;
      IF v_media_id IS NULL OR NOT app_internal.m09_account_can_read_resource(p_actor, v_media_id) THEN
        RETURN false;
      END IF;
    END LOOP;
  END IF;
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_m08_capsule_visible_for_account(uuid, uuid) FROM PUBLIC;

-- Core resolver returning effective ACL, safe label, deep link, mode, and capabilities.
-- Strict allowlist of 20 P0 targets (BRD §2.2). Non-allowlisted targets return allowed_view=false.
CREATE FUNCTION app_internal.m09_resolve_target_for_account(
  p_actor uuid,
  p_session_hash text,
  p_module text,
  p_target_type text,
  p_target_id uuid
)
RETURNS TABLE(
  allowed_view boolean,
  source_can_react boolean,
  source_can_comment boolean,
  can_react boolean,
  can_comment boolean,
  can_manage_settings boolean,
  owner_id uuid,
  target_state text,
  safe_label text,
  link_href text,
  mode text,
  mode_version bigint,
  grant_role text,
  has_explicit_capability boolean,
  space_active boolean
)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_allowed boolean := false;
  v_owner uuid := NULL;
  v_state text := 'unavailable';
  v_label text := NULL;
  v_href text := NULL;
  v_role text := NULL;
  v_space_active boolean := false;
  v_src_react boolean := false;
  v_src_comment boolean := false;
  v_can_manage boolean := false;
  v_cap couple_interaction.source_capabilities%ROWTYPE;
  v_has_cap boolean := false;
  v_setting couple_interaction.target_settings%ROWTYPE;
  v_mode text := 'both';
  v_mode_ver bigint := 0;
  v_acl_res_id uuid := NULL;
  v_book_id uuid := NULL;
  v_trip_id uuid := NULL;
  v_m08_auto_interact boolean := false;
  v_m08_rec_visible boolean := false;
  v_acc_state text;
BEGIN
  IF p_actor IS NULL OR p_module IS NULL OR p_target_type IS NULL OR p_target_id IS NULL THEN
    RETURN QUERY SELECT false, false, false, false, false, false, NULL::uuid, 'unavailable'::text, NULL::text, NULL::text, 'read_only'::text, 0::bigint, NULL::text, false, false;
    RETURN;
  END IF;

  SELECT state INTO v_acc_state FROM account_platform.accounts WHERE id = p_actor;
  IF v_acc_state IS DISTINCT FROM 'active' THEN
    RETURN QUERY SELECT false, false, false, false, false, false, NULL::uuid, 'unavailable'::text, NULL::text, NULL::text, 'read_only'::text, 0::bigint, NULL::text, false, false;
    RETURN;
  END IF;

  -- Resolve per allowlisted (source_module, target_type).
  IF p_module = 'M01' AND p_target_type = 'photobook' THEN
    SELECT b.owner_id, b.status, b.title INTO v_owner, v_state, v_label
    FROM photobooks.photobooks b
    JOIN account_platform.resources r ON r.id = b.id AND r.module = 'M01' AND r.kind = 'photobook' AND r.deleted_at IS NULL
    WHERE b.id = p_target_id AND b.status <> 'trashed';
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/photobooks/' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M01' AND p_target_type = 'page' THEN
    SELECT p.owner_id, b.status, p.book_id, coalesce(NULLIF(btrim(p.title), ''), 'Trang photobook')
    INTO v_owner, v_state, v_book_id, v_label
    FROM photobooks.pages p
    JOIN photobooks.photobooks b ON b.id = p.book_id
    JOIN account_platform.resources br ON br.id = b.id AND br.deleted_at IS NULL
    JOIN account_platform.resources pr ON pr.id = p.id AND pr.deleted_at IS NULL
    WHERE p.id = p_target_id AND b.status <> 'trashed';
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, v_book_id) THEN
      -- Check page-level access_mode (inherited vs explicit grant).
      IF EXISTS (
        SELECT 1 FROM photobooks.pages p
        WHERE p.id = p_target_id
          AND (p.access_mode = 'inherited' OR app_internal.m09_account_can_read_resource(p_actor, p.id))
      ) THEN
        v_allowed := true;
        v_acl_res_id := CASE WHEN EXISTS (
          SELECT 1 FROM photobooks.pages p WHERE p.id = p_target_id AND p.access_mode = 'inherited'
        ) THEN v_book_id ELSE p_target_id END;
        v_href := '/photobooks/' || v_book_id::text || '?pageId=' || p_target_id::text;
      END IF;
    END IF;

  ELSIF p_module = 'M01' AND p_target_type = 'diary' THEN
    SELECT d.owner_id, d.status, coalesce(NULLIF(btrim(d.title), ''), 'Nhật ký ' || d.event_date::text)
    INTO v_owner, v_state, v_label
    FROM photobooks.diary_entries d
    JOIN account_platform.resources r ON r.id = d.id AND r.module = 'M01' AND r.kind = 'diary_entry' AND r.deleted_at IS NULL
    WHERE d.id = p_target_id AND d.status <> 'trashed';
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/diary/read?entryId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M02' AND p_target_type = 'media' THEN
    SELECT r.owner_id, 'active', m.title INTO v_owner, v_state, v_label
    FROM media_library.media m
    JOIN account_platform.resources r ON r.id = m.id AND r.module = 'M02' AND r.kind = 'media' AND r.deleted_at IS NULL
    WHERE m.id = p_target_id;
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/media?mediaId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M02' AND p_target_type = 'album' THEN
    SELECT r.owner_id, 'active', a.title INTO v_owner, v_state, v_label
    FROM media_library.albums a
    JOIN account_platform.resources r ON r.id = a.id AND r.module = 'M02' AND r.kind = 'album' AND r.deleted_at IS NULL
    WHERE a.id = p_target_id;
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/media?albumId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M03' AND p_target_type = 'place' THEN
    SELECT r.owner_id, CASE WHEN p.is_archived THEN 'archived' ELSE 'active' END, p.name
    INTO v_owner, v_state, v_label
    FROM food_places.places p
    JOIN account_platform.resources r ON r.id = p.id AND r.module = 'M03' AND r.kind = 'place' AND r.deleted_at IS NULL
    WHERE p.id = p_target_id;
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/places?placeId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M03' AND p_target_type = 'visit' THEN
    SELECT r.owner_id, 'active', p.name || ' · ' || v.visited_on::text
    INTO v_owner, v_state, v_label
    FROM food_places.visits v
    JOIN food_places.places p ON p.id = v.place_id
    JOIN account_platform.resources r ON r.id = v.id AND r.module = 'M03' AND r.kind = 'visit' AND r.deleted_at IS NULL
    WHERE v.id = p_target_id;
    IF FOUND
       AND app_internal.m09_account_can_read_resource(p_actor, p_target_id)
       AND app_internal.m09_account_can_read_resource(p_actor, (SELECT place_id FROM food_places.visits WHERE id = p_target_id)) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/places/visits?visitId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M03' AND p_target_type = 'date_plan' THEN
    SELECT r.owner_id, dp.status, dp.name
    INTO v_owner, v_state, v_label
    FROM food_places.date_plans dp
    JOIN account_platform.resources r ON r.id = dp.id AND r.module = 'M03' AND r.kind = 'date_plan' AND r.deleted_at IS NULL
    WHERE dp.id = p_target_id;
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/places/plans?planId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M04' AND p_target_type = 'trip' THEN
    SELECT r.owner_id, t.status, t.title
    INTO v_owner, v_state, v_label
    FROM travel_planner.trips t
    JOIN account_platform.resources r ON r.id = t.id AND r.module = 'M04' AND r.kind = 'trip' AND r.deleted_at IS NULL
    WHERE t.id = p_target_id;
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/trips/' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M04' AND p_target_type = 'activity' THEN
    SELECT r.owner_id, a.status, a.trip_id, a.title
    INTO v_owner, v_state, v_trip_id, v_label
    FROM travel_planner.activities a
    JOIN account_platform.resources r ON r.id = a.id AND r.module = 'M04' AND r.kind = 'activity' AND r.deleted_at IS NULL
    WHERE a.id = p_target_id;
    IF FOUND
       AND app_internal.m09_account_can_read_resource(p_actor, p_target_id)
       AND app_internal.m09_account_can_read_resource(p_actor, v_trip_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/trips/' || v_trip_id::text || '?activityId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M05' AND p_target_type = 'event' THEN
    SELECT e.owner_id, e.status, e.title
    INTO v_owner, v_state, v_label
    FROM couple_calendar.events e
    JOIN account_platform.resources r ON r.id = e.id AND r.module = 'M05' AND r.kind = 'event' AND r.deleted_at IS NULL
    WHERE e.id = p_target_id;
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/calendar/events/' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M05' AND p_target_type = 'anniversary' THEN
    SELECT a.owner_id, 'active', a.name
    INTO v_owner, v_state, v_label
    FROM couple_calendar.anniversaries a
    JOIN account_platform.resources r ON r.id = a.id AND r.module = 'M05' AND r.kind = 'anniversary' AND r.deleted_at IS NULL
    WHERE a.id = p_target_id;
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/calendar?anniversaryId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M06' AND p_target_type = 'wish' THEN
    SELECT r.owner_id, coalesce(i.status, 'wishlisted'), i.title
    INTO v_owner, v_state, v_label
    FROM bucket_list.items i
    JOIN account_platform.resources r ON r.id = i.id AND r.module = 'M06' AND r.kind = 'wish' AND r.deleted_at IS NULL
    WHERE i.id = p_target_id;
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/bucket-list?wishId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M06' AND p_target_type = 'goal' THEN
    SELECT r.owner_id, g.state, i.title
    INTO v_owner, v_state, v_label
    FROM bucket_list.goals g
    JOIN bucket_list.items i ON i.id = g.id
    JOIN account_platform.resources r ON r.id = g.id AND r.module = 'M06' AND r.kind = 'goal' AND r.deleted_at IS NULL
    WHERE g.id = p_target_id;
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/bucket-list?goalId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M06' AND p_target_type = 'achievement' THEN
    SELECT a.owner_id, 'completed', a.title, coalesce(a.goal_id, a.wish_id)
    INTO v_owner, v_state, v_label, v_acl_res_id
    FROM bucket_list.achievements a
    WHERE a.id = p_target_id;
    IF FOUND AND v_acl_res_id IS NOT NULL AND app_internal.m09_account_can_read_resource(p_actor, v_acl_res_id) THEN
      v_allowed := true;
      v_href := '/bucket-list?achievementId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M07' AND p_target_type = 'expense' THEN
    -- Safe label MUST NEVER contain amount, payer, receipt, or balance (BR-M09-25, §10.8).
    SELECT r.owner_id, e.status, e.title
    INTO v_owner, v_state, v_label
    FROM budget_savings.expenses e
    JOIN account_platform.resources r ON r.id = e.id AND r.module = 'M07' AND r.kind = 'expense' AND r.deleted_at IS NULL
    WHERE e.id = p_target_id;
    IF FOUND
       AND app_internal.m09_account_can_read_resource(p_actor, p_target_id)
       AND (
         (SELECT e.space_id FROM budget_savings.expenses e WHERE e.id = p_target_id) IS NULL
         OR app_internal.m09_account_can_read_resource(p_actor, (SELECT e.space_id FROM budget_savings.expenses e WHERE e.id = p_target_id))
       ) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/budget-savings?expenseId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M07' AND p_target_type = 'budget' THEN
    SELECT r.owner_id, 'active', b.title
    INTO v_owner, v_state, v_label
    FROM budget_savings.budgets b
    JOIN account_platform.resources r ON r.id = b.id AND r.module = 'M07' AND r.kind = 'budget' AND r.deleted_at IS NULL
    WHERE b.id = p_target_id;
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/budget-savings?budgetId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M07' AND p_target_type = 'fund' THEN
    SELECT r.owner_id, f.state, f.title
    INTO v_owner, v_state, v_label
    FROM budget_savings.funds f
    JOIN account_platform.resources r ON r.id = f.id AND r.module = 'M07' AND r.kind = 'fund' AND r.deleted_at IS NULL
    WHERE f.id = p_target_id;
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/budget-savings?fundId=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M08' AND p_target_type = 'moment' THEN
    SELECT m.owner_id, m.state, m.title
    INTO v_owner, v_state, v_label
    FROM special_moments.moments m
    JOIN account_platform.resources r ON r.id = m.id AND r.module = 'M08' AND r.kind = 'moment' AND r.deleted_at IS NULL
    WHERE m.id = p_target_id AND m.state = 'published';
    IF FOUND THEN
      IF p_actor = v_owner THEN
        v_allowed := true;
      ELSIF p_session_hash IS NOT NULL THEN
        v_allowed := app_internal.m08_interaction_source_visible(p_session_hash, p_target_id);
      ELSE
        v_allowed := app_internal.m09_account_can_read_resource(p_actor, p_target_id)
          AND EXISTS (
            SELECT 1 FROM account_platform.resource_grants g
            WHERE g.resource_id = p_target_id AND g.revoked_at IS NULL
              AND g.grantee_id = p_actor
              AND g.space_id = app_internal.m08_member_space(v_owner, p_actor)
          );
      END IF;
      IF v_allowed THEN
        v_acl_res_id := p_target_id;
        v_href := '/special-moments?momentId=' || p_target_id::text;
      END IF;
    END IF;

  ELSIF p_module = 'M08' AND p_target_type = 'milestone' THEN
    SELECT m.owner_id, m.state, m.title
    INTO v_owner, v_state, v_label
    FROM special_moments.milestones m
    JOIN account_platform.resources r ON r.id = m.id AND r.module = 'M08' AND r.kind = 'milestone' AND r.deleted_at IS NULL
    WHERE m.id = p_target_id AND m.state = 'published';
    IF FOUND THEN
      IF p_actor = v_owner THEN
        v_allowed := true;
      ELSIF p_session_hash IS NOT NULL THEN
        v_allowed := app_internal.m08_interaction_source_visible(p_session_hash, p_target_id);
      ELSE
        v_allowed := app_internal.m09_account_can_read_resource(p_actor, p_target_id)
          AND EXISTS (
            SELECT 1 FROM account_platform.resource_grants g
            WHERE g.resource_id = p_target_id AND g.revoked_at IS NULL
              AND g.grantee_id = p_actor
              AND g.space_id = app_internal.m08_member_space(v_owner, p_actor)
          );
      END IF;
      IF v_allowed THEN
        v_acl_res_id := p_target_id;
        v_href := '/special-moments?milestoneId=' || p_target_id::text;
      END IF;
    END IF;

  ELSIF p_module = 'M08' AND p_target_type = 'letter' THEN
    -- Strict: NO interaction before Delivered (DEC-02.A4, BRD M09 §10.9, QA-17).
    SELECT l.author_id, l.state, l.title
    INTO v_owner, v_state, v_label
    FROM special_moments.love_letters l
    JOIN account_platform.resources r ON r.id = l.id AND r.module = 'M08' AND r.kind = 'letter' AND r.deleted_at IS NULL
    WHERE l.id = p_target_id AND l.state = 'delivered';
    IF FOUND THEN
      IF p_actor = v_owner AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
        -- Author can interact only once Delivered in an active space with recipient.
        v_allowed := EXISTS (
          SELECT 1 FROM special_moments.love_letters l
          WHERE l.id = p_target_id
            AND l.space_id = app_internal.m08_member_space(l.author_id, l.recipient_id)
        );
        v_m08_auto_interact := v_allowed;
      ELSE
        IF p_session_hash IS NOT NULL THEN
          v_m08_rec_visible := app_internal.m08_interaction_source_visible(p_session_hash, p_target_id);
        ELSE
          v_m08_rec_visible := app_internal.m09_account_can_read_resource(p_actor, p_target_id)
            AND EXISTS (
              SELECT 1 FROM special_moments.love_letters l
              JOIN special_moments.letter_recipient_state rs ON rs.letter_id = l.id AND rs.recipient_id = p_actor
              WHERE l.id = p_target_id AND l.state = 'delivered' AND l.recipient_id = p_actor
                AND l.space_id = app_internal.m08_member_space(l.author_id, p_actor)
            );
        END IF;
        v_allowed := v_m08_rec_visible;
        v_m08_auto_interact := v_m08_rec_visible;
      END IF;
      IF v_allowed THEN
        v_acl_res_id := p_target_id;
        v_href := '/special-moments/letters/' || p_target_id::text;
      END IF;
    END IF;

  ELSIF p_module = 'M08' AND p_target_type = 'surprise' THEN
    -- Strict: NO existence/count/interaction leak before Revealed (QA-15).
    SELECT s.owner_id, s.state, s.title
    INTO v_owner, v_state, v_label
    FROM special_moments.secret_surprises s
    JOIN account_platform.resources r ON r.id = s.id AND r.module = 'M08' AND r.kind = 'surprise' AND r.deleted_at IS NULL
    WHERE s.id = p_target_id AND s.state = 'revealed';
    IF FOUND THEN
      IF p_actor = v_owner AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
        v_allowed := EXISTS (
          SELECT 1 FROM special_moments.secret_surprises s
          WHERE s.id = p_target_id
            AND s.space_id = app_internal.m08_member_space(s.owner_id, s.recipient_id)
        );
        v_m08_auto_interact := v_allowed;
      ELSE
        IF p_session_hash IS NOT NULL THEN
          v_m08_rec_visible := app_internal.m08_interaction_source_visible(p_session_hash, p_target_id);
        ELSE
          v_m08_rec_visible := app_internal.m09_account_can_read_resource(p_actor, p_target_id)
            AND EXISTS (
              SELECT 1 FROM special_moments.secret_surprises s
              WHERE s.id = p_target_id AND s.state = 'revealed' AND s.recipient_id = p_actor
                AND s.space_id = app_internal.m08_member_space(s.owner_id, p_actor)
            );
        END IF;
        v_allowed := v_m08_rec_visible;
        v_m08_auto_interact := v_m08_rec_visible;
      END IF;
      IF v_allowed THEN
        v_acl_res_id := p_target_id;
        v_href := '/special-moments/surprises/' || p_target_id::text;
      END IF;
    END IF;

  ELSIF p_module = 'M08' AND p_target_type = 'time_capsule' THEN
    -- Strict DEC-02.A4: ONLY an actor who individually Opened AND still passes all pinned media ACL & live D35 space.
    IF p_session_hash IS NOT NULL THEN
      v_allowed := app_internal.m08_interaction_source_visible(p_session_hash, p_target_id);
    ELSE
      v_allowed := app_internal.m09_m08_capsule_visible_for_account(p_actor, p_target_id);
    END IF;
    IF v_allowed THEN
      SELECT c.owner_id, 'opened', c.title
      INTO v_owner, v_state, v_label
      FROM special_moments.time_capsules c
      WHERE c.id = p_target_id;
      v_acl_res_id := p_target_id;
      v_m08_auto_interact := true;
      v_href := '/special-moments/capsules/' || p_target_id::text;
    END IF;

  ELSE
    -- Non-allowlisted target type (layers, cursors, bookings, tasks, settlements, reminders, capsule items, surprise drafts).
    RETURN QUERY SELECT false, false, false, false, false, false, NULL::uuid, 'unavailable'::text, NULL::text, NULL::text, 'read_only'::text, 0::bigint, NULL::text, false, false;
    RETURN;
  END IF;

  IF NOT v_allowed THEN
    RETURN QUERY SELECT false, false, false, false, false, false, NULL::uuid, 'unavailable'::text, NULL::text, NULL::text, 'read_only'::text, 0::bigint, NULL::text, false, false;
    RETURN;
  END IF;

  -- Check active space (D35) for mutations.
  v_space_active := app_internal.m09_actor_active_in_resource_space(p_actor, v_owner);

  -- Lookup interaction mode setting (default 'comments_only' for M07, 'both' otherwise).
  SELECT * INTO v_setting
  FROM couple_interaction.target_settings ts
  WHERE ts.source_module = p_module AND ts.target_type = p_target_type AND ts.target_id = p_target_id;
  IF FOUND THEN
    v_mode := v_setting.mode;
    v_mode_ver := v_setting.version;
  ELSE
    v_mode := CASE WHEN p_module = 'M07' THEN 'comments_only' ELSE 'both' END;
    v_mode_ver := 0;
  END IF;

  -- Determine role and explicit source capabilities (NO implicit comment/react from Viewer/Editor/Shared!).
  IF p_actor = v_owner THEN
    v_role := 'owner';
    v_can_manage := true;
    v_src_react := true;
    v_src_comment := true;
  ELSE
    SELECT g.role INTO v_role
    FROM account_platform.resource_grants g
    WHERE g.resource_id = v_acl_res_id AND g.grantee_id = p_actor AND g.revoked_at IS NULL
    ORDER BY g.granted_at DESC
    LIMIT 1;

    SELECT * INTO v_cap
    FROM couple_interaction.source_capabilities sc
    WHERE sc.source_module = p_module AND sc.target_type = p_target_type
      AND sc.target_id = p_target_id AND sc.grantee_id = p_actor;
    IF FOUND THEN
      v_has_cap := true;
      v_src_react := v_cap.can_react;
      v_src_comment := v_cap.can_comment;
    ELSIF v_role = 'commenter' THEN
      v_has_cap := true;
      v_src_react := true;
      v_src_comment := true;
    ELSIF v_m08_auto_interact THEN
      -- M08 Delivered Letter / Revealed Surprise / Opened Capsule recipient per BRD §2.2.
      v_role := coalesce(v_role, 'recipient');
      v_has_cap := true;
      v_src_react := true;
      v_src_comment := true;
    ELSE
      -- Viewer / Editor / Shared without explicit capability CANNOT react or comment!
      v_has_cap := false;
      v_src_react := false;
      v_src_comment := false;
    END IF;
  END IF;

  -- Special rule: Time Capsule creator/owner can manage settings ONLY if they also opened (already ensured by v_allowed).
  -- Space must be active for any mutating interaction (M10 D35).
  IF NOT v_space_active THEN
    v_src_react := false;
    v_src_comment := false;
    v_can_manage := false;
  END IF;

  -- Intersect source capability with target mode (mode can ONLY narrow, never elevate).
  RETURN QUERY SELECT
    true,
    v_src_react,
    v_src_comment,
    (v_src_react AND v_mode IN ('both','reactions_only')),
    (v_src_comment AND v_mode IN ('both','comments_only')),
    v_can_manage,
    v_owner,
    v_state,
    v_label,
    v_href,
    v_mode,
    v_mode_ver,
    v_role,
    v_has_cap,
    v_space_active;
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_resolve_target_for_account(uuid, text, text, text, uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.m09_resolve_target(
  p_session_hash text,
  p_module text,
  p_target_type text,
  p_target_id uuid
)
RETURNS TABLE(
  allowed_view boolean,
  source_can_react boolean,
  source_can_comment boolean,
  can_react boolean,
  can_comment boolean,
  can_manage_settings boolean,
  owner_id uuid,
  target_state text,
  safe_label text,
  link_href text,
  mode text,
  mode_version bigint,
  grant_role text,
  has_explicit_capability boolean,
  space_active boolean
)
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
  SELECT * FROM app_internal.m09_resolve_target_for_account(
    app_internal.session_actor(p_session_hash),
    p_session_hash,
    p_module,
    p_target_type,
    p_target_id
  );
$$;
REVOKE ALL ON FUNCTION app_internal.m09_resolve_target(text, text, text, uuid) FROM PUBLIC;

-- Read target interaction policy and effective rights (CI-13, CI-15).
CREATE FUNCTION app_internal.m09_read_target_policy(
  p_session_hash text,
  p_module text,
  p_target_type text,
  p_target_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_res record;
  v_partner uuid;
  v_partner_cap jsonb := NULL;
  v_partner_res record;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type, p_target_id);
  IF NOT v_res.allowed_view THEN
    RETURN jsonb_build_object('allowedView', false);
  END IF;

  IF v_res.can_manage_settings THEN
    v_partner := app_internal.m09_active_partner(v_actor);
    IF v_partner IS NOT NULL THEN
      SELECT * INTO v_partner_res
      FROM app_internal.m09_resolve_target_for_account(v_partner, NULL, p_module, p_target_type, p_target_id);
      IF v_partner_res.allowed_view THEN
        SELECT jsonb_build_object(
          'granteeId', v_partner,
          'canReact', v_partner_res.source_can_react,
          'canComment', v_partner_res.source_can_comment,
          'grantRole', v_partner_res.grant_role,
          'hasExplicitCapability', v_partner_res.has_explicit_capability,
          'version', coalesce((
            SELECT sc.version FROM couple_interaction.source_capabilities sc
            WHERE sc.source_module = p_module AND sc.target_type = p_target_type
              AND sc.target_id = p_target_id AND sc.grantee_id = v_partner
          ), 0)
        ) INTO v_partner_cap;
      END IF;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'allowedView', true,
    'sourceModule', p_module,
    'targetType', p_target_type,
    'targetId', p_target_id,
    'safeLabel', v_res.safe_label,
    'targetState', v_res.target_state,
    'linkHref', v_res.link_href,
    'mode', v_res.mode,
    'modeVersion', v_res.mode_version,
    'sourceCanReact', v_res.source_can_react,
    'sourceCanComment', v_res.source_can_comment,
    'canReact', v_res.can_react,
    'canComment', v_res.can_comment,
    'canManageSettings', v_res.can_manage_settings,
    'grantRole', v_res.grant_role,
    'hasExplicitCapability', v_res.has_explicit_capability,
    'spaceActive', v_res.space_active,
    'partnerCapability', v_partner_cap
  );
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_read_target_policy(text, text, text, uuid) FROM PUBLIC;

-- Set per-target mode (owner/manager only, versioned conflict check, never deletes existing comments).
CREATE FUNCTION app_internal.m09_set_target_mode(
  p_session_hash text,
  p_command uuid,
  p_module text,
  p_target_type text,
  p_target_id uuid,
  p_mode text,
  p_expected_version bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_res record;
  v_prior app_internal.command_receipts%ROWTYPE;
  v_fingerprint text;
  v_curr couple_interaction.target_settings%ROWTYPE;
  v_new_ver bigint;
BEGIN
  IF v_actor IS NULL OR p_command IS NULL OR p_module IS NULL OR p_target_type IS NULL OR p_target_id IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  IF p_mode NOT IN ('both','reactions_only','comments_only','read_only') OR p_expected_version IS NULL OR p_expected_version < 0 THEN
    RAISE EXCEPTION 'invalid input' USING ERRCODE = '22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('m09:mode:' || p_module || ':' || p_target_type || ':' || p_target_id::text, 0));

  v_fingerprint := encode(sha256(convert_to(jsonb_build_array(p_module, p_target_type, p_target_id, p_mode, p_expected_version)::text, 'UTF8')), 'hex');
  SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M09' OR v_prior.action <> 'target.mode.set' OR v_prior.request_hash <> v_fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
    END IF;
    RETURN app_internal.m09_read_target_policy(p_session_hash, p_module, p_target_type, p_target_id);
  END IF;

  SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type, p_target_id);
  IF NOT v_res.allowed_view OR NOT v_res.can_manage_settings THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_curr FROM couple_interaction.target_settings
  WHERE source_module = p_module AND target_type = p_target_type AND target_id = p_target_id
  FOR UPDATE;

  IF coalesce(v_curr.version, 0) <> p_expected_version THEN
    RAISE EXCEPTION 'version conflict' USING ERRCODE = '40001';
  END IF;

  IF NOT FOUND THEN
    v_new_ver := 1;
    INSERT INTO couple_interaction.target_settings(source_module, target_type, target_id, mode, updated_by, updated_at, version)
    VALUES (p_module, p_target_type, p_target_id, p_mode, v_actor, app_internal.m09_now(), v_new_ver);
  ELSE
    v_new_ver := v_curr.version + 1;
    UPDATE couple_interaction.target_settings
    SET mode = p_mode, updated_by = v_actor, updated_at = app_internal.m09_now(), version = v_new_ver
    WHERE source_module = p_module AND target_type = p_target_type AND target_id = p_target_id;
  END IF;

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES (v_actor, p_command, 'M09', 'target.mode.set', v_fingerprint, p_target_id);

  PERFORM app_internal.m09_audit(
    v_actor, p_command, p_module, p_target_type, p_target_id, p_target_id,
    'target.mode.set', coalesce(v_curr.version, 0), v_new_ver,
    jsonb_build_object('mode', p_mode, 'sourceState', v_res.target_state), 'ok'
  );

  RETURN app_internal.m09_read_target_policy(p_session_hash, p_module, p_target_type, p_target_id);
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_set_target_mode(text, uuid, text, text, uuid, text, bigint) FROM PUBLIC;

-- Set explicit per-target partner interaction capabilities (owner only; grantee must already have allowed_view).
CREATE FUNCTION app_internal.m09_set_source_capability(
  p_session_hash text,
  p_command uuid,
  p_module text,
  p_target_type text,
  p_target_id uuid,
  p_grantee_id uuid,
  p_can_react boolean,
  p_can_comment boolean,
  p_expected_version bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_res record;
  v_grantee_res record;
  v_prior app_internal.command_receipts%ROWTYPE;
  v_fingerprint text;
  v_curr couple_interaction.source_capabilities%ROWTYPE;
  v_new_ver bigint;
BEGIN
  IF v_actor IS NULL OR p_command IS NULL OR p_module IS NULL OR p_target_type IS NULL
     OR p_target_id IS NULL OR p_grantee_id IS NULL OR p_can_react IS NULL OR p_can_comment IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  IF p_expected_version IS NULL OR p_expected_version < 0 OR p_grantee_id = v_actor THEN
    RAISE EXCEPTION 'invalid input' USING ERRCODE = '22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('m09:cap:' || p_module || ':' || p_target_type || ':' || p_target_id::text || ':' || p_grantee_id::text, 0));

  v_fingerprint := encode(sha256(convert_to(jsonb_build_array(
    p_module, p_target_type, p_target_id, p_grantee_id, p_can_react, p_can_comment, p_expected_version
  )::text, 'UTF8')), 'hex');
  SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M09' OR v_prior.action <> 'target.capability.set' OR v_prior.request_hash <> v_fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
    END IF;
    RETURN app_internal.m09_read_target_policy(p_session_hash, p_module, p_target_type, p_target_id);
  END IF;

  SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, p_module, p_target_type, p_target_id);
  IF NOT v_res.allowed_view OR NOT v_res.can_manage_settings THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  -- Verify grantee is the active partner AND currently has allowed_view on this target (never elevate a non-viewer!).
  IF app_internal.m09_active_partner(v_actor) IS DISTINCT FROM p_grantee_id THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_grantee_res FROM app_internal.m09_resolve_target_for_account(p_grantee_id, NULL, p_module, p_target_type, p_target_id);
  IF NOT v_grantee_res.allowed_view THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_curr FROM couple_interaction.source_capabilities
  WHERE source_module = p_module AND target_type = p_target_type
    AND target_id = p_target_id AND grantee_id = p_grantee_id
  FOR UPDATE;

  IF coalesce(v_curr.version, 0) <> p_expected_version THEN
    RAISE EXCEPTION 'version conflict' USING ERRCODE = '40001';
  END IF;

  IF NOT FOUND THEN
    v_new_ver := 1;
    INSERT INTO couple_interaction.source_capabilities(
      source_module, target_type, target_id, grantee_id, can_react, can_comment, granted_by, updated_at, version
    ) VALUES (
      p_module, p_target_type, p_target_id, p_grantee_id, p_can_react, p_can_comment, v_actor, app_internal.m09_now(), v_new_ver
    );
  ELSE
    v_new_ver := v_curr.version + 1;
    UPDATE couple_interaction.source_capabilities
    SET can_react = p_can_react, can_comment = p_can_comment, granted_by = v_actor,
        updated_at = app_internal.m09_now(), version = v_new_ver
    WHERE source_module = p_module AND target_type = p_target_type
      AND target_id = p_target_id AND grantee_id = p_grantee_id;
  END IF;

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES (v_actor, p_command, 'M09', 'target.capability.set', v_fingerprint, p_target_id);

  PERFORM app_internal.m09_audit(
    v_actor, p_command, p_module, p_target_type, p_target_id, p_grantee_id,
    'target.capability.set', coalesce(v_curr.version, 0), v_new_ver,
    jsonb_build_object('canReact', p_can_react, 'canComment', p_can_comment, 'grantRole', v_grantee_res.grant_role), 'ok'
  );

  RETURN app_internal.m09_read_target_policy(p_session_hash, p_module, p_target_type, p_target_id);
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_set_source_capability(text, uuid, text, text, uuid, uuid, boolean, boolean, bigint) FROM PUBLIC;
