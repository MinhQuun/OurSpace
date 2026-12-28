-- Show management status without altering the sealed snapshot or recipient view.
CREATE OR REPLACE FUNCTION app_internal.list_my_capsules(p_session text)
RETURNS TABLE(id uuid,title text,state text,reveal_mode text,unlock_at timestamptz,timezone text,
  sealed_at timestamptz,version bigint,anniversary_id uuid,recipient_count bigint,item_count bigint,
  created_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT c.id,c.title,CASE WHEN c.cancelled_at IS NOT NULL THEN 'cancelled'
    WHEN c.revoked_at IS NOT NULL THEN 'revoked' ELSE c.state END,c.reveal_mode,c.unlock_at,c.timezone,c.sealed_at,c.version,
    CASE WHEN app_internal.can_read_resource(p_session,c.anniversary_id) THEN c.anniversary_id END,
    (SELECT count(*) FROM special_moments.time_capsule_recipients r WHERE r.capsule_id=c.id),
    (SELECT count(*) FROM special_moments.time_capsule_items i WHERE i.capsule_id=c.id),
    c.created_at
  FROM special_moments.time_capsules c
  JOIN account_platform.resources r ON r.id=c.id AND r.deleted_at IS NULL
  JOIN account_platform.couple_spaces s ON s.id=c.space_id AND s.state='active'
  WHERE c.owner_id=app_internal.session_actor(p_session) OR
    (c.state IN ('draft','ready') AND EXISTS (SELECT FROM special_moments.time_capsule_collaborators tc
      WHERE tc.capsule_id=c.id AND tc.collaborator_id=app_internal.session_actor(p_session)))
  ORDER BY c.created_at DESC,c.id DESC
$$;
