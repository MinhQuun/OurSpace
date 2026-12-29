-- M09 Stage 12.07 Hardening Migration (REV-0091, REV-0092, REV-0094, REV-0095, REV-0096, REV-0098, REV-0099).
-- 1. Enforces M07 budget.space_id, budget.trip_id, and fund.space_id ACL directly inside m09_resolve_target_for_account.
-- 2. Aligns deep link v_href query params/hashes with actual M01-M08 Next.js routes.
-- 3. Returns viewerAccountId (caller's own UUID) in m09_read_target_policy for account-scoped draft isolation.
-- 4. Hardens m09_m08_capsule_visible_for_account membership check & safe UUID parsing.
-- 5. Moves cursor predicates into SQL WHERE and removes premature pre-ACL LIMIT caps in feed, search, and history.
-- 6. Adds request_hash replay verification on m09_restore_backup and live ACL recheck on m09_delete_comment replay.

CREATE OR REPLACE FUNCTION app_internal.m09_m08_capsule_visible_for_account(p_actor uuid, p_capsule_id uuid)
RETURNS boolean
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_cap special_moments.time_capsules%ROWTYPE;
  v_space uuid;
  v_rec special_moments.time_capsule_recipients%ROWTYPE;
  v_snap special_moments.time_capsule_snapshots%ROWTYPE;
  v_media jsonb;
  v_item jsonb;
  v_raw_id text;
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
  IF v_cap.state <> 'sealed' OR v_cap.cancelled_at IS NOT NULL OR v_cap.revoked_at IS NOT NULL THEN
    RETURN false;
  END IF;
  IF app_internal.m08_now() < v_cap.unlock_at THEN
    RETURN false;
  END IF;
  -- Live active space and consent check (D35), plus active membership check for p_actor (REV-0099).
  v_space := app_internal.m08_capsule_space(p_capsule_id);
  IF v_space IS NULL OR NOT EXISTS (
    SELECT 1 FROM account_platform.couple_memberships m
    WHERE m.space_id = v_space AND m.account_id = p_actor
  ) THEN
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
      v_raw_id := coalesce(NULLIF(v_item->>'media_id', ''), NULLIF(v_item->>'id', ''));
      IF v_raw_id IS NULL OR v_raw_id !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
        RETURN false;
      END IF;
      v_media_id := v_raw_id::uuid;
      IF NOT app_internal.m09_account_can_read_resource(p_actor, v_media_id) THEN
        RETURN false;
      END IF;
    END LOOP;
  END IF;
  RETURN true;
END;
$$;

CREATE OR REPLACE FUNCTION app_internal.m09_resolve_target_for_account(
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
  v_owner uuid := NULL;
  v_state text := 'unavailable';
  v_label text := NULL;
  v_href text := NULL;
  v_role text := NULL;
  v_allowed boolean := false;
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
  v_space_id uuid := NULL;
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

  -- Resolve per allowlisted (source_module, target_type) with accurate M01-M08 deep links (REV-0092).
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
      IF EXISTS (
        SELECT 1 FROM photobooks.pages p
        WHERE p.id = p_target_id
          AND (p.access_mode = 'inherited' OR app_internal.m09_account_can_read_resource(p_actor, p.id))
      ) THEN
        v_allowed := true;
        v_acl_res_id := CASE WHEN EXISTS (
          SELECT 1 FROM photobooks.pages p WHERE p.id = p_target_id AND p.access_mode = 'inherited'
        ) THEN v_book_id ELSE p_target_id END;
        v_href := '/photobooks/' || v_book_id::text || '#page=' || p_target_id::text;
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
      v_href := '/diary/read?entry=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M02' AND p_target_type = 'media' THEN
    SELECT r.owner_id, 'active', m.title INTO v_owner, v_state, v_label
    FROM media_library.media m
    JOIN account_platform.resources r ON r.id = m.id AND r.module = 'M02' AND r.kind = 'media' AND r.deleted_at IS NULL
    WHERE m.id = p_target_id;
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/media';
    END IF;

  ELSIF p_module = 'M02' AND p_target_type = 'album' THEN
    SELECT r.owner_id, 'active', a.title INTO v_owner, v_state, v_label
    FROM media_library.albums a
    JOIN account_platform.resources r ON r.id = a.id AND r.module = 'M02' AND r.kind = 'album' AND r.deleted_at IS NULL
    WHERE a.id = p_target_id;
    IF FOUND AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/media';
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
      v_href := '/places?id=' || p_target_id::text;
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
      v_href := '/places/visits?id=' || p_target_id::text;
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
      v_href := '/places/plans?id=' || p_target_id::text;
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
      v_href := '/trips/' || v_trip_id::text;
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
      v_href := '/calendar';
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
      v_href := '/bucket-list?id=' || p_target_id::text;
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
      v_href := '/bucket-list?id=' || p_target_id::text;
    END IF;

  ELSIF p_module = 'M06' AND p_target_type = 'achievement' THEN
    SELECT a.owner_id, 'completed', a.title, coalesce(a.goal_id, a.wish_id)
    INTO v_owner, v_state, v_label, v_acl_res_id
    FROM bucket_list.achievements a
    WHERE a.id = p_target_id;
    IF FOUND AND v_acl_res_id IS NOT NULL AND app_internal.m09_account_can_read_resource(p_actor, v_acl_res_id) THEN
      v_allowed := true;
      v_href := '/bucket-list?id=' || v_acl_res_id::text;
    END IF;

  ELSIF p_module = 'M07' AND p_target_type = 'expense' THEN
    SELECT r.owner_id, e.status, e.title, e.space_id
    INTO v_owner, v_state, v_label, v_space_id
    FROM budget_savings.expenses e
    JOIN account_platform.resources r ON r.id = e.id AND r.module = 'M07' AND r.kind = 'expense' AND r.deleted_at IS NULL
    WHERE e.id = p_target_id;
    IF FOUND
       AND app_internal.m09_account_can_read_resource(p_actor, p_target_id)
       AND (v_space_id IS NULL OR app_internal.m09_account_can_read_resource(p_actor, v_space_id)) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/budget-savings';
    END IF;

  ELSIF p_module = 'M07' AND p_target_type = 'budget' THEN
    -- Hardened (REV-0091): enforce BOTH budget.space_id AND budget.trip_id ACL directly.
    SELECT r.owner_id, 'active', b.title, b.space_id, b.trip_id
    INTO v_owner, v_state, v_label, v_space_id, v_trip_id
    FROM budget_savings.budgets b
    JOIN account_platform.resources r ON r.id = b.id AND r.module = 'M07' AND r.kind = 'budget' AND r.deleted_at IS NULL
    WHERE b.id = p_target_id;
    IF FOUND
       AND app_internal.m09_account_can_read_resource(p_actor, p_target_id)
       AND (v_space_id IS NULL OR app_internal.m09_account_can_read_resource(p_actor, v_space_id))
       AND (v_trip_id IS NULL OR app_internal.m09_account_can_read_resource(p_actor, v_trip_id)) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/budget-savings';
    END IF;

  ELSIF p_module = 'M07' AND p_target_type = 'fund' THEN
    -- Hardened (REV-0091): enforce fund.space_id ACL directly inside resolver.
    SELECT r.owner_id, f.state, f.title, f.space_id
    INTO v_owner, v_state, v_label, v_space_id
    FROM budget_savings.funds f
    JOIN account_platform.resources r ON r.id = f.id AND r.module = 'M07' AND r.kind = 'fund' AND r.deleted_at IS NULL
    WHERE f.id = p_target_id;
    IF FOUND
       AND app_internal.m09_account_can_read_resource(p_actor, p_target_id)
       AND (v_space_id IS NULL OR app_internal.m09_account_can_read_resource(p_actor, v_space_id)) THEN
      v_allowed := true;
      v_acl_res_id := p_target_id;
      v_href := '/budget-savings';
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
        v_href := '/special-moments?moment=' || p_target_id::text;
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
        v_href := '/special-moments';
      END IF;
    END IF;

  ELSIF p_module = 'M08' AND p_target_type = 'letter' THEN
    SELECT l.author_id, l.state, l.title
    INTO v_owner, v_state, v_label
    FROM special_moments.love_letters l
    JOIN account_platform.resources r ON r.id = l.id AND r.module = 'M08' AND r.kind = 'letter' AND r.deleted_at IS NULL
    WHERE l.id = p_target_id AND l.state = 'delivered';
    IF FOUND THEN
      IF p_actor = v_owner AND app_internal.m09_account_can_read_resource(p_actor, p_target_id) THEN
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
    RETURN QUERY SELECT false, false, false, false, false, false, NULL::uuid, 'unavailable'::text, NULL::text, NULL::text, 'read_only'::text, 0::bigint, NULL::text, false, false;
    RETURN;
  END IF;

  IF NOT v_allowed THEN
    RETURN QUERY SELECT false, false, false, false, false, false, NULL::uuid, 'unavailable'::text, NULL::text, NULL::text, 'read_only'::text, 0::bigint, NULL::text, false, false;
    RETURN;
  END IF;

  v_space_active := app_internal.m09_actor_active_in_resource_space(p_actor, v_owner);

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
      v_role := coalesce(v_role, 'recipient');
      v_has_cap := true;
      v_src_react := true;
      v_src_comment := true;
    ELSE
      v_has_cap := false;
      v_src_react := false;
      v_src_comment := false;
    END IF;
  END IF;

  IF NOT v_space_active THEN
    v_src_react := false;
    v_src_comment := false;
    v_can_manage := false;
  END IF;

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

-- Include caller's own UUID (viewerAccountId) so browser draft storage isolates accounts on shared tabs (REV-0094).
CREATE OR REPLACE FUNCTION app_internal.m09_read_target_policy(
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
    'viewerAccountId', v_actor,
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

-- Hardened feed without premature global LIMIT before ACL filtering (REV-0095).
CREATE OR REPLACE FUNCTION app_internal.m09_activity_feed(
  p_session_hash text,
  p_cursor_occurred_at timestamptz DEFAULT NULL,
  p_cursor_id uuid DEFAULT NULL,
  p_limit integer DEFAULT 20,
  p_source_module text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_lim integer := GREATEST(1, LEAST(coalesce(p_limit, 20), 50));
  v_row couple_interaction.activity_events%ROWTYPE;
  v_res record;
  v_comment couple_interaction.comments%ROWTYPE;
  v_items jsonb := '[]'::jsonb;
  v_count integer := 0;
  v_last_at timestamptz := NULL;
  v_last_id uuid := NULL;
  v_has_more boolean := false;
  v_snippet text;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  IF p_source_module IS NOT NULL AND p_source_module !~ '^M0[1-8]$' THEN
    RAISE EXCEPTION 'invalid module filter' USING ERRCODE = '22023';
  END IF;

  FOR v_row IN
    SELECT ae.* FROM couple_interaction.activity_events ae
    WHERE (p_source_module IS NULL OR ae.source_module = p_source_module)
      AND (
        p_cursor_occurred_at IS NULL
        OR (ae.occurred_at, ae.id) < (p_cursor_occurred_at, p_cursor_id)
      )
    ORDER BY ae.occurred_at DESC, ae.id DESC
  LOOP
    SELECT * INTO v_res
    FROM app_internal.m09_resolve_target(p_session_hash, v_row.source_module, v_row.target_type, v_row.target_id);
    IF NOT v_res.allowed_view THEN
      CONTINUE;
    END IF;

    v_snippet := NULL;
    IF v_row.comment_id IS NOT NULL THEN
      SELECT * INTO v_comment FROM couple_interaction.comments WHERE id = v_row.comment_id;
      IF NOT FOUND OR v_comment.state <> 'active' THEN
        IF v_row.event_type IN ('comment.created','reply.created','comment.edited') THEN
          CONTINUE;
        END IF;
      ELSE
        v_snippet := left(v_comment.body, 140);
      END IF;
    END IF;

    IF v_count >= v_lim THEN
      v_has_more := true;
      EXIT;
    END IF;

    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'id', v_row.id,
      'sourceModule', v_row.source_module,
      'targetType', v_row.target_type,
      'targetId', v_row.target_id,
      'safeLabel', v_res.safe_label,
      'linkHref', v_res.link_href,
      'actorId', v_row.actor_id,
      'actorLabel', app_internal.m09_display_name(v_actor, v_row.actor_id),
      'isSelf', v_row.actor_id = v_actor,
      'eventType', v_row.event_type,
      'commentId', v_row.comment_id,
      'reactionType', v_row.reaction_type,
      'snippet', v_snippet,
      'occurredAt', v_row.occurred_at
    ));
    v_count := v_count + 1;
    v_last_at := v_row.occurred_at;
    v_last_id := v_row.id;
  END LOOP;

  RETURN jsonb_build_object(
    'items', v_items,
    'nextCursor', CASE WHEN v_has_more THEN jsonb_build_object('occurredAt', v_last_at, 'id', v_last_id) ELSE NULL END
  );
END;
$$;

-- Hardened ACL-first comment search with cursor inside SQL WHERE & no premature LIMIT cap (REV-0095).
CREATE OR REPLACE FUNCTION app_internal.m09_search_comments(
  p_session_hash text,
  p_query text,
  p_source_module text DEFAULT NULL,
  p_author_id uuid DEFAULT NULL,
  p_date_from date DEFAULT NULL,
  p_date_to date DEFAULT NULL,
  p_cursor_created_at timestamptz DEFAULT NULL,
  p_cursor_id uuid DEFAULT NULL,
  p_limit integer DEFAULT 20
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_lim integer := GREATEST(1, LEAST(coalesce(p_limit, 20), 50));
  v_q text := btrim(coalesce(p_query, ''));
  v_comment couple_interaction.comments%ROWTYPE;
  v_res record;
  v_items jsonb := '[]'::jsonb;
  v_facets jsonb := '{}'::jsonb;
  v_total bigint := 0;
  v_has_more boolean := false;
  v_last_at timestamptz := NULL;
  v_last_id uuid := NULL;
  v_emitted integer := 0;
  v_cur_mod_cnt integer;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;
  IF length(v_q) > 200 THEN
    RAISE EXCEPTION 'query too long' USING ERRCODE = '22023';
  END IF;
  IF p_source_module IS NOT NULL AND p_source_module !~ '^M0[1-8]$' THEN
    RAISE EXCEPTION 'invalid module filter' USING ERRCODE = '22023';
  END IF;

  -- Totals & facets across ALL authorized matching rows (no premature LIMIT cap).
  FOR v_comment IN
    SELECT c.* FROM couple_interaction.comments c
    WHERE c.state = 'active'
      AND (p_source_module IS NULL OR c.source_module = p_source_module)
      AND (p_author_id IS NULL OR c.author_id = p_author_id)
      AND (p_date_from IS NULL OR c.created_at::date >= p_date_from)
      AND (p_date_to IS NULL OR c.created_at::date <= p_date_to)
      AND (v_q = '' OR strpos(lower(c.body), lower(v_q)) > 0)
    ORDER BY c.created_at DESC, c.id DESC
  LOOP
    SELECT * INTO v_res
    FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type, v_comment.target_id);
    IF NOT v_res.allowed_view THEN
      CONTINUE;
    END IF;
    v_total := v_total + 1;
    v_cur_mod_cnt := coalesce((v_facets ->> v_comment.source_module)::integer, 0) + 1;
    v_facets := jsonb_set(v_facets, ARRAY[v_comment.source_module], to_jsonb(v_cur_mod_cnt));
  END LOOP;

  -- Keyset-paginated slice with cursor directly in WHERE clause.
  FOR v_comment IN
    SELECT c.* FROM couple_interaction.comments c
    WHERE c.state = 'active'
      AND (p_source_module IS NULL OR c.source_module = p_source_module)
      AND (p_author_id IS NULL OR c.author_id = p_author_id)
      AND (p_date_from IS NULL OR c.created_at::date >= p_date_from)
      AND (p_date_to IS NULL OR c.created_at::date <= p_date_to)
      AND (v_q = '' OR strpos(lower(c.body), lower(v_q)) > 0)
      AND (
        p_cursor_created_at IS NULL
        OR (c.created_at, c.id) < (p_cursor_created_at, p_cursor_id)
      )
    ORDER BY c.created_at DESC, c.id DESC
  LOOP
    SELECT * INTO v_res
    FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type, v_comment.target_id);
    IF NOT v_res.allowed_view THEN
      CONTINUE;
    END IF;

    IF v_emitted >= v_lim THEN
      v_has_more := true;
      EXIT;
    END IF;

    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'id', v_comment.id,
      'sourceModule', v_comment.source_module,
      'targetType', v_comment.target_type,
      'targetId', v_comment.target_id,
      'safeLabel', v_res.safe_label,
      'linkHref', v_res.link_href,
      'authorId', v_comment.author_id,
      'authorLabel', app_internal.m09_display_name(v_actor, v_comment.author_id),
      'snippet', left(v_comment.body, 220),
      'isEdited', v_comment.is_edited,
      'createdAt', v_comment.created_at
    ));
    v_emitted := v_emitted + 1;
    v_last_at := v_comment.created_at;
    v_last_id := v_comment.id;
  END LOOP;

  RETURN jsonb_build_object(
    'items', v_items,
    'total', v_total,
    'facets', v_facets,
    'nextCursor', CASE WHEN v_has_more THEN jsonb_build_object('createdAt', v_last_at, 'id', v_last_id) ELSE NULL END
  );
