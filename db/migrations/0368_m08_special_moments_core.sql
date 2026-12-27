-- M08 Stage 11: full Special Moments domain.
-- Private by default; conditional reveal for Capsules; Delivered != Opened;
-- Seal is an immutable app/backend access boundary (not E2EE).

-- ---------------------------------------------------------------------------
-- Role policies for standard M08 resources (generic permission API).
-- ---------------------------------------------------------------------------
INSERT INTO app_internal.resource_role_policies(module,kind,role) VALUES
  ('M08','surprise','viewer'),
  ('M08','moment','viewer'),('M08','moment','editor'),
  ('M08','collection','viewer'),('M08','collection','editor'),
  ('M08','milestone','viewer'),('M08','milestone','editor'),
  ('M08','letter','viewer'),('M08','letter','editor')
ON CONFLICT DO NOTHING;

-- ---------------------------------------------------------------------------
-- D35 / DEC-02 reveal policy. A frozen space never auto-enables; both active
-- members must explicitly consent after the disconnect origin.
-- ---------------------------------------------------------------------------
CREATE TABLE special_moments.reconnect_consents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  space_id uuid NOT NULL REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT,
  account_id uuid NOT NULL,
  consented_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  command_id uuid NOT NULL,
  UNIQUE (space_id,account_id,command_id),
  FOREIGN KEY (space_id,account_id) REFERENCES account_platform.couple_memberships(space_id,account_id) ON DELETE RESTRICT
);
ALTER TABLE special_moments.reconnect_consents ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.reconnect_consents FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.reconnect_consents FROM PUBLIC;

CREATE FUNCTION app_internal.m08_reveal_policy(p_space uuid)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE space_state text; disconnects_at timestamptz; consents integer;
BEGIN
  IF p_space IS NULL THEN RETURN 'Allowed'; END IF;
  SELECT state INTO space_state FROM account_platform.couple_spaces WHERE id=p_space;
  IF NOT FOUND THEN RETURN 'PausedDueToDisconnect'; END IF;
  IF space_state='active' THEN RETURN 'Allowed'; END IF;
  IF space_state IN ('archived','closed') THEN RETURN 'PausedDueToDisconnect'; END IF;
  SELECT initiated_at INTO disconnects_at FROM account_platform.space_disconnects WHERE space_id=p_space;
  IF disconnects_at IS NULL THEN RETURN 'PausedDueToDisconnect'; END IF;
  -- Every current member must consent; a closed/removed account can never consent.
  SELECT count(DISTINCT c.account_id) INTO consents
    FROM special_moments.reconnect_consents c
    JOIN account_platform.couple_memberships m ON m.space_id=c.space_id AND m.account_id=c.account_id
    JOIN account_platform.accounts a ON a.id=c.account_id AND a.state='active'
    WHERE c.space_id=p_space AND c.consented_at>=disconnects_at;
  IF consents>=2 THEN RETURN 'Allowed'; END IF;
  RETURN 'PausedDueToDisconnect';
END $$;

CREATE FUNCTION app_internal.m08_member_space(p_actor uuid,p_partner uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT s.id FROM account_platform.couple_spaces s
    JOIN account_platform.couple_memberships a ON a.space_id=s.id AND a.account_id=p_actor
    JOIN account_platform.couple_memberships b ON b.space_id=s.id AND b.account_id=p_partner
    JOIN account_platform.accounts pa ON pa.id=p_actor AND pa.state='active'
    JOIN account_platform.accounts pb ON pb.id=p_partner AND pb.state='active'
    WHERE s.state='active' AND p_actor<>p_partner
    LIMIT 1
$$;

-- Whether actor may edit a standard M08 resource: owner or live editor grant.
CREATE FUNCTION app_internal.m08_can_edit(p_session text,p_resource uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT EXISTS (
    SELECT 1 FROM account_platform.resources r
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session) actor) a
    WHERE r.id=p_resource AND r.module='M08' AND r.deleted_at IS NULL AND a.actor IS NOT NULL
      AND (r.owner_id=a.actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
        JOIN account_platform.accounts ga ON ga.id=a.actor AND ga.state='active'
        JOIN account_platform.accounts oa ON oa.id=r.owner_id AND oa.state='active'
        WHERE g.resource_id=r.id AND g.grantee_id=a.actor AND g.revoked_at IS NULL AND g.role='editor'
      ))
  )
$$;

