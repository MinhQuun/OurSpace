-- M09 Couple Interaction core schema (BRD M09 §2–§3, D01–D24, Docs/06_OURSPACE_SQL_RULES.md).
-- All tables live in couple_interaction with FORCE RLS and REVOKE ALL FROM PUBLIC.
-- Dedicated rate-limit budgets avoid colliding with M05/M08 request limits.

DO $policies$
DECLARE
  old_check text;
BEGIN
  SELECT pg_get_expr(conbin, conrelid) INTO STRICT old_check
  FROM pg_constraint
  WHERE conrelid = 'app_internal.pairing_request_policies'::regclass
    AND conname = 'pairing_request_policies_action_check';
  ALTER TABLE app_internal.pairing_request_policies
    DROP CONSTRAINT pairing_request_policies_action_check;
  EXECUTE format(
    'ALTER TABLE app_internal.pairing_request_policies ADD CONSTRAINT pairing_request_policies_action_check CHECK ((%s) OR action IN (''couple_interaction_read'',''couple_interaction_write''))',
    old_check
  );
END $policies$;

INSERT INTO app_internal.pairing_request_policies(action, max_requests, window_seconds)
VALUES
  ('couple_interaction_read', 600, 60),
  ('couple_interaction_write', 240, 60)
ON CONFLICT (action) DO NOTHING;

-- Clock wrapper matching m08_now() so disposable DB tests can verify 30-day Trash boundaries deterministically.
CREATE FUNCTION app_internal.m09_now()
RETURNS timestamptz
LANGUAGE sql
VOLATILE
SET search_path = pg_catalog, pg_temp
AS $$
  SELECT clock_timestamp();
$$;
REVOKE ALL ON FUNCTION app_internal.m09_now() FROM PUBLIC;

-- ENT-M09-03: Exact 6 approved P0 reaction types with stable IDs (D03).
CREATE TABLE couple_interaction.reaction_types (
  id text PRIMARY KEY CHECK (id IN ('love','adore','haha','touched','celebrate','special')),
  label text NOT NULL,
  symbol text NOT NULL,
  sort_order smallint NOT NULL UNIQUE CHECK (sort_order BETWEEN 1 AND 6)
);

INSERT INTO couple_interaction.reaction_types(id, label, symbol, sort_order)
VALUES
  ('love', 'Love', '❤️', 1),
  ('adore', 'Adore', '🥰', 2),
  ('haha', 'Haha', '😄', 3),
  ('touched', 'Touched', '🥹', 4),
  ('celebrate', 'Celebrate', '🎉', 5),
  ('special', 'Special', '✨', 6);

CREATE FUNCTION app_internal.m09_guard_reaction_types()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  RAISE EXCEPTION 'reaction_types is immutable' USING ERRCODE = '23514';
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_guard_reaction_types() FROM PUBLIC;

CREATE TRIGGER reaction_types_immutable
BEFORE INSERT OR UPDATE OR DELETE ON couple_interaction.reaction_types
FOR EACH ROW EXECUTE FUNCTION app_internal.m09_guard_reaction_types();

-- ENT-M09-09: Per-target interaction mode (D14). Can only narrow source rights.
CREATE TABLE couple_interaction.target_settings (
  source_module text NOT NULL CHECK (source_module ~ '^M0[1-8]$'),
  target_type text NOT NULL CHECK (target_type ~ '^[a-z][a-z0-9_]{0,63}$'),
  target_id uuid NOT NULL,
  mode text NOT NULL CHECK (mode IN ('both','reactions_only','comments_only','read_only')),
  updated_by uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  updated_at timestamptz NOT NULL DEFAULT app_internal.m09_now(),
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  PRIMARY KEY (source_module, target_type, target_id)
);

-- ENT-M09-08: Explicit per-target grantee interaction capabilities.
-- Viewer/Editor/Shared NEVER automatically imply can_react or can_comment.
CREATE TABLE couple_interaction.source_capabilities (
  source_module text NOT NULL CHECK (source_module ~ '^M0[1-8]$'),
  target_type text NOT NULL CHECK (target_type ~ '^[a-z][a-z0-9_]{0,63}$'),
  target_id uuid NOT NULL,
  grantee_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  can_react boolean NOT NULL DEFAULT false,
  can_comment boolean NOT NULL DEFAULT false,
  granted_by uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  updated_at timestamptz NOT NULL DEFAULT app_internal.m09_now(),
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  PRIMARY KEY (source_module, target_type, target_id, grantee_id)
);

-- ENT-M09-02: Reactions with strict uniqueness (at most 1 active per actor/target, D04).
CREATE TABLE couple_interaction.reactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source_module text NOT NULL CHECK (source_module ~ '^M0[1-8]$'),
  target_type text NOT NULL CHECK (target_type ~ '^[a-z][a-z0-9_]{0,63}$'),
  target_id uuid NOT NULL,
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  reaction_type text NOT NULL REFERENCES couple_interaction.reaction_types(id) ON DELETE RESTRICT,
  is_active boolean NOT NULL DEFAULT true,
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  created_at timestamptz NOT NULL DEFAULT app_internal.m09_now(),
  updated_at timestamptz NOT NULL DEFAULT app_internal.m09_now(),
  deactivated_at timestamptz,
  CHECK (is_active OR deactivated_at IS NOT NULL)
);

