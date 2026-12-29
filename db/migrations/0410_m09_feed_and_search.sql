-- M09 Activity Feed (CI-08, D10) and ACL-first Comment Search (CI-11, D21).
-- Every single row is re-authorized against live source ACL & M08 reveal state at read time.
-- No total counts, snippets, facets, or timestamps ever leak unauthorized or deleted content.

CREATE FUNCTION app_internal.m09_activity_feed(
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

  -- Scan chronologically with live ACL filter (BR-M09-31..35, QA-22).
  FOR v_row IN
    SELECT ae.* FROM couple_interaction.activity_events ae
    WHERE (p_source_module IS NULL OR ae.source_module = p_source_module)
      AND (
        p_cursor_occurred_at IS NULL
        OR (ae.occurred_at, ae.id) < (p_cursor_occurred_at, p_cursor_id)
      )
    ORDER BY ae.occurred_at DESC, ae.id DESC
    LIMIT 500
  LOOP
    -- Never expose deleted/removed internal event bodies.
    SELECT * INTO v_res
    FROM app_internal.m09_resolve_target(p_session_hash, v_row.source_module, v_row.target_type, v_row.target_id);
    IF NOT v_res.allowed_view THEN
      CONTINUE;
    END IF;

    v_snippet := NULL;
    IF v_row.comment_id IS NOT NULL THEN
      SELECT * INTO v_comment FROM couple_interaction.comments WHERE id = v_row.comment_id;
      IF NOT FOUND OR v_comment.state <> 'active' THEN
        -- Do not leak deleted comment bodies via Feed!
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
REVOKE ALL ON FUNCTION app_internal.m09_activity_feed(text, timestamptz, uuid, integer, text) FROM PUBLIC;

-- ACL-first comment search (D21, BR-M09-22, EX-M09-37, AC-M09-21,49).
-- Only searches active comments on targets passing live m09_resolve_target BEFORE counting/faceting.
CREATE FUNCTION app_internal.m09_search_comments(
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

  -- First pass: live ACL filter across active comments matching query criteria.
  FOR v_comment IN
    SELECT c.* FROM couple_interaction.comments c
    WHERE c.state = 'active'
      AND (p_source_module IS NULL OR c.source_module = p_source_module)
      AND (p_author_id IS NULL OR c.author_id = p_author_id)
      AND (p_date_from IS NULL OR c.created_at::date >= p_date_from)
      AND (p_date_to IS NULL OR c.created_at::date <= p_date_to)
      AND (v_q = '' OR strpos(lower(c.body), lower(v_q)) > 0)
    ORDER BY c.created_at DESC, c.id DESC
    LIMIT 1000
  LOOP
    SELECT * INTO v_res
    FROM app_internal.m09_resolve_target(p_session_hash, v_comment.source_module, v_comment.target_type, v_comment.target_id);
    IF NOT v_res.allowed_view THEN
      CONTINUE;
    END IF;

    v_total := v_total + 1;
    v_cur_mod_cnt := coalesce((v_facets ->> v_comment.source_module)::integer, 0) + 1;
    v_facets := jsonb_set(v_facets, ARRAY[v_comment.source_module], to_jsonb(v_cur_mod_cnt));

    IF p_cursor_created_at IS NOT NULL AND (v_comment.created_at, v_comment.id) >= (p_cursor_created_at, p_cursor_id) THEN
      CONTINUE;
    END IF;

    IF v_emitted >= v_lim THEN
      v_has_more := true;
      CONTINUE;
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
REVOKE ALL ON FUNCTION app_internal.m09_search_comments(text, text, text, uuid, date, date, timestamptz, uuid, integer) FROM PUBLIC;