CREATE FUNCTION app_internal.m08_role(p_session text,p_resource uuid)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT CASE WHEN r.owner_id=a.actor THEN 'owner' ELSE coalesce((
    SELECT g.role FROM account_platform.resource_grants g
    JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
    WHERE g.resource_id=r.id AND g.grantee_id=a.actor AND g.revoked_at IS NULL
    ORDER BY CASE g.role WHEN 'editor' THEN 1 WHEN 'viewer' THEN 2 ELSE 3 END LIMIT 1),'none') END
  FROM account_platform.resources r
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session) actor) a
  WHERE r.id=p_resource AND r.deleted_at IS NULL AND a.actor IS NOT NULL
$$;

-- ---------------------------------------------------------------------------
-- Moments, Perspectives, Collections, Milestones.
-- ---------------------------------------------------------------------------
CREATE TABLE special_moments.moments (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id) ON DELETE RESTRICT,
  owner_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  space_id uuid REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT,
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 160),
  body text NOT NULL DEFAULT '' CHECK (length(body)<=20000),
  occurred_on date NOT NULL,
  occurred_time time without time zone,
  timezone text,
  state text NOT NULL DEFAULT 'published' CHECK (state IN ('draft','published','archived')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  archived_at timestamptz,
  version bigint NOT NULL DEFAULT 1 CHECK (version>0),
  FOREIGN KEY (id,owner_id) REFERENCES account_platform.resources(id,owner_id) ON DELETE RESTRICT,
  CHECK (timezone IS NULL OR occurred_time IS NOT NULL),
  CHECK ((state='archived')=(archived_at IS NOT NULL)),
  CHECK (updated_at>=created_at)
);
ALTER TABLE special_moments.moments ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.moments FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.moments FROM PUBLIC;
CREATE INDEX m08_moments_timeline ON special_moments.moments(owner_id,occurred_on DESC,id DESC);
CREATE INDEX m08_moments_date ON special_moments.moments(occurred_on DESC,id DESC);

CREATE TABLE special_moments.moment_perspectives (
  moment_id uuid NOT NULL REFERENCES special_moments.moments(id) ON DELETE CASCADE,
  author_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  body text NOT NULL DEFAULT '' CHECK (length(body)<=20000),
  version bigint NOT NULL DEFAULT 1 CHECK (version>0),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (moment_id,author_id)
);
ALTER TABLE special_moments.moment_perspectives ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.moment_perspectives FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.moment_perspectives FROM PUBLIC;

CREATE TABLE special_moments.collections (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id) ON DELETE RESTRICT,
  owner_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  space_id uuid REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT,
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 160),
  description text NOT NULL DEFAULT '' CHECK (length(description)<=4000),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  archived_at timestamptz,
  FOREIGN KEY (id,owner_id) REFERENCES account_platform.resources(id,owner_id) ON DELETE RESTRICT
);
ALTER TABLE special_moments.collections ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.collections FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.collections FROM PUBLIC;

CREATE TABLE special_moments.collection_memberships (
  collection_id uuid NOT NULL REFERENCES special_moments.collections(id) ON DELETE CASCADE,
  moment_id uuid NOT NULL REFERENCES special_moments.moments(id) ON DELETE CASCADE,
  added_by uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (collection_id,moment_id)
);
ALTER TABLE special_moments.collection_memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.collection_memberships FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.collection_memberships FROM PUBLIC;

CREATE TABLE special_moments.milestones (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id) ON DELETE RESTRICT,
  owner_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  space_id uuid REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT,
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 160),
  description text NOT NULL DEFAULT '' CHECK (length(description)<=12000),
  occurred_on date,
  anniversary_id uuid REFERENCES couple_calendar.anniversaries(id) ON DELETE RESTRICT,
  state text NOT NULL DEFAULT 'published' CHECK (state IN ('draft','published','archived')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  archived_at timestamptz,
  version bigint NOT NULL DEFAULT 1 CHECK (version>0),
  FOREIGN KEY (id,owner_id) REFERENCES account_platform.resources(id,owner_id) ON DELETE RESTRICT,
  CHECK (occurred_on IS NOT NULL OR anniversary_id IS NOT NULL),
  CHECK (NOT (occurred_on IS NOT NULL AND anniversary_id IS NOT NULL)),
  CHECK ((state='archived')=(archived_at IS NOT NULL))
);
ALTER TABLE special_moments.milestones ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.milestones FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.milestones FROM PUBLIC;