END;
$$;

-- Hardened history stopping after 100 authorized rows instead of truncating pre-ACL (REV-0095).
CREATE OR REPLACE FUNCTION app_internal.m09_read_history(
  p_session_hash text,
  p_module text DEFAULT NULL,
  p_target_type text DEFAULT NULL,
  p_target_id uuid DEFAULT NULL,
  p_comment_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_ev couple_interaction.audit_events%ROWTYPE;
  v_res record;
  v_events jsonb := '[]'::jsonb;
  v_revisions jsonb := '[]'::jsonb;
  v_comment couple_interaction.comments%ROWTYPE;
  v_emitted integer := 0;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  FOR v_ev IN
    SELECT * FROM couple_interaction.audit_events ae
    WHERE (p_module IS NULL OR ae.source_module = p_module)
      AND (p_target_type IS NULL OR ae.target_type = p_target_type)
      AND (p_target_id IS NULL OR ae.target_id = p_target_id)
      AND (p_comment_id IS NULL OR ae.entity_id = p_comment_id)
    ORDER BY ae.occurred_at DESC, ae.id DESC
  LOOP
    SELECT * INTO v_res
    FROM app_internal.m09_resolve_target(p_session_hash, v_ev.source_module, v_ev.target_type, v_ev.target_id);
    IF NOT v_res.allowed_view THEN
      CONTINUE;
    END IF;
    v_events := v_events || jsonb_build_array(jsonb_build_object(
      'id', v_ev.id,
      'sourceModule', v_ev.source_module,
      'targetType', v_ev.target_type,
      'targetId', v_ev.target_id,
      'safeLabel', v_res.safe_label,
      'entityId', v_ev.entity_id,
      'actorLabel', app_internal.m09_display_name(v_actor, v_ev.actor_id),
      'action', v_ev.action,
      'previousVersion', v_ev.previous_version,
      'currentVersion', v_ev.current_version,
      'occurredAt', v_ev.occurred_at
    ));
    v_emitted := v_emitted + 1;
    EXIT WHEN v_emitted >= 100;
  END LOOP;

  IF p_comment_id IS NOT NULL THEN
    SELECT * INTO v_comment FROM couple_interaction.comments WHERE id = p_comment_id;
    IF FOUND AND v_comment.author_id = v_actor AND v_comment.state = 'active' THEN
      SELECT * INTO v_res
      FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type, v_comment.target_id);
      IF v_res.allowed_view THEN
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'revision', r.revision,
          'body', r.body,
          'createdAt', r.created_at
        ) ORDER BY r.revision DESC), '[]'::jsonb)
        INTO v_revisions
        FROM couple_interaction.comment_revisions r
        WHERE r.comment_id = p_comment_id;
      END IF;
    END IF;
  END IF;

  RETURN jsonb_build_object('events', v_events, 'revisions', v_revisions);
