-- Include only metadata visible to the actor whose currently authorized media
-- is being exported. Album titles are included only while the actor still has
-- active read access to that album.
DROP FUNCTION app_internal.resolve_media_export_source(uuid,uuid,uuid);

CREATE FUNCTION app_internal.resolve_media_export_source(p_job uuid,p_lease uuid,p_media uuid)
RETURNS TABLE(binary_id uuid,bucket text,object_key uuid,byte_size bigint,sha256 text,
              original_name text,mime_type text,title text,album_title text,
              memory_date text,tags jsonb)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT b.id,b.bucket,b.object_key,b.byte_size,b.sha256,m.original_name,m.mime_type,m.title,
    CASE WHEN j.scope='album' AND EXISTS (
      SELECT 1 FROM m10.resources ar
      WHERE ar.id=j.album_id AND ar.module='M02' AND ar.kind='album'
        AND ar.deleted_at IS NULL AND ar.access_mode='standard'
        AND (ar.owner_id=j.actor_id OR EXISTS (
          SELECT 1 FROM m10.resource_grants ag
          JOIN m10.couple_spaces s ON s.id=ag.space_id
          LEFT JOIN m10.space_disconnects d ON d.space_id=s.id
          WHERE ag.resource_id=ar.id AND ag.grantee_id=j.actor_id AND ag.revoked_at IS NULL
            AND ag.role IN ('viewer','commenter','editor')
            AND (s.state='active' OR (s.state IN ('disconnecting','frozen')
              AND d.processing_until>statement_timestamp()))
        ))
    ) THEN (SELECT a.title FROM m02.album a WHERE a.id=j.album_id) END,
    CASE WHEN m.memory_date IS NULL THEN NULL ELSE to_char(m.memory_date,'YYYY-MM-DD') END,
    coalesce((
      SELECT jsonb_agg(jsonb_build_object('id',t.id,'value',t.value)
        ORDER BY t.value COLLATE "C",t.id)
      FROM m02.media_tags mt JOIN m02.tags t ON t.id=mt.tag_id
      WHERE mt.media_id=m.id
    ),'[]'::jsonb)
  FROM m02.media_export_jobs j
  JOIN m02.media m ON m.id=p_media
  LEFT JOIN m02.media_copy_sources copy ON copy.copy_id=m.id
  JOIN app_internal.binary_objects b ON b.purpose='original'
    AND ((b.resource_id=m.id) OR (b.id=copy.binary_id))
  WHERE j.id=p_job AND j.status='processing' AND j.lease_token=p_lease
    AND j.lease_expires_at>clock_timestamp() AND p_media=ANY(j.media_ids)
    AND app_internal.media_actor_can_export(j.actor_id,p_media)
  ORDER BY b.created_at DESC,b.id DESC
  LIMIT 1;
$fn$;
REVOKE ALL ON FUNCTION app_internal.resolve_media_export_source(uuid,uuid,uuid) FROM PUBLIC;

-- Preserve an already provisioned runtime role's worker access across function
-- replacement. Fresh installations receive the same grant from provision_runtime.py.
DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.resolve_media_export_source(uuid,uuid,uuid)
      TO ourspace_runtime;
  END IF;
END;
$grant$;
