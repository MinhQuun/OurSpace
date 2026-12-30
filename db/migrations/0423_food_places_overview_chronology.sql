-- M03 FP-01 / REV-0112. Rank timed events by instant. An all-day event
-- begins at midnight in the viewer's calendar and remains eligible all day.
CREATE OR REPLACE FUNCTION food_places.overview(h text)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid:=app_internal.session_actor(h);
  viewer_zone text;
  result jsonb;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  viewer_zone:=app_internal.calendar_edit_recipient_timezone(actor);
  WITH upcoming AS (
    SELECT p,CASE WHEN e.is_all_day THEN e.start_date::timestamp AT TIME ZONE viewer_zone
                  ELSE e.start_at END AS begins_at
    FROM food_places.date_plans p
    JOIN couple_calendar.event_source_links l ON l.source_resource_id=p.id
      AND l.purpose='calendar' AND l.scope='event' AND l.state IN ('linked','pending_sync','conflict')
    JOIN couple_calendar.events e ON e.id=l.event_id
    WHERE p.status='scheduled' AND e.status IN ('tentative','confirmed')
      AND app_internal.can_read_resource(h,p.id) AND app_internal.can_read_resource(h,e.id)
      AND ((e.is_all_day AND e.start_date>=(now() AT TIME ZONE viewer_zone)::date) OR (NOT e.is_all_day AND e.start_at>=now()))
    ORDER BY begins_at,p.id LIMIT 5
  ), recent AS (
    SELECT v FROM food_places.visits v WHERE app_internal.can_read_resource(h,v.id)
    ORDER BY v.visited_on DESC,v.visited_time DESC NULLS LAST,v.id DESC LIMIT 5
  ), wishlist AS (
    SELECT DISTINCT ON (p.id) p.id,p.name,e.priority,e.added_at
    FROM food_places.collection_entries e JOIN food_places.collections c ON c.id=e.collection_id
    JOIN food_places.places p ON p.id=e.place_id
    WHERE c.is_wishlist AND NOT c.is_archived AND NOT p.is_archived
      AND app_internal.can_read_resource(h,c.id) AND app_internal.can_read_resource(h,p.id)
    ORDER BY p.id,e.priority DESC,e.added_at DESC
  ), shared AS (
    SELECT p.id,p.name FROM food_places.places p JOIN account_platform.resources r ON r.id=p.id
    WHERE NOT p.is_archived AND app_internal.can_read_resource(h,p.id)
      AND EXISTS(SELECT FROM account_platform.resource_grants g
        WHERE g.resource_id=p.id AND g.revoked_at IS NULL
          AND (r.owner_id=actor OR g.grantee_id=actor))
    ORDER BY lower(p.name),p.id LIMIT 5
  )
  SELECT jsonb_build_object(
    'upcoming',coalesce((SELECT jsonb_agg(food_places.plan_card(h,u.p) ORDER BY u.begins_at,(u.p).id)
      FROM upcoming u),'[]'),
    'recent',coalesce((SELECT jsonb_agg(food_places.visit_card(h,r.v)
      ORDER BY (r.v).visited_on DESC,(r.v).visited_time DESC NULLS LAST,(r.v).id DESC) FROM recent r),'[]'),
    'wishlist',coalesce((SELECT jsonb_agg(to_jsonb(w) ORDER BY priority DESC,added_at DESC,id)
      FROM (SELECT * FROM wishlist ORDER BY priority DESC,added_at DESC,id LIMIT 5) w),'[]'),
    'shared',coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY lower(name),id) FROM shared s),'[]')
  ) INTO result;
  RETURN result;
END $$;
REVOKE ALL ON FUNCTION food_places.overview(text) FROM PUBLIC;
