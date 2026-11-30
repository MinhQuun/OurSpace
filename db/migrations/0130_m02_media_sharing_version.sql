-- Advisory owner-only version for sharing decisions; commands recheck under locks.
CREATE FUNCTION app_internal.media_sharing_version(p_session_hash text,p_media uuid)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
 SELECT r.version::text FROM m10.resources r JOIN m02.media m ON m.id=r.id
 WHERE r.id=p_media AND r.module='M02' AND r.kind='media'
  AND r.owner_id=app_internal.session_actor(p_session_hash)
  AND app_internal.can_read_resource(p_session_hash,r.id);
$fn$;
REVOKE ALL ON FUNCTION app_internal.media_sharing_version(text,uuid) FROM PUBLIC;