CREATE UNIQUE INDEX reactions_one_active_per_actor_target
  ON couple_interaction.reactions(source_module, target_type, target_id, actor_id)
  WHERE is_active;
CREATE INDEX reactions_target_active
  ON couple_interaction.reactions(source_module, target_type, target_id)
  WHERE is_active;

-- ENT-M09-04 / ENT-M09-06: Comments and 2-level reply threads (D05–D08).
CREATE TABLE couple_interaction.comments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source_module text NOT NULL CHECK (source_module ~ '^M0[1-8]$'),
  target_type text NOT NULL CHECK (target_type ~ '^[a-z][a-z0-9_]{0,63}$'),
  target_id uuid NOT NULL,
  root_id uuid NOT NULL REFERENCES couple_interaction.comments(id) ON DELETE RESTRICT,
  reply_to_comment_id uuid REFERENCES couple_interaction.comments(id) ON DELETE RESTRICT,
  author_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  body text NOT NULL CHECK (length(body) <= 10000),
  state text NOT NULL DEFAULT 'active' CHECK (state IN ('active','deleted','purged')),
  is_edited boolean NOT NULL DEFAULT false,
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  created_at timestamptz NOT NULL DEFAULT app_internal.m09_now(),
  updated_at timestamptz NOT NULL DEFAULT app_internal.m09_now(),
  deleted_at timestamptz,
  deleted_by uuid REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  trash_item_id uuid,
  CHECK (state <> 'active' OR length(btrim(body)) > 0),
  CHECK (state <> 'purged' OR body = ''),
  CHECK ((root_id = id AND reply_to_comment_id IS NULL) OR (root_id <> id AND reply_to_comment_id IS NOT NULL))
);

CREATE INDEX comments_target_created
  ON couple_interaction.comments(source_module, target_type, target_id, created_at ASC, id ASC);
CREATE INDEX comments_root_created
  ON couple_interaction.comments(root_id, created_at ASC, id ASC);
CREATE INDEX comments_author_active
  ON couple_interaction.comments(author_id, created_at DESC, id DESC)
  WHERE state = 'active';

-- ENT-M09-05: Immutable comment revision history (D07).
CREATE TABLE couple_interaction.comment_revisions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  comment_id uuid NOT NULL REFERENCES couple_interaction.comments(id) ON DELETE RESTRICT,
  revision bigint NOT NULL CHECK (revision > 0),
  author_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  body text NOT NULL CHECK (length(body) <= 10000),
  created_at timestamptz NOT NULL DEFAULT app_internal.m09_now(),
  UNIQUE (comment_id, revision)
);

-- ENT-M09-07: Mentions (never grant access, deduplicated per comment/recipient, D09).
CREATE TABLE couple_interaction.comment_mentions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  comment_id uuid NOT NULL REFERENCES couple_interaction.comments(id) ON DELETE RESTRICT,
  comment_version bigint NOT NULL CHECK (comment_version > 0),
  mentioned_account_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT app_internal.m09_now(),
  notified_at timestamptz,
  UNIQUE (comment_id, mentioned_account_id)
);

-- ENT-M09-11: Activity feed entries (always re-filtered by live ACL on read, D10).
CREATE TABLE couple_interaction.activity_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source_module text NOT NULL CHECK (source_module ~ '^M0[1-8]$'),
  target_type text NOT NULL CHECK (target_type ~ '^[a-z][a-z0-9_]{0,63}$'),
  target_id uuid NOT NULL,
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  event_type text NOT NULL CHECK (event_type IN (
    'comment.created','reply.created','comment.edited','comment.deleted','comment.restored',
    'reaction.set','reaction.removed'
  )),
  comment_id uuid REFERENCES couple_interaction.comments(id) ON DELETE RESTRICT,
  reaction_id uuid REFERENCES couple_interaction.reactions(id) ON DELETE RESTRICT,
  reaction_type text REFERENCES couple_interaction.reaction_types(id) ON DELETE RESTRICT,
  occurred_at timestamptz NOT NULL DEFAULT app_internal.m09_now()
);

CREATE INDEX activity_events_occurred
  ON couple_interaction.activity_events(occurred_at DESC, id DESC);
CREATE INDEX activity_events_target
  ON couple_interaction.activity_events(source_module, target_type, target_id, occurred_at DESC);