-- ---------------------------------------------------------------------------
-- Love Letters: revisions, delivery, per-recipient state.
-- ---------------------------------------------------------------------------
CREATE TABLE special_moments.love_letters (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id) ON DELETE RESTRICT,
  author_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  recipient_id uuid REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  space_id uuid REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT,
  title text NOT NULL DEFAULT 'Thư riêng' CHECK (length(title)<=200),
  state text NOT NULL DEFAULT 'draft'
    CHECK (state IN ('draft','scheduled','processing','delivered','failed','cancelled')),
  scheduled_at timestamptz,
  timezone text,
  delivered_at timestamptz,
  delivered_revision bigint,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  version bigint NOT NULL DEFAULT 1 CHECK (version>0),
  FOREIGN KEY (id,author_id) REFERENCES account_platform.resources(id,owner_id) ON DELETE RESTRICT,
  CHECK (recipient_id IS NULL OR recipient_id<>author_id),
  CHECK ((state='delivered')=(delivered_at IS NOT NULL AND delivered_revision IS NOT NULL)),
  CHECK (state<>'delivered' OR space_id IS NOT NULL),
  CHECK ((state='cancelled')=(cancelled_at IS NOT NULL)),
  CHECK (state<>'scheduled' OR (scheduled_at IS NOT NULL AND recipient_id IS NOT NULL AND timezone IS NOT NULL)),
  CHECK (recipient_id IS NULL OR state IN ('draft','scheduled','processing','delivered','failed','cancelled'))
);
ALTER TABLE special_moments.love_letters ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.love_letters FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.love_letters FROM PUBLIC;
CREATE INDEX m08_letters_due ON special_moments.love_letters(scheduled_at,id)
  WHERE state='scheduled';
CREATE INDEX m08_letters_recipient ON special_moments.love_letters(recipient_id,state,delivered_at DESC);

CREATE TABLE special_moments.letter_revisions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  letter_id uuid NOT NULL REFERENCES special_moments.love_letters(id) ON DELETE CASCADE,
  revision bigint NOT NULL CHECK (revision>0),
  title text NOT NULL CHECK (length(title)<=200),
  body text NOT NULL DEFAULT '' CHECK (length(body)<=30000),
  created_by uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (letter_id,revision)
);
ALTER TABLE special_moments.letter_revisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.letter_revisions FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.letter_revisions FROM PUBLIC;

CREATE TABLE special_moments.letter_recipient_state (
  letter_id uuid NOT NULL REFERENCES special_moments.love_letters(id) ON DELETE RESTRICT,
  recipient_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  opened_at timestamptz,
  archived_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (letter_id,recipient_id)
);
ALTER TABLE special_moments.letter_recipient_state ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.letter_recipient_state FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.letter_recipient_state FROM PUBLIC;

CREATE FUNCTION app_internal.guard_delivered_letter()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF OLD.state='delivered' THEN
    RAISE EXCEPTION 'delivered letter is immutable' USING ERRCODE='23514';
  END IF;
  IF TG_OP='DELETE' THEN
    RAISE EXCEPTION 'retain delivered letter history' USING ERRCODE='23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER immutable_delivered_letter BEFORE UPDATE OR DELETE ON special_moments.love_letters
  FOR EACH ROW EXECUTE FUNCTION app_internal.guard_delivered_letter();

CREATE FUNCTION app_internal.guard_letter_revision()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE letter_state text;
BEGIN
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'letter revisions are immutable' USING ERRCODE='23514'; END IF;
  IF TG_OP='UPDATE' THEN RAISE EXCEPTION 'letter revisions are immutable' USING ERRCODE='23514'; END IF;
  SELECT state INTO letter_state FROM special_moments.love_letters WHERE id=NEW.letter_id;
  IF letter_state='delivered' THEN RAISE EXCEPTION 'delivered letter revision is frozen' USING ERRCODE='23514'; END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER immutable_letter_revision BEFORE INSERT OR UPDATE OR DELETE ON special_moments.letter_revisions
  FOR EACH ROW EXECUTE FUNCTION app_internal.guard_letter_revision();

-- ---------------------------------------------------------------------------
-- Secret Surprise: draft/preparing/revealed lifecycle additions.
-- ---------------------------------------------------------------------------
ALTER TABLE special_moments.secret_surprises DROP CONSTRAINT IF EXISTS secret_surprises_state_check;
ALTER TABLE special_moments.secret_surprises ADD CONSTRAINT secret_surprises_state_check
  CHECK (state IN ('draft','preparing','scheduled','revealed','cancelled','archived'));