END;
$$;

-- Hardened delete replay: recheck live ACL before returning comment payload (REV-0098).
CREATE OR REPLACE FUNCTION app_internal.m09_delete_comment(
  p_session_hash text,
  p_command uuid,
  p_comment_id uuid,
  p_expected_version bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_comment couple_interaction.comments%ROWTYPE;
  v_prior app_internal.command_receipts%ROWTYPE;
  v_res record;
  v_now timestamptz;
  v_new_ver bigint;
  v_space uuid;
  v_trash_id uuid := gen_random_uuid();
  v_fingerprint text;
BEGIN
  IF v_actor IS NULL OR p_command IS NULL OR p_comment_id IS NULL OR p_expected_version IS NULL OR p_expected_version < 1 THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('m09:cmd:' || v_actor::text || ':' || p_command::text, 0));

  v_fingerprint := encode(sha256(convert_to(jsonb_build_array(p_comment_id, p_expected_version)::text, 'UTF8')), 'hex');

  SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M09' OR v_prior.action <> 'comment.delete' OR v_prior.request_hash <> v_fingerprint THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO v_comment FROM couple_interaction.comments WHERE id = p_comment_id;
    SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type, v_comment.target_id);
    IF NOT v_res.allowed_view THEN
      RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
    END IF;
    RETURN app_internal.m09_comment_json(v_actor, v_comment);
  END IF;

  SELECT * INTO v_comment FROM couple_interaction.comments WHERE id = p_comment_id FOR UPDATE;
  IF NOT FOUND OR v_comment.author_id <> v_actor THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  IF v_comment.state = 'deleted' THEN
    INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES (v_actor, p_command, 'M09', 'comment.delete', v_fingerprint, p_comment_id);
    RETURN app_internal.m09_comment_json(v_actor, v_comment);
  END IF;

  IF v_comment.state = 'purged' OR v_comment.version <> p_expected_version THEN
    RAISE EXCEPTION 'version conflict' USING ERRCODE = '40001';
  END IF;

  v_now := app_internal.m09_now();
  v_new_ver := v_comment.version + 1;

  SELECT m.space_id INTO v_space
  FROM account_platform.couple_memberships m
  JOIN account_platform.couple_spaces s ON s.id = m.space_id AND s.state = 'active'
  WHERE m.account_id = v_actor
  LIMIT 1;

  INSERT INTO account_platform.trashed_items(
    id, owner_id, space_id, source_module, source_type, source_id, title_key, trashed_at, expires_at, state
  ) VALUES (
    v_trash_id, v_actor, v_space, 'M09', 'comment', p_comment_id, 'Bình luận đã xóa',
    v_now, v_now + interval '30 days', 'trashed'
  );

  UPDATE couple_interaction.comments
  SET state = 'deleted', deleted_at = v_now, deleted_by = v_actor, updated_at = v_now,
      version = v_new_ver, trash_item_id = v_trash_id
  WHERE id = p_comment_id
  RETURNING * INTO v_comment;

  INSERT INTO couple_interaction.activity_events(
    source_module, target_type, target_id, actor_id, event_type, comment_id, occurred_at
  ) VALUES (
    v_comment.source_module, v_comment.target_type, v_comment.target_id, v_actor, 'comment.deleted', p_comment_id, v_now
  );

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES (v_actor, p_command, 'M09', 'comment.delete', v_fingerprint, p_comment_id);

  SELECT * INTO v_res FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type, v_comment.target_id);
  PERFORM app_internal.m09_audit(
    v_actor, p_command, v_comment.source_module, v_comment.target_type, v_comment.target_id, p_comment_id,
    'comment.deleted', p_expected_version, v_new_ver,
    jsonb_build_object('mode', coalesce(v_res.mode, 'unavailable'), 'trashItemId', v_trash_id), 'ok'
  );

  RETURN app_internal.m09_comment_json(v_actor, v_comment);
