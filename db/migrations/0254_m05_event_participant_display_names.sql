-- M05 participant labels disclose profile names only through the M10 field ACL.
CREATE OR REPLACE FUNCTION app_internal.read_calendar_event_detail(
  p_session_hash text,p_event uuid
)
RETURNS TABLE(
  id uuid,title text,category text,description text,status text,is_all_day boolean,
  start_date date,end_date date,time_zone text,start_local timestamp without time zone,
  start_at timestamptz,start_offset_minutes smallint,end_local timestamp without time zone,
  end_at timestamptz,end_offset_minutes smallint,created_at timestamptz,
  updated_at timestamptz,version bigint,attendees jsonb,is_owner boolean,invitation_options jsonb
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT e.id,e.title,e.category,e.description,e.status,e.is_all_day,e.start_date,e.end_date,
    e.time_zone,e.start_local,e.start_at,e.start_offset_minutes,e.end_local,e.end_at,
    e.end_offset_minutes,e.created_at,e.updated_at,e.version,
    (SELECT coalesce(jsonb_agg(jsonb_build_object(
      'participant_id',p.participant_id,
      'display_name',CASE WHEN p.participant_id=app_internal.session_actor(p_session_hash) THEN (
        SELECT own_profile.display_name FROM m10.profiles own_profile
        JOIN m10.accounts own_account ON own_account.id=own_profile.user_id AND own_account.state='active'
        WHERE own_profile.user_id=p.participant_id
      ) ELSE (
        SELECT app_internal.read_partner_profile(p_session_hash,viewer_membership.space_id)->>'display_name'
        FROM m10.couple_memberships viewer_membership
        JOIN m10.couple_memberships participant_membership
          ON participant_membership.space_id=viewer_membership.space_id
        JOIN m10.couple_spaces shared_space
          ON shared_space.id=viewer_membership.space_id AND shared_space.state='active'
        WHERE viewer_membership.account_id=app_internal.session_actor(p_session_hash)
          AND participant_membership.account_id=p.participant_id
        LIMIT 1
      ) END,
      'response',coalesce(a.response,'no_response'),
      'responded_at',a.responded_at,
      'is_self',p.participant_id=app_internal.session_actor(p_session_hash),
      'is_owner',p.participant_id=e.owner_id
    ) ORDER BY (p.participant_id=e.owner_id) DESC,p.participant_id),'[]'::jsonb)
      FROM (
        SELECT invited.participant_id
        FROM m05.event_attendance invited
        LEFT JOIN m10.resource_grants g ON g.id=invited.grant_id
        LEFT JOIN m10.couple_spaces s ON s.id=g.space_id
        LEFT JOIN m10.space_disconnects d ON d.space_id=s.id
        WHERE invited.event_id=e.id AND (invited.participant_id=e.owner_id OR (
          g.resource_id=e.id AND g.grantee_id=invited.participant_id AND g.revoked_at IS NULL
          AND g.role IN ('viewer','commenter','editor')
          AND (s.state='active' OR (s.state IN ('disconnecting','frozen')
            AND d.processing_until>statement_timestamp()))))
      ) p
      LEFT JOIN m05.event_attendance a
        ON a.event_id=e.id AND a.participant_id=p.participant_id
    ) AS attendees,
    e.owner_id=app_internal.session_actor(p_session_hash) AS is_owner,
    CASE WHEN e.owner_id=app_internal.session_actor(p_session_hash) THEN (
      SELECT coalesce(jsonb_agg(jsonb_build_object('participant_id',candidate.id,
        'is_self',candidate.id=e.owner_id) ORDER BY candidate.id),'[]'::jsonb)
      FROM (
        SELECT e.owner_id AS id
        UNION
        SELECT g.grantee_id FROM m10.resource_grants g
          JOIN m10.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=e.id AND g.revoked_at IS NULL AND s.state='active'
            AND g.role IN ('viewer','commenter','editor')
      ) candidate
    ) ELSE '[]'::jsonb END AS invitation_options
  FROM m05.events e JOIN m10.resources r ON r.id=e.id
  WHERE e.id=p_event AND r.module='M05' AND r.kind='event'
    AND app_internal.can_read_resource(p_session_hash,e.id)
$function$;
