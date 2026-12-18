CREATE FUNCTION app_internal.read_photobook_permission_history(
  p_session_hash text,
  p_book_id uuid,
  p_limit integer,
  p_offset integer
)
RETURNS TABLE(total_count bigint, entries jsonb)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp
AS $function$
DECLARE
  actor uuid;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_book_id IS NULL OR p_limit IS NULL OR p_offset IS NULL
    OR p_limit<1 OR p_limit>100 OR p_offset<0 THEN
    RAISE EXCEPTION 'invalid photobook permission history request' USING ERRCODE='22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM account_platform.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.owner_id=actor AND r.deleted_at IS NULL
  ) THEN
    RAISE EXCEPTION 'photobook permission history denied' USING ERRCODE='42501';
  END IF;

  RETURN QUERY
  WITH history AS (
    SELECT a.event_id,
      a.action,
      a.actor_id,
      a.recorded_at,
      CASE WHEN a.action='photobook.page.access' THEN p.book_id ELSE p_book_id END AS book_id,
      CASE WHEN a.action='photobook.page.access' THEN a.resource_id ELSE NULL::uuid END AS page_id,
      CASE WHEN a.action IN ('permission.grant','permission.revoke')
        THEN g.grantee_id ELSE NULL::uuid END AS grantee_id,
      CASE WHEN a.action IN ('permission.grant','permission.revoke')
        THEN profile.display_name ELSE NULL::text END AS grantee_name,
      CASE WHEN a.action IN ('permission.grant','permission.revoke')
        THEN g.role ELSE NULL::text END AS grantee_role,
      CASE WHEN a.action='photobook.page.access' THEN p.page_order ELSE NULL::integer END AS page_order
    FROM app_internal.audit_events a
    LEFT JOIN app_internal.command_receipts receipt
      ON receipt.actor_id=a.actor_id AND receipt.command_id=a.command_id
    LEFT JOIN account_platform.resource_grants g ON g.id=receipt.result_ref
    LEFT JOIN account_platform.profiles profile ON profile.user_id=g.grantee_id
    LEFT JOIN photobooks.pages p ON p.id=a.resource_id
      AND a.module='M01' AND a.action='photobook.page.access'
    WHERE
      (a.module='M01' AND a.action IN (
        'photobook.publish_grant','photobook.publish_revoke','photobook.page.access'
      ) AND (
        a.resource_id=p_book_id OR p.book_id=p_book_id
      ))
      OR (a.module='M10' AND a.action IN ('permission.grant','permission.revoke')
        AND a.resource_id=p_book_id)
  ),
  page_data AS (
    SELECT * FROM history
    ORDER BY recorded_at DESC,event_id DESC
    LIMIT p_limit OFFSET p_offset
  )
  SELECT (SELECT count(*) FROM history)::bigint,
    coalesce((SELECT jsonb_agg(jsonb_build_object(
      'eventId',event_id,
      'action',action,
      'actorId',actor_id,
      'bookId',book_id,
      'pageId',page_id,
      'pageOrder',page_order,
      'granteeId',grantee_id,
      'granteeName',grantee_name,
      'granteeRole',grantee_role,
      'recordedAt',recorded_at
    ) ORDER BY recorded_at DESC,event_id DESC) FROM page_data),'[]'::jsonb);
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.read_photobook_permission_history(text,uuid,integer,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.read_photobook_permission_history(text,uuid,integer,integer)
  TO ourspace_runtime;
