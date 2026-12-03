-- M01 first vertical slice: private Photobook and its stable opening Page.
CREATE SCHEMA IF NOT EXISTS m01;
REVOKE ALL ON SCHEMA m01 FROM PUBLIC;

CREATE TABLE m01.photobooks (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  title text NOT NULL CHECK (length(btrim(title)) > 0),
  description text,
  orientation text NOT NULL CHECK (orientation IN ('portrait', 'landscape')),
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'published', 'archived', 'trashed')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  FOREIGN KEY (id, owner_id) REFERENCES m10.resources(id, owner_id) ON DELETE RESTRICT,
  CHECK (updated_at >= created_at)
);

CREATE TABLE m01.pages (
  id uuid PRIMARY KEY,
  book_id uuid NOT NULL REFERENCES m01.photobooks(id) ON DELETE RESTRICT,
  owner_id uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  page_order bigint NOT NULL CHECK (page_order > 0),
  title text NOT NULL DEFAULT '',
  content jsonb NOT NULL DEFAULT '{"elements":[]}'::jsonb CHECK (jsonb_typeof(content) = 'object'),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
  FOREIGN KEY (id, owner_id) REFERENCES m10.resources(id, owner_id) ON DELETE RESTRICT,
  UNIQUE (book_id, page_order),
  CHECK (updated_at >= created_at)
);

ALTER TABLE m01.photobooks ENABLE ROW LEVEL SECURITY;
ALTER TABLE m01.photobooks FORCE ROW LEVEL SECURITY;
ALTER TABLE m01.pages ENABLE ROW LEVEL SECURITY;
ALTER TABLE m01.pages FORCE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA m01 FROM PUBLIC;

CREATE FUNCTION app_internal.register_photobook(
  p_session_hash text,
  p_command uuid,
  p_title text,
  p_description text,
  p_orientation text
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_id uuid;
  page_id uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_title IS NULL OR p_orientation IS NULL THEN
    RAISE EXCEPTION 'invalid photobook registration' USING ERRCODE='22023';
  END IF;
  IF length(btrim(p_title)) < 1 OR p_orientation NOT IN ('portrait', 'landscape') THEN
    RAISE EXCEPTION 'invalid photobook fields' USING ERRCODE='22023';
  END IF;

  -- Serialize a repeated command ID so concurrent retries create one Book/Page pair.
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text, 0));
  fingerprint := encode(sha256(convert_to(jsonb_build_array(p_title, p_description, p_orientation)::text, 'UTF8')), 'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module <> 'M01' OR prior.action <> 'photobook.register' OR prior.request_hash <> fingerprint THEN
      RAISE EXCEPTION 'photobook command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  book_id := gen_random_uuid();
  page_id := gen_random_uuid();
  -- No grant is created: M10's resource registry therefore keeps this Book private.
  INSERT INTO m10.resources(id, module, kind, owner_id, access_mode)
    VALUES (book_id, 'M01', 'photobook', actor, 'standard');
  INSERT INTO m01.photobooks(id, owner_id, title, description, orientation)
    VALUES (book_id, actor, btrim(p_title), p_description, p_orientation);
  INSERT INTO m10.resources(id, module, kind, owner_id, access_mode)
    VALUES (page_id, 'M01', 'page', actor, 'standard');
  INSERT INTO m01.pages(id, book_id, owner_id, page_order, title)
    VALUES (page_id, book_id, actor, 1, 'Page 1');

  INSERT INTO app_internal.command_receipts(actor_id, command_id, module, action, request_hash, result_ref)
    VALUES (actor, p_command, 'M01', 'photobook.register', fingerprint, book_id);
  INSERT INTO app_internal.audit_events(event_id, actor_id, command_id, module, action, resource_id)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', 'photobook.register', book_id);
  INSERT INTO app_internal.outbox(event_id, actor_id, command_id, source_module, source_id, source_revision, event_type)
    VALUES (gen_random_uuid(), actor, p_command, 'M01', book_id, 1, 'photobook.registered');
  RETURN book_id;
END;
$function$;

CREATE FUNCTION app_internal.list_photobooks(p_session_hash text)
RETURNS TABLE(
  id uuid,
  title text,
  description text,
  orientation text,
  status text,
  created_at timestamptz,
  updated_at timestamptz,
  version bigint,
  opening_page_id uuid
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT b.id, b.title, b.description, b.orientation, b.status, b.created_at, b.updated_at, b.version,
         (SELECT p.id FROM m01.pages p WHERE p.book_id=b.id ORDER BY p.page_order, p.id LIMIT 1)
  FROM m01.photobooks b
  JOIN m10.resources r ON r.id=b.id
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
  WHERE caller.actor IS NOT NULL AND r.deleted_at IS NULL
    AND app_internal.can_read_resource(p_session_hash, b.id)
    -- Draft data is visible to the owner and current Editors only.
    AND (r.owner_id=caller.actor OR EXISTS (
      SELECT 1 FROM m10.resource_grants g
      WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
        AND g.role='editor' AND g.revoked_at IS NULL
    ))
  ORDER BY b.updated_at DESC, b.id DESC;
$function$;

CREATE FUNCTION app_internal.read_photobook(p_session_hash text, p_book_id uuid)
RETURNS TABLE(
  id uuid,
  title text,
  description text,
  orientation text,
  status text,
  created_at timestamptz,
  updated_at timestamptz,
  version bigint,
  pages jsonb
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT b.id, b.title, b.description, b.orientation, b.status, b.created_at, b.updated_at, b.version,
         coalesce((SELECT jsonb_agg(jsonb_build_object(
           'id', p.id, 'pageOrder', p.page_order, 'title', p.title,
           'content', p.content, 'version', p.version
         ) ORDER BY p.page_order, p.id)
           FROM m01.pages p WHERE p.book_id=b.id), '[]'::jsonb)
  FROM m01.photobooks b
  JOIN m10.resources r ON r.id=b.id
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
  WHERE b.id=p_book_id AND caller.actor IS NOT NULL AND r.deleted_at IS NULL
    AND app_internal.can_read_resource(p_session_hash, b.id)
    AND (r.owner_id=caller.actor OR EXISTS (
      SELECT 1 FROM m10.resource_grants g
      WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
        AND g.role='editor' AND g.revoked_at IS NULL
    ));
$function$;

REVOKE ALL ON FUNCTION app_internal.register_photobook(text,uuid,text,text,text),
  app_internal.list_photobooks(text), app_internal.read_photobook(text,uuid) FROM PUBLIC;
