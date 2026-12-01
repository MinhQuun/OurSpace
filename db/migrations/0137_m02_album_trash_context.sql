CREATE FUNCTION app_internal.album_can_trash(p_session_hash text,p_album uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
 SELECT EXISTS(SELECT 1 FROM app_internal.read_album_detail(p_session_hash,p_album) d
 JOIN m10.resources r ON r.id=d.id WHERE d.can_edit
 AND r.owner_id=app_internal.session_actor(p_session_hash));
$fn$;
REVOKE ALL ON FUNCTION app_internal.album_can_trash(text,uuid) FROM PUBLIC;