-- ENT-M09-12: Links M10 notifications to M09 targets for display-time/open-time ACL recheck.
CREATE TABLE couple_interaction.notification_refs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id uuid NOT NULL,
  notification_id uuid NOT NULL REFERENCES account_platform.notifications(id) ON DELETE RESTRICT,
  recipient_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  source_module text NOT NULL CHECK (source_module ~ '^M0[1-8]$'),
  target_type text NOT NULL CHECK (target_type ~ '^[a-z][a-z0-9_]{0,63}$'),
  target_id uuid NOT NULL,
  comment_id uuid REFERENCES couple_interaction.comments(id) ON DELETE RESTRICT,
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  reaction_type text REFERENCES couple_interaction.reaction_types(id) ON DELETE RESTRICT,
  category text NOT NULL CHECK (category IN ('m09_comment','m09_reply','m09_mention','m09_reaction')),
  created_at timestamptz NOT NULL DEFAULT app_internal.m09_now(),
  UNIQUE (notification_id)
);

CREATE INDEX notification_refs_recipient_target
  ON couple_interaction.notification_refs(recipient_id, source_module, target_type, target_id, actor_id);

-- ENT-M09-19 / ENT-M09-20: Append-only interaction audit events with permission snapshots.
CREATE TABLE couple_interaction.audit_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  command_id uuid,
  source_module text NOT NULL CHECK (source_module ~ '^M0[1-8]$'),
  target_type text NOT NULL CHECK (target_type ~ '^[a-z][a-z0-9_]{0,63}$'),
  target_id uuid NOT NULL,
  entity_id uuid,
  action text NOT NULL,
  previous_version bigint,
  current_version bigint,
  permission_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  result text NOT NULL,
  occurred_at timestamptz NOT NULL DEFAULT app_internal.m09_now()
);

CREATE INDEX audit_events_target
  ON couple_interaction.audit_events(source_module, target_type, target_id, occurred_at DESC, id DESC);
CREATE INDEX audit_events_entity
  ON couple_interaction.audit_events(entity_id, occurred_at DESC, id DESC);

-- Scoped export requests & backup snapshot indexes (rechecked at download/restore).
CREATE TABLE couple_interaction.export_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT app_internal.m09_now(),
  state text NOT NULL DEFAULT 'ready' CHECK (state IN ('ready','revoked','expired')),
  manifest jsonb NOT NULL DEFAULT '{}'::jsonb,
  content_hash text NOT NULL
);

CREATE TABLE couple_interaction.backup_snapshots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT app_internal.m09_now(),
  manifest jsonb NOT NULL DEFAULT '{}'::jsonb,
  content_hash text NOT NULL
);

-- Append-only guard for comment_revisions (allow purge body scrubbing via dedicated trigger bypass flag).
CREATE FUNCTION app_internal.m09_guard_append_only()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  IF TG_TABLE_NAME = 'comment_revisions' AND TG_OP = 'UPDATE'
     AND current_setting('app.m09_purge_scrub', true) = '1'
     AND NEW.id = OLD.id
     AND NEW.comment_id = OLD.comment_id
     AND NEW.revision = OLD.revision
     AND NEW.author_id = OLD.author_id
     AND NEW.body = '' THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'append-only table' USING ERRCODE = '23514';
END;
$$;
REVOKE ALL ON FUNCTION app_internal.m09_guard_append_only() FROM PUBLIC;

CREATE TRIGGER comment_revisions_append_only
BEFORE UPDATE OR DELETE ON couple_interaction.comment_revisions
FOR EACH ROW EXECUTE FUNCTION app_internal.m09_guard_append_only();

CREATE TRIGGER audit_events_append_only
BEFORE UPDATE OR DELETE ON couple_interaction.audit_events
FOR EACH ROW EXECUTE FUNCTION app_internal.m09_guard_append_only();

-- Enable and force RLS, revoke PUBLIC on all M09 tables.
DO $rls$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'reaction_types',
    'target_settings',
    'source_capabilities',
    'reactions',
    'comments',
    'comment_revisions',
    'comment_mentions',
    'activity_events',
    'notification_refs',
    'audit_events',
    'export_requests',
    'backup_snapshots'
  ] LOOP
    EXECUTE format('ALTER TABLE couple_interaction.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE couple_interaction.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON TABLE couple_interaction.%I FROM PUBLIC', t);
  END LOOP;
END $rls$;

CREATE FUNCTION app_internal.m09_audit(
  p_actor uuid,
  p_command uuid,
  p_module text,
  p_target_type text,
  p_target_id uuid,
  p_entity_id uuid,
  p_action text,
  p_prev_ver bigint,
  p_curr_ver bigint,
  p_perm_snapshot jsonb,
  p_result text
)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
  INSERT INTO couple_interaction.audit_events(
    actor_id, command_id, source_module, target_type, target_id,
    entity_id, action, previous_version, current_version, permission_snapshot, result, occurred_at
  ) VALUES (
    p_actor, p_command, p_module, p_target_type, p_target_id,
    p_entity_id, p_action, p_prev_ver, p_curr_ver, coalesce(p_perm_snapshot, '{}'::jsonb), p_result, app_internal.m09_now()
  );
$$;
REVOKE ALL ON FUNCTION app_internal.m09_audit(uuid,uuid,text,text,uuid,uuid,text,bigint,bigint,jsonb,text) FROM PUBLIC;
