-- Allow M02 usage links to resolve private M01 Diary entries through their live owner ACL.
CREATE OR REPLACE FUNCTION app_internal.can_read_media_usage_consumer(
  p_session_hash text,
  p_consumer_module text,
  p_consumer_resource_id uuid
)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT CASE
    WHEN p_consumer_module='M01' THEN
      EXISTS (
        SELECT 1
        FROM m01.diary_entries e
        JOIN m10.resources r ON r.id=e.id
        WHERE e.id=p_consumer_resource_id
          AND r.module='M01' AND r.kind='diary_entry' AND r.deleted_at IS NULL
          AND e.owner_id=app_internal.session_actor(p_session_hash)
          AND r.owner_id=e.owner_id
      ) OR EXISTS (
        SELECT 1
        FROM m01.pages p
        WHERE p.id=p_consumer_resource_id
          AND app_internal.can_read_photobook_page(p_session_hash,p.book_id,p.id)
      )
    ELSE app_internal.can_read_resource(p_session_hash,p_consumer_resource_id)
  END
$function$;

CREATE OR REPLACE FUNCTION app_internal.can_write_media_usage_consumer(
  p_session_hash text,
  p_consumer_module text,
  p_consumer_resource_id uuid
)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT CASE
    WHEN p_consumer_module='M01' THEN
      EXISTS (
        SELECT 1
        FROM m01.diary_entries e
        JOIN m10.resources r ON r.id=e.id
        WHERE e.id=p_consumer_resource_id
          AND r.module='M01' AND r.kind='diary_entry' AND r.deleted_at IS NULL
          AND e.owner_id=app_internal.session_actor(p_session_hash)
          AND r.owner_id=e.owner_id
      ) OR EXISTS (
        SELECT 1
        FROM m01.pages p
        JOIN m01.photobooks b ON b.id=p.book_id
        JOIN m10.resources r ON r.id=b.id
        CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
        WHERE p.id=p_consumer_resource_id
          AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)
          AND (
            r.owner_id=caller.actor
            OR EXISTS (
              SELECT 1 FROM m10.resource_grants g
              JOIN m10.couple_spaces s ON s.id=g.space_id
              WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
                AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
            )
            OR (p.access_mode='private' AND EXISTS (
              SELECT 1 FROM m10.resource_grants g
              JOIN m10.couple_spaces s ON s.id=g.space_id
              WHERE g.resource_id=p.id AND g.grantee_id=caller.actor
                AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
            ))
          )
      )
    ELSE EXISTS (
      SELECT 1 FROM m10.resources r
      CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
      WHERE r.id=p_consumer_resource_id AND r.module=p_consumer_module
        AND r.deleted_at IS NULL AND r.access_mode='standard'
        AND app_internal.can_read_resource(p_session_hash,r.id)
        AND (
          r.owner_id=caller.actor
          OR EXISTS (
            SELECT 1 FROM m10.resource_grants g
            JOIN m10.couple_spaces s ON s.id=g.space_id
            WHERE g.resource_id=r.id AND g.grantee_id=caller.actor
              AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
          )
        )
    )
  END
$function$;

CREATE FUNCTION app_internal.read_diary_media_usage_links(
  p_session_hash text,
  p_entry_id uuid
)
RETURNS TABLE(
  id uuid,
  media_id uuid,
  variant_id uuid,
  media_title text,
  mime_type text,
  byte_size bigint,
  created_at timestamptz
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT u.id,u.media_id,u.variant_id,m.title,m.mime_type,coalesce(original.byte_size,0)::bigint,u.created_at
  FROM m02.media_usage_links u
  JOIN m02.media m ON m.id=u.media_id
  JOIN m10.resources source_resource ON source_resource.id=m.id
  JOIN m10.resources diary_resource ON diary_resource.id=u.consumer_resource_id
  LEFT JOIN m02.media_variants v ON v.id=u.variant_id AND v.media_id=u.media_id
  LEFT JOIN LATERAL (
    SELECT b.byte_size FROM app_internal.binary_objects b
    WHERE b.resource_id=m.id AND b.purpose='original'
    ORDER BY b.created_at LIMIT 1
  ) original ON true
  WHERE u.consumer_module='M01' AND u.consumer_resource_id=p_entry_id
    AND u.placement_id=p_entry_id AND u.usage_type='diary_entry' AND u.revoked_at IS NULL
    AND source_resource.module='M02' AND source_resource.kind='media'
    AND source_resource.deleted_at IS NULL AND source_resource.access_mode='standard'
    AND diary_resource.deleted_at IS NULL
    AND (u.variant_id IS NULL OR v.state='ready')
    AND app_internal.can_read_resource(p_session_hash,u.media_id)
    AND app_internal.can_read_media_usage_consumer(p_session_hash,u.consumer_module,u.consumer_resource_id)
  ORDER BY u.created_at,u.id
$function$;

REVOKE ALL ON FUNCTION app_internal.can_read_media_usage_consumer(text,text,uuid),
  app_internal.can_write_media_usage_consumer(text,text,uuid),
  app_internal.read_diary_media_usage_links(text,uuid) FROM PUBLIC;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.read_diary_media_usage_links(text,uuid) TO ourspace_runtime;
  END IF;
END;
$runtime$;
