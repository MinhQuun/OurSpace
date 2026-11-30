CREATE FUNCTION app_internal.list_album_choices(p_session_hash text,p_after uuid DEFAULT NULL)
RETURNS TABLE(id uuid,title text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT a.id,a.title FROM m02.album a
  WHERE app_internal.session_actor(p_session_hash) IS NOT NULL
    AND app_internal.can_read_resource(p_session_hash,a.id)
    AND (p_after IS NULL OR a.id>p_after)
  ORDER BY a.id LIMIT 51;
$function$;
REVOKE ALL ON FUNCTION app_internal.list_album_choices(text,uuid) FROM PUBLIC;
