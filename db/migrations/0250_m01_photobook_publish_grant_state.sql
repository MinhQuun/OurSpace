CREATE FUNCTION app_internal.read_photobook_publish_grants(
  p_session_hash text,
  p_book_id uuid
)
RETURNS TABLE(book_version bigint, grants jsonb)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp
AS $function$
  SELECT b.version,
    coalesce(
      jsonb_agg(jsonb_build_object(
        'grantId',g.id,
        'granteeId',g.grantee_id,
        'granteeName',profile.display_name,
        'canPublish',g.can_publish
      ) ORDER BY profile.display_name NULLS LAST,g.id)
        FILTER (WHERE g.id IS NOT NULL),
      '[]'::jsonb
    )
  FROM m10.resources resource
  JOIN m01.photobooks b ON b.id=resource.id
  LEFT JOIN m10.resource_grants g ON g.resource_id=resource.id
    AND g.role='editor' AND g.revoked_at IS NULL
    AND EXISTS (
      SELECT 1 FROM m10.couple_spaces space
      JOIN m10.couple_memberships member ON member.space_id=space.id
      JOIN m10.accounts account ON account.id=member.account_id
      WHERE space.id=g.space_id AND space.state='active'
        AND member.account_id=g.grantee_id AND account.state='active'
    )
  LEFT JOIN m10.profiles profile ON profile.user_id=g.grantee_id
  WHERE resource.id=p_book_id AND resource.module='M01'
    AND resource.kind='photobook' AND resource.owner_id=app_internal.session_actor(p_session_hash)
    AND resource.deleted_at IS NULL AND resource.access_mode='standard'
    AND b.status NOT IN ('archived','trashed')
  GROUP BY b.version;
$function$;
REVOKE ALL ON FUNCTION app_internal.read_photobook_publish_grants(text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.read_photobook_publish_grants(text,uuid) TO ourspace_runtime;
