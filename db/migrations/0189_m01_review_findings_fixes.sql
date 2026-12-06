-- Preserve Published snapshots across Draft Page recovery and close review gaps.

ALTER TABLE m01.page_recoveries
  ADD COLUMN recovery_id uuid NOT NULL DEFAULT gen_random_uuid();
ALTER TABLE m01.page_recoveries DROP CONSTRAINT IF EXISTS page_recoveries_pkey;
ALTER TABLE m01.page_recoveries ADD CONSTRAINT page_recoveries_pkey PRIMARY KEY (recovery_id);
CREATE UNIQUE INDEX page_recoveries_one_active_page_idx
  ON m01.page_recoveries(page_id) WHERE restored_at IS NULL;

CREATE OR REPLACE FUNCTION app_internal.can_read_published_photobook_page(
  p_session_hash text,p_book_id uuid,p_page_id uuid
)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT EXISTS (
    SELECT 1 FROM m01.pages p
    JOIN m01.photobooks b ON b.id=p.book_id
    JOIN m10.resources book_resource ON book_resource.id=b.id AND book_resource.deleted_at IS NULL
    JOIN m10.resources page_resource ON page_resource.id=p.id
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
    WHERE p.id=p_page_id AND p.book_id=p_book_id AND caller.actor IS NOT NULL
      AND app_internal.can_read_resource(p_session_hash,p_book_id)
      AND (
        p.access_mode='inherited'
        OR EXISTS (
          SELECT 1 FROM m10.resource_grants g
          JOIN m10.couple_spaces s ON s.id=g.space_id
          JOIN m10.accounts a ON a.id=g.grantee_id
          WHERE g.resource_id=p.id AND g.grantee_id=caller.actor
            AND g.revoked_at IS NULL AND s.state='active' AND a.state='active'
        )
      )
  );
$function$;
REVOKE ALL ON FUNCTION app_internal.can_read_published_photobook_page(text,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.can_read_published_photobook_page(text,uuid,uuid) TO ourspace_runtime;

DO $migration$
DECLARE
  definition text;
  original text;
BEGIN
  definition := pg_get_functiondef('app_internal.read_photobook(text,uuid)'::regprocedure);
  original := $old$
      FROM jsonb_array_elements(publication.pages) WITH ORDINALITY AS item(page,ordinal)
      JOIN m01.pages p ON p.id=(item.page->>'id')::uuid
      WHERE p.book_id=b.id AND app_internal.can_read_photobook_page$old$;
  IF position(original IN definition)=0 THEN
    RAISE EXCEPTION 'Could not locate Published Page predicate in read_photobook';
  END IF;
  definition := replace(definition, original,
    $new$
      FROM jsonb_array_elements(publication.pages) WITH ORDINALITY AS item(page,ordinal)
      JOIN m01.pages p ON p.id=(item.page->>'id')::uuid
      WHERE p.book_id=b.id AND app_internal.can_read_published_photobook_page$new$);
  EXECUTE definition;
END;
$migration$;

DO $migration$
DECLARE
  definition text;
  revised text;
BEGIN
  definition := pg_get_functiondef(
    'app_internal.restore_photobook_page(text,uuid,uuid,uuid,bigint,bigint,boolean)'::regprocedure
  );
  revised := replace(definition,
    'UPDATE m01.page_recoveries SET restored_at=clock_timestamp(),restored_by=actor WHERE page_id=p_page_id;',
    'UPDATE m01.page_recoveries SET restored_at=clock_timestamp(),restored_by=actor WHERE page_id=p_page_id AND restored_at IS NULL;'
  );
  IF revised=definition THEN
    RAISE EXCEPTION 'Could not locate active Page recovery update';
  END IF;
  EXECUTE revised;
END;
$migration$;

CREATE OR REPLACE FUNCTION app_internal.enforce_active_photobook_publish_space()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  IF TG_OP='UPDATE' AND NEW.can_publish IS DISTINCT FROM OLD.can_publish
    AND EXISTS (
      SELECT 1 FROM m10.resources r
      WHERE r.id=NEW.resource_id AND r.module='M01' AND r.kind='photobook'
    )
    AND NOT EXISTS (
      SELECT 1 FROM m10.couple_memberships m
      JOIN m10.couple_spaces s ON s.id=m.space_id
      JOIN m10.accounts a ON a.id=m.account_id
      WHERE m.space_id=NEW.space_id AND m.account_id=NEW.grantee_id
        AND m.space_state='active' AND s.state='active' AND a.state='active'
    ) THEN
    RAISE EXCEPTION 'active Couple Space required for publish grant changes' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.enforce_active_photobook_publish_space() FROM PUBLIC;
DROP TRIGGER IF EXISTS enforce_active_photobook_publish_space ON m10.resource_grants;
CREATE TRIGGER enforce_active_photobook_publish_space
  BEFORE UPDATE OF can_publish ON m10.resource_grants
  FOR EACH ROW EXECUTE FUNCTION app_internal.enforce_active_photobook_publish_space();

CREATE OR REPLACE FUNCTION app_internal.enforce_active_photobook_publication_space()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM m10.resources r
    WHERE r.id=NEW.book_id AND r.owner_id=NEW.published_by
  ) AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g
    JOIN m10.couple_memberships m ON m.space_id=g.space_id AND m.account_id=g.grantee_id
    JOIN m10.couple_spaces s ON s.id=m.space_id
    JOIN m10.accounts a ON a.id=m.account_id
    WHERE g.resource_id=NEW.book_id AND g.grantee_id=NEW.published_by
      AND g.role='editor' AND g.can_publish AND g.revoked_at IS NULL
      AND m.space_state='active' AND s.state='active' AND a.state='active'
  ) THEN
    RAISE EXCEPTION 'active Editor publish permission required' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.enforce_active_photobook_publication_space() FROM PUBLIC;
DROP TRIGGER IF EXISTS enforce_active_photobook_publication_space ON m01.photobook_publications;
CREATE TRIGGER enforce_active_photobook_publication_space
  BEFORE INSERT ON m01.photobook_publications
  FOR EACH ROW EXECUTE FUNCTION app_internal.enforce_active_photobook_publication_space();

DO $migration$
DECLARE
  definition text;
  revised text;
BEGIN
  definition := pg_get_functiondef(
    'app_internal.reorder_photobook_pages(text,uuid,uuid,bigint,jsonb)'::regprocedure
  );
  revised := regexp_replace(definition,
    '\s+OR\s+jsonb_array_length\(p_pages\)\s*>\s*1000', '', 'g'
  );
  IF revised=definition THEN
    -- The cap may already have been removed; fail only if a known cap remains unmatched.
    IF definition ~ 'jsonb_array_length\s*\(\s*p_pages\s*\)\s*>\s*1000' THEN
      RAISE EXCEPTION 'Could not remove the existing 1000 Page reorder limit';
    END IF;
  ELSE
    EXECUTE revised;
  END IF;
END;
$migration$;
