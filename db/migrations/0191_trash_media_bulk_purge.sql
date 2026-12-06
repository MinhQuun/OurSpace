-- Keep blocked M02 media in Trash while allowing unrelated expired items to purge.
CREATE OR REPLACE FUNCTION app_internal.purge_expired_trashed_items(p_session_hash text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE actor uuid; updated bigint;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN RETURN 0; END IF;
  WITH up AS (
    UPDATE m10.trashed_items SET state='purged'
    WHERE owner_id=actor AND state='trashed' AND expires_at<=now()
      AND NOT (source_module='M02' AND source_type='media')
    RETURNING id
  )
  SELECT count(*) INTO updated FROM up;
  RETURN updated;
END;
$fn$;