END;
$$;

-- Hardened backup restore replay checking request_hash against snapshotId (REV-0096).
CREATE OR REPLACE FUNCTION app_internal.m09_restore_backup(p_session_hash text, p_command uuid, p_snapshot_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_actor uuid := app_internal.session_actor(p_session_hash);
  v_prior app_internal.command_receipts%ROWTYPE;
  v_snap couple_interaction.backup_snapshots%ROWTYPE;
  v_item jsonb;
  v_restored integer := 0;
  v_skipped integer := 0;
  v_comment_id uuid;
  v_req_hash text;
BEGIN
  IF v_actor IS NULL OR p_command IS NULL OR p_snapshot_id IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  v_req_hash := encode(sha256(convert_to(p_snapshot_id::text, 'UTF8')), 'hex');

  SELECT * INTO v_prior FROM app_internal.command_receipts WHERE actor_id = v_actor AND command_id = p_command;
  IF FOUND THEN
    IF v_prior.module <> 'M09' OR v_prior.action <> 'backup.restore' OR v_prior.request_hash <> v_req_hash THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE = '40001';
    END IF;
    RETURN jsonb_build_object('snapshotId', v_prior.result_ref, 'replayed', true);
  END IF;

  SELECT * INTO v_snap FROM couple_interaction.backup_snapshots WHERE id = p_snapshot_id AND owner_id = v_actor;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'denied' USING ERRCODE = '42501';
  END IF;

  IF encode(sha256(convert_to(v_snap.manifest::text, 'UTF8')), 'hex') <> v_snap.content_hash THEN
    RAISE EXCEPTION 'backup corrupted' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(v_snap.manifest->'comments', '[]'::jsonb)) LOOP
    v_comment_id := (v_item->>'id')::uuid;
    IF (v_item->>'state') = 'active' AND EXISTS (
      SELECT 1 FROM couple_interaction.comments c
      JOIN account_platform.trashed_items t ON t.id = c.trash_item_id AND t.state = 'trashed'
      WHERE c.id = v_comment_id AND c.author_id = v_actor AND c.state = 'deleted'
        AND t.expires_at > app_internal.m09_now()
    ) THEN
      BEGIN
        UPDATE account_platform.trashed_items t
        SET state = 'restored'
        FROM couple_interaction.comments c
        WHERE c.id = v_comment_id AND t.id = c.trash_item_id AND t.state = 'trashed';
        v_restored := v_restored + 1;
      EXCEPTION WHEN SQLSTATE '42501' OR SQLSTATE '23505' THEN
        v_skipped := v_skipped + 1;
      END;
    ELSE
      v_skipped := v_skipped + 1;
    END IF;
  END LOOP;

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
  VALUES (v_actor, p_command, 'M09', 'backup.restore', v_req_hash, p_snapshot_id);

  RETURN jsonb_build_object(
    'snapshotId', p_snapshot_id,
    'restoredCount', v_restored,
    'skippedCount', v_skipped
  );
END;
$$;
