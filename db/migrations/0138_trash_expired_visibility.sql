-- Expiry removes restore eligibility, not visibility of pending cleanup.
CREATE OR REPLACE FUNCTION app_internal.list_trashed_items(p_session_hash text)
RETURNS TABLE(id uuid, source_module text, source_type text, source_id uuid, title_key text, trashed_at timestamptz, expires_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT id, source_module, source_type, source_id, title_key, trashed_at, expires_at
  FROM m10.trashed_items
  WHERE owner_id = app_internal.session_actor(p_session_hash)
    AND state = 'trashed'
  ORDER BY trashed_at DESC;
$fn$;
REVOKE ALL ON FUNCTION app_internal.list_trashed_items(text) FROM PUBLIC;