ALTER TABLE special_moments.secret_surprises ADD COLUMN IF NOT EXISTS opened_at timestamptz;
ALTER TABLE special_moments.secret_surprises ADD COLUMN IF NOT EXISTS archived_at timestamptz;
ALTER TABLE special_moments.secret_surprises ADD COLUMN IF NOT EXISTS linked_task_id uuid;
ALTER TABLE special_moments.secret_surprises ADD COLUMN IF NOT EXISTS linked_expense_id uuid;

-- ---------------------------------------------------------------------------
-- Time Capsules: extend legacy one-text/one-recipient table for full builder.
-- Legacy rows stay compatible (state='sealed', recipient_id/content present).
-- ---------------------------------------------------------------------------
ALTER TABLE special_moments.time_capsules ALTER COLUMN recipient_id DROP NOT NULL;
ALTER TABLE special_moments.time_capsules ALTER COLUMN content DROP NOT NULL;
ALTER TABLE special_moments.time_capsules ADD COLUMN IF NOT EXISTS state text NOT NULL DEFAULT 'sealed'
  CHECK (state IN ('draft','ready','sealed','cancelled','archived'));
ALTER TABLE special_moments.time_capsules ADD COLUMN IF NOT EXISTS reveal_mode text NOT NULL DEFAULT 'secret'
  CHECK (reveal_mode IN ('secret','countdown'));
ALTER TABLE special_moments.time_capsules ADD COLUMN IF NOT EXISTS version bigint NOT NULL DEFAULT 1 CHECK (version>0);
ALTER TABLE special_moments.time_capsules ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT clock_timestamp();
ALTER TABLE special_moments.time_capsules ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT clock_timestamp();
ALTER TABLE special_moments.time_capsules ADD COLUMN IF NOT EXISTS archived_at timestamptz;

CREATE TABLE special_moments.time_capsule_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  capsule_id uuid NOT NULL REFERENCES special_moments.time_capsules(id) ON DELETE CASCADE,
  position integer NOT NULL DEFAULT 0 CHECK (position>=0),
  kind text NOT NULL CHECK (kind IN ('text','photo','video','link')),
  text_content text CHECK (text_content IS NULL OR length(text_content)<=20000),
  media_resource_id uuid REFERENCES account_platform.resources(id) ON DELETE RESTRICT,
  link_url text CHECK (link_url IS NULL OR link_url ~ '^https?://[^[:space:]]{1,500}$'),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (
    (kind='text' AND text_content IS NOT NULL AND length(btrim(text_content))>0 AND media_resource_id IS NULL AND link_url IS NULL)
    OR (kind IN ('photo','video') AND media_resource_id IS NOT NULL AND text_content IS NULL AND link_url IS NULL)
    OR (kind='link' AND link_url IS NOT NULL AND text_content IS NULL AND media_resource_id IS NULL)
  ),
  UNIQUE (capsule_id,position)
);
ALTER TABLE special_moments.time_capsule_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.time_capsule_items FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.time_capsule_items FROM PUBLIC;

CREATE TABLE special_moments.time_capsule_recipients (
  capsule_id uuid NOT NULL REFERENCES special_moments.time_capsules(id) ON DELETE CASCADE,
  recipient_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  opened_at timestamptz,
  archived_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (capsule_id,recipient_id)
);
ALTER TABLE special_moments.time_capsule_recipients ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.time_capsule_recipients FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.time_capsule_recipients FROM PUBLIC;

CREATE TABLE special_moments.time_capsule_confirmations (
  capsule_id uuid NOT NULL REFERENCES special_moments.time_capsules(id) ON DELETE CASCADE,
  collaborator_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  revision bigint NOT NULL CHECK (revision>0),
  confirmed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (capsule_id,collaborator_id,revision)
);
ALTER TABLE special_moments.time_capsule_confirmations ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.time_capsule_confirmations FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.time_capsule_confirmations FROM PUBLIC;

CREATE TABLE special_moments.time_capsule_cancel_confirmations (
  capsule_id uuid NOT NULL REFERENCES special_moments.time_capsules(id) ON DELETE CASCADE,
  collaborator_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  command_id uuid NOT NULL,
  confirmed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (capsule_id,collaborator_id)
);
ALTER TABLE special_moments.time_capsule_cancel_confirmations ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.time_capsule_cancel_confirmations FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.time_capsule_cancel_confirmations FROM PUBLIC;

