-- Add cursor pagination without modifying the checksum of migration 0200.
CREATE FUNCTION app_internal.list_diary_entries_page(
  p_session_hash text,
  p_before_event_date date,
  p_before_id uuid,
  p_page_size integer
)
RETURNS TABLE(id uuid,event_date date,title text,body text,status text,published_at timestamptz,
  created_at timestamptz,updated_at timestamptz,version bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid;
BEGIN
  IF p_page_size IS NULL OR p_page_size<1 OR p_page_size>100
    OR ((p_before_event_date IS NULL)<>(p_before_id IS NULL)) THEN
    RAISE EXCEPTION 'invalid Diary page cursor' USING ERRCODE='22023';
  END IF;
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN RETURN; END IF;
  RETURN QUERY
    SELECT e.id,e.event_date,e.title,e.body,e.status,e.published_at,e.created_at,e.updated_at,e.version
    FROM m01.diary_entries e JOIN m10.resources r ON r.id=e.id
    WHERE r.owner_id=actor AND r.module='M01' AND r.kind='diary_entry'
      AND r.deleted_at IS NULL
      AND (p_before_id IS NULL OR (e.event_date,e.id)<(p_before_event_date,p_before_id))
    ORDER BY e.event_date DESC,e.id DESC
    LIMIT p_page_size+1;
END
$function$;
REVOKE ALL ON FUNCTION app_internal.list_diary_entries_page(text,date,uuid,integer) FROM PUBLIC;
DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.list_diary_entries_page(text,date,uuid,integer)
      TO ourspace_runtime;
  END IF;
END;
$runtime$;
