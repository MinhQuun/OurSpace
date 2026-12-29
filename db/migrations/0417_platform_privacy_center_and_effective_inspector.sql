-- Stage 13.04: Privacy Center (ST-11) and Effective Permission Inspector (ST-12).
-- Covers T07 (OS-M82S63), REV-0108, D13-18, D38, AC-M10-28..43, QA-10..14.
-- Keeps app_internal.inspect_resource_access and list_owned_resource_grants unchanged
-- for backward compatibility with existing callers/tests.

CREATE FUNCTION app_internal.inspect_effective_resource_access(
  p_session_hash text,
  p_resource uuid
)
RETURNS TABLE(
  resource_id uuid,
  resource_version bigint,
  module text,
  kind text,
  access_mode text,
  role text,
  space_state text,
  is_frozen boolean,
  base_read_allowed boolean,
  read_reason text,
  can_view boolean,
  can_edit boolean,
  can_comment boolean,
  can_react boolean,
  can_download boolean,
  can_share boolean,
  can_export boolean,
  can_restore boolean,
  requires_domain_policy boolean,
  linked_resources_independent boolean
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $function$
  WITH caller AS (
    SELECT app_internal.session_actor(p_session_hash) AS actor
  ),
  inspected AS (
    -- Select role and governing space_state from the SAME winning grant row
    -- so a Frozen Space's editor role can never be paired with an Active Space.
    SELECT
      r.*,
      caller.actor,
      app_internal.can_read_resource(p_session_hash, r.id) AS readable,
      CASE
        WHEN r.owner_id = caller.actor THEN 'owner'
        ELSE chosen.role
      END AS effective_role,
      CASE
        WHEN r.owner_id = caller.actor THEN owner_space.space_state
        ELSE chosen.space_state
      END AS governing_space_state
    FROM account_platform.resources r
    CROSS JOIN caller
    LEFT JOIN LATERAL (
      SELECT g.role, s.state AS space_state
      FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id = g.space_id
      LEFT JOIN account_platform.space_disconnects d ON d.space_id = s.id
      WHERE r.owner_id <> caller.actor
        AND g.resource_id = r.id
        AND g.grantee_id = caller.actor
        AND g.revoked_at IS NULL
        AND g.role IN ('editor', 'commenter', 'viewer')
        AND (
          s.state = 'active'
          OR (s.state IN ('disconnecting', 'frozen') AND d.processing_until > statement_timestamp())
        )
      ORDER BY
        (s.state = 'active') DESC,
        CASE g.role WHEN 'editor' THEN 1 WHEN 'commenter' THEN 2 ELSE 3 END,
        g.id
      LIMIT 1
    ) chosen ON true
    LEFT JOIN LATERAL (
      SELECT s.state AS space_state
      FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id = g.space_id
      WHERE r.owner_id = caller.actor
        AND g.resource_id = r.id
        AND g.revoked_at IS NULL
      ORDER BY (s.state <> 'active') DESC, g.granted_at DESC, g.id
      LIMIT 1
    ) owner_space ON true
    WHERE r.id = p_resource AND caller.actor IS NOT NULL
  ),
  computed AS (
    SELECT
      r.*,
      (r.governing_space_state IS NOT NULL AND r.governing_space_state <> 'active') AS frozen,
      (r.readable AND r.deleted_at IS NULL AND r.access_mode <> 'conditional') AS allow_view
    FROM inspected r
    WHERE r.owner_id = r.actor OR r.readable
  )
  SELECT
    c.id AS resource_id,
    c.version AS resource_version,
    c.module,
    c.kind,
    c.access_mode,
    c.effective_role AS role,
    c.governing_space_state AS space_state,
    c.frozen AS is_frozen,
    c.readable AS base_read_allowed,
    CASE
      WHEN c.deleted_at IS NOT NULL THEN 'source_deleted'
      WHEN c.access_mode = 'conditional' THEN 'domain_conditions_required'
      WHEN c.readable THEN 'base_acl_allowed'
      ELSE 'denied'
    END AS read_reason,
    c.allow_view AS can_view,
    (c.allow_view AND NOT c.frozen AND c.effective_role IN ('owner', 'editor')) AS can_edit,
    (c.allow_view AND NOT c.frozen AND c.effective_role IN ('owner', 'editor', 'commenter')) AS can_comment,
    (c.allow_view AND NOT c.frozen AND c.effective_role IN ('owner', 'editor', 'commenter')) AS can_react,
    -- Download and export are fail-closed (never inferred from generic grantee roles).
    (c.allow_view AND c.effective_role = 'owner') AS can_download,
    (c.owner_id = c.actor AND c.deleted_at IS NULL AND NOT c.frozen AND c.access_mode = 'standard') AS can_share,
    (c.allow_view AND c.effective_role = 'owner') AS can_export,
    (c.owner_id = c.actor AND c.deleted_at IS NOT NULL AND NOT c.frozen) AS can_restore,
    -- Publish, RSVP, Approval, Mutual Completion, Seal, Reveal require domain-specific checks.
    (c.module IN ('M01', 'M05', 'M06', 'M07', 'M08', 'M09') OR c.access_mode = 'conditional') AS requires_domain_policy,
    true AS linked_resources_independent
  FROM computed c;
$function$;
REVOKE ALL ON FUNCTION app_internal.inspect_effective_resource_access(text, uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.list_owned_resource_grants_detailed(
  p_session_hash text,
  p_resource uuid
)
RETURNS TABLE(
  grant_id uuid,
  resource_version bigint,
  grantee_id uuid,
  recipient_id uuid,
  recipient_name text,
  space_id uuid,
  space_state text,
  role text,
  granted_at timestamptz
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $function$
  SELECT
    g.id AS grant_id,
    r.version AS resource_version,
    g.grantee_id,
    g.grantee_id AS recipient_id,
    CASE
      WHEN a.state = 'active' AND s.state NOT IN ('closed', 'archived')
        THEN p.display_name
      ELSE NULL
    END AS recipient_name,
    g.space_id,
    s.state AS space_state,
    g.role,
    g.granted_at
  FROM account_platform.resources r
  JOIN account_platform.resource_grants g ON g.resource_id = r.id
  JOIN account_platform.couple_spaces s ON s.id = g.space_id
  JOIN account_platform.accounts a ON a.id = g.grantee_id
  LEFT JOIN account_platform.profiles p ON p.user_id = g.grantee_id
  WHERE r.id = p_resource
    AND r.owner_id = app_internal.session_actor(p_session_hash)
    AND g.revoked_at IS NULL
  ORDER BY g.granted_at, g.id;
$function$;
REVOKE ALL ON FUNCTION app_internal.list_owned_resource_grants_detailed(text, uuid) FROM PUBLIC;

-- ST-11 Privacy Center overview: caller's own active shared resources across M01-M10.
-- Returns up to 100 items with explicit has_more flag; never returns Partner Private/Secret data.
CREATE FUNCTION app_internal.list_my_privacy_overview(p_session_hash text)
RETURNS TABLE(
  resource_id uuid,
  module text,
  kind text,
  access_mode text,
  grant_id uuid,
  grantee_id uuid,
  recipient_id uuid,
  recipient_name text,
  role text,
  space_id uuid,
  space_state text,
  granted_at timestamptz,
  has_more boolean
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $function$
  WITH fetched AS (
    SELECT
      r.id AS resource_id,
      r.module,
      r.kind,
      r.access_mode,
      g.id AS grant_id,
      g.grantee_id,
      g.grantee_id AS recipient_id,
      CASE
        WHEN a.state = 'active' AND s.state NOT IN ('closed', 'archived')
          THEN p.display_name
        ELSE NULL
      END AS recipient_name,
      g.role,
      g.space_id,
      s.state AS space_state,
      g.granted_at,
      row_number() OVER (ORDER BY g.granted_at DESC, g.id DESC) AS rn
    FROM account_platform.resources r
    JOIN account_platform.resource_grants g ON g.resource_id = r.id
    JOIN account_platform.couple_spaces s ON s.id = g.space_id
    JOIN account_platform.accounts a ON a.id = g.grantee_id
    LEFT JOIN account_platform.profiles p ON p.user_id = g.grantee_id
    WHERE r.owner_id = app_internal.session_actor(p_session_hash)
      AND r.deleted_at IS NULL
      AND g.revoked_at IS NULL
    ORDER BY g.granted_at DESC, g.id DESC
    LIMIT 101
  ),
  meta AS (
    SELECT count(*) > 100 AS truncated FROM fetched
  )
  SELECT
    f.resource_id, f.module, f.kind, f.access_mode, f.grant_id,
    f.grantee_id, f.recipient_id, f.recipient_name, f.role,
    f.space_id, f.space_state, f.granted_at, m.truncated AS has_more
  FROM fetched f
  CROSS JOIN meta m
  WHERE f.rn <= 100
  ORDER BY f.rn;
$function$;
REVOKE ALL ON FUNCTION app_internal.list_my_privacy_overview(text) FROM PUBLIC;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION
      app_internal.inspect_effective_resource_access(text, uuid),
      app_internal.list_owned_resource_grants_detailed(text, uuid),
      app_internal.list_my_privacy_overview(text)
    TO ourspace_runtime;
  END IF;
END;
$runtime$;