CREATE TABLE special_moments.time_capsule_snapshots (
  capsule_id uuid PRIMARY KEY REFERENCES special_moments.time_capsules(id) ON DELETE RESTRICT,
  sealed_version bigint NOT NULL CHECK (sealed_version>0),
  original_unlock_at timestamptz NOT NULL,
  manifest jsonb NOT NULL CHECK (jsonb_typeof(manifest)='array'),
  snapshot jsonb NOT NULL CHECK (jsonb_typeof(snapshot)='object'),
  sealed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  sha256 text NOT NULL DEFAULT ''
);
ALTER TABLE special_moments.time_capsule_snapshots ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.time_capsule_snapshots FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.time_capsule_snapshots FROM PUBLIC;

CREATE FUNCTION app_internal.guard_capsule_snapshot_row()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  RAISE EXCEPTION 'sealed capsule snapshot is immutable' USING ERRCODE='23514';
END $$;
CREATE FUNCTION app_internal.fill_capsule_snapshot_hash()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  NEW.sha256:=encode(sha256(convert_to(NEW.snapshot::text,'UTF8')),'hex');
  RETURN NEW;
END $$;
CREATE TRIGGER fill_capsule_snapshot_hash BEFORE INSERT ON special_moments.time_capsule_snapshots
  FOR EACH ROW EXECUTE FUNCTION app_internal.fill_capsule_snapshot_hash();
CREATE TRIGGER immutable_capsule_snapshot_row BEFORE UPDATE OR DELETE ON special_moments.time_capsule_snapshots
  FOR EACH ROW EXECUTE FUNCTION app_internal.guard_capsule_snapshot_row();

-- Replace the legacy snapshot guard: draft/ready edits allowed; sealed immutable.
CREATE OR REPLACE FUNCTION app_internal.guard_time_capsule_snapshot()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF OLD.state IN ('draft','ready') THEN
    IF NEW.id<>OLD.id OR NEW.owner_id<>OLD.owner_id OR NEW.space_id<>OLD.space_id THEN
      RAISE EXCEPTION 'capsule identity is immutable' USING ERRCODE='23514';
    END IF;
    IF OLD.cancelled_at IS NOT NULL OR OLD.revoked_at IS NOT NULL THEN
      RAISE EXCEPTION 'cancelled capsule is immutable' USING ERRCODE='23514';
    END IF;
    NEW.updated_at:=clock_timestamp();
    NEW.version:=OLD.version+1;
    RETURN NEW;
  END IF;
  IF (NEW.id,NEW.owner_id,NEW.recipient_id,NEW.space_id,NEW.anniversary_id,NEW.title,
      NEW.content,NEW.unlock_at,NEW.timezone,NEW.sealed_at) IS DISTINCT FROM
     (OLD.id,OLD.owner_id,OLD.recipient_id,OLD.space_id,OLD.anniversary_id,OLD.title,
      OLD.content,OLD.unlock_at,OLD.timezone,OLD.sealed_at)
     OR OLD.cancelled_at IS NOT NULL OR OLD.revoked_at IS NOT NULL
     OR (OLD.opened_at IS NOT NULL AND NEW.opened_at IS DISTINCT FROM OLD.opened_at) THEN
    RAISE EXCEPTION 'sealed capsule is immutable' USING ERRCODE='23514';
  END IF;
  NEW.updated_at:=clock_timestamp();
  NEW.version:=OLD.version+1;
  RETURN NEW;
END $$;

-- ---------------------------------------------------------------------------
-- Backup/Export storage for M08.
-- ---------------------------------------------------------------------------
CREATE TABLE special_moments.backup_snapshots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  scope text NOT NULL CHECK (scope IN ('personal','shared')),
  payload jsonb NOT NULL CHECK (jsonb_typeof(payload)='object'),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE special_moments.backup_snapshots ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.backup_snapshots FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.backup_snapshots FROM PUBLIC;

CREATE TABLE special_moments.export_requests (
  job_id uuid PRIMARY KEY REFERENCES account_platform.export_jobs(id) ON DELETE RESTRICT,
  account_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  scope text NOT NULL CHECK (scope IN ('personal','shared')),
  payload jsonb NOT NULL CHECK (jsonb_typeof(payload)='object'),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE special_moments.export_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.export_requests FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.export_requests FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_reveal_policy(uuid),app_internal.m08_member_space(uuid,uuid),
  app_internal.m08_can_edit(text,uuid),app_internal.m08_role(text,uuid),
  app_internal.guard_delivered_letter(),app_internal.guard_letter_revision(),
  app_internal.guard_capsule_snapshot_row(),app_internal.fill_capsule_snapshot_hash() FROM PUBLIC;
