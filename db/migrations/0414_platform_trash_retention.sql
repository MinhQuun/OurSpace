-- M10 D32. The common boundary is necessary but never sufficient.
-- Domain triggers still own dependencies, approval, deletion and restoration.
ALTER TABLE account_platform.trashed_items
  ALTER COLUMN expires_at SET DEFAULT now() + interval '720 hours';

CREATE FUNCTION app_internal.trip_trash_manifest_valid(p_item_id uuid, p_trip_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT EXISTS (
    SELECT 1 FROM travel_planner.trash_contents c
    WHERE c.item_id = p_item_id AND p_trip_id = ANY(c.active_ids)
      AND EXISTS (SELECT 1 FROM travel_planner.trips t WHERE t.id = p_trip_id)
      AND NOT EXISTS (
        SELECT 1 FROM unnest(c.active_ids) AS child(id)
        WHERE child.id IS NULL OR (child.id <> p_trip_id
          AND NOT EXISTS (SELECT 1 FROM travel_planner.activities a WHERE a.id = child.id AND a.trip_id = p_trip_id)
          AND NOT EXISTS (SELECT 1 FROM travel_planner.services s WHERE s.id = child.id AND s.trip_id = p_trip_id))
      )
  );
$$;
REVOKE ALL ON FUNCTION app_internal.trip_trash_manifest_valid(uuid,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.trash_item_purgeable(
  p_item_id uuid,
  p_source_module text,
  p_source_type text,
  p_source_id uuid,
  p_trashed_at timestamptz,
  p_expires_at timestamptz,
  p_checked_at timestamptz
)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT greatest(p_expires_at, p_trashed_at + interval '720 hours') <= p_checked_at
    AND NOT (p_source_module = 'M02' AND p_source_type = 'media')
    AND NOT (p_source_module = 'M01' AND p_source_type = 'photobook' AND EXISTS (
      SELECT 1 FROM app_internal.binary_objects o
      WHERE o.resource_id = p_source_id OR o.resource_id IN (
        SELECT p.id FROM photobooks.pages p WHERE p.book_id = p_source_id
      )
    ))
    AND NOT (p_source_module = 'M04' AND p_source_type = 'trip'
      AND NOT app_internal.trip_trash_manifest_valid(p_item_id, p_source_id));
$$;
REVOKE ALL ON FUNCTION app_internal.trash_item_purgeable(uuid,text,text,uuid,timestamptz,timestamptz,timestamptz) FROM PUBLIC;

CREATE FUNCTION app_internal.guard_trash_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE checked_at timestamptz := clock_timestamp();
BEGIN
  IF OLD.state <> 'trashed' OR NEW.state NOT IN ('restored','purged') THEN
    RAISE EXCEPTION 'invalid trash transition' USING ERRCODE='23505';
  END IF;
  IF OLD.source_module = 'M09' THEN
    checked_at := app_internal.m09_now();
  END IF;
  IF (NEW.state = 'purged' AND checked_at < greatest(OLD.expires_at, OLD.trashed_at + interval '720 hours'))
    OR (NEW.state = 'restored' AND checked_at >= OLD.expires_at) THEN
    RAISE EXCEPTION 'trash transition unavailable' USING ERRCODE='23505';
  END IF;

  -- A missing or mismatched child manifest must not produce a receipt or
  -- let the Trip trigger restore unrelated resources from a damaged snapshot.
  IF OLD.source_module = 'M04' AND OLD.source_type = 'trip' THEN
    PERFORM 1 FROM travel_planner.trash_contents c
      WHERE c.item_id = OLD.id FOR UPDATE OF c;
    IF NOT FOUND OR NOT app_internal.trip_trash_manifest_valid(OLD.id, OLD.source_id) THEN
      RAISE EXCEPTION 'trip recovery unavailable' USING ERRCODE='23505';
    END IF;
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION app_internal.guard_trash_transition() FROM PUBLIC;

CREATE TRIGGER account_trash_retention
  BEFORE UPDATE OF state ON account_platform.trashed_items
  FOR EACH ROW WHEN (NEW.state IS DISTINCT FROM OLD.state)
  EXECUTE FUNCTION app_internal.guard_trash_transition();

-- Owners need the expired reference for explicit album and trip cleanup.
-- Keep the existing visibility rules for the other domains.
CREATE OR REPLACE FUNCTION app_internal.list_trashed_items(p_session_hash text)
RETURNS TABLE(
  id uuid, source_module text, source_type text, source_id uuid, title_key text,
  trashed_at timestamptz, expires_at timestamptz
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT t.id,t.source_module,t.source_type,t.source_id,t.title_key,t.trashed_at,t.expires_at
    FROM account_platform.trashed_items t
    WHERE t.owner_id=app_internal.session_actor(p_session_hash) AND t.state='trashed'
      AND (t.expires_at > CASE WHEN t.source_module='M09' THEN app_internal.m09_now() ELSE clock_timestamp() END
        OR (t.source_module,t.source_type) IN (('M01','photobook'),('M02','album'),('M04','trip')))
    ORDER BY t.trashed_at DESC,t.id;
$$;

-- Single authoritative per-row clock and purge eligibility projection for ST-21.
-- Uses app_internal.m09_now() for M09 rows and clock_timestamp() once per row otherwise.
CREATE FUNCTION app_internal.list_trashed_items_with_status(p_session_hash text)
RETURNS TABLE(
  id uuid, source_module text, source_type text, source_id uuid, title_key text,
  trashed_at timestamptz, expires_at timestamptz, is_expired boolean, is_purgeable boolean
)
LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT t.id, t.source_module, t.source_type, t.source_id, t.title_key, t.trashed_at, t.expires_at,
    (t.expires_at <= c.checked_at) AS is_expired,
    app_internal.trash_item_purgeable(
      t.id, t.source_module, t.source_type, t.source_id, t.trashed_at, t.expires_at, c.checked_at
    ) AS is_purgeable
  FROM account_platform.trashed_items t
  CROSS JOIN LATERAL (
    SELECT CASE WHEN t.source_module = 'M09' THEN app_internal.m09_now() ELSE clock_timestamp() END AS checked_at
  ) c
  WHERE t.owner_id = app_internal.session_actor(p_session_hash)
    AND t.state = 'trashed'
    AND (t.expires_at > c.checked_at
      OR (t.source_module, t.source_type) IN (('M01','photobook'),('M02','album'),('M04','trip')))
  ORDER BY t.trashed_at DESC, t.id;
$$;
REVOKE ALL ON FUNCTION app_internal.list_trashed_items_with_status(text) FROM PUBLIC;

-- Batch cleanup shares the exact same predicate as list_trashed_items_with_status.
CREATE OR REPLACE FUNCTION app_internal.purge_expired_trashed_items(p_session_hash text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid;
  updated bigint;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN RETURN 0; END IF;
  WITH purged AS (
    UPDATE account_platform.trashed_items t SET state = 'purged'
      WHERE t.owner_id = actor
        AND t.state = 'trashed'
        AND app_internal.trash_item_purgeable(
          t.id, t.source_module, t.source_type, t.source_id, t.trashed_at, t.expires_at,
          CASE WHEN t.source_module = 'M09' THEN app_internal.m09_now() ELSE clock_timestamp() END
        )
      RETURNING t.id
  )
  SELECT count(*) INTO updated FROM purged;
  RETURN updated;
END $$;
REVOKE ALL ON FUNCTION app_internal.purge_expired_trashed_items(text) FROM PUBLIC;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.list_trashed_items_with_status(text) TO ourspace_runtime;
  END IF;
END
$runtime$;
