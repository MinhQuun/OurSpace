-- Editability is advisory; update commands recheck under locks.
CREATE FUNCTION app_internal.read_album_detail(p_session_hash text,p_album uuid)
RETURNS TABLE(id uuid,title text,description text,version text,can_edit boolean,is_shared boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
 WITH caller AS (SELECT app_internal.session_actor(p_session_hash) AS actor)
 SELECT a.id,a.title,a.description,a.version::text,
  ((context.space_id IS NULL AND r.owner_id=c.actor AND NOT EXISTS(
    SELECT 1 FROM m10.resource_grants g WHERE g.resource_id=a.id AND g.revoked_at IS NULL))
   OR (context.space_id IS NOT NULL AND EXISTS(
    SELECT 1 FROM m10.couple_spaces s
    JOIN m10.couple_memberships own ON own.space_id=s.id AND own.account_id=r.owner_id
    JOIN m10.couple_memberships member ON member.space_id=s.id AND member.account_id=c.actor
    WHERE s.id=context.space_id AND s.state='active'))),
  EXISTS(SELECT 1 FROM m10.resource_grants g WHERE g.resource_id=a.id AND g.revoked_at IS NULL)
 FROM m02.album a JOIN m10.resources r ON r.id=a.id CROSS JOIN caller c
 LEFT JOIN LATERAL (
  SELECT g.space_id FROM m10.resource_grants g
  WHERE g.resource_id=a.id AND g.revoked_at IS NULL
   AND (r.owner_id=c.actor OR (g.grantee_id=c.actor AND g.role='editor'))
  ORDER BY g.space_id LIMIT 1
 ) context ON true
 WHERE a.id=p_album AND c.actor IS NOT NULL AND r.module='M02' AND r.kind='album'
  AND r.deleted_at IS NULL AND r.access_mode='standard'
  AND app_internal.can_read_resource(p_session_hash,a.id);
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_album_detail(text,uuid) FROM PUBLIC;
