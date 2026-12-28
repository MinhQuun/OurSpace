-- The creator may organize their own gifts. These references are never
-- included in a recipient's Reveal and cannot grant access or open content.
ALTER TABLE special_moments.story_links DROP CONSTRAINT story_links_kind_check,
  ADD CONSTRAINT story_links_kind_check CHECK(kind IN ('diary','photobook','media','place','visit',
    'trip','activity','goal','achievement','task','expense','moment','letter','capsule'));

CREATE OR REPLACE FUNCTION app_internal.m08_link_target(h text,p_id uuid,k text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT EXISTS(SELECT FROM account_platform.resources r
    WHERE r.id=p_id AND r.owner_id=app_internal.session_actor(h)
      AND r.deleted_at IS NULL AND r.module='M08' AND r.access_mode='standard'
      AND CASE r.kind
        WHEN 'surprise' THEN k IN ('goal','task','expense','place','trip','activity','media','letter','capsule')
          AND EXISTS(SELECT FROM special_moments.secret_surprises s WHERE s.id=p_id
            AND s.state IN ('draft','preparing','scheduled') AND app_internal.m08_reveal_policy(s.space_id)='Allowed')
        WHEN 'letter' THEN k IN ('media','moment') AND EXISTS(
          SELECT FROM special_moments.love_letters l WHERE l.id=p_id AND l.state='draft')
        WHEN 'milestone' THEN k NOT IN ('task','expense','letter','capsule')
        WHEN 'moment' THEN k NOT IN ('moment','task','letter','capsule')
        ELSE false END)
$$;


CREATE OR REPLACE FUNCTION app_internal.m08_source_rows(h text,k text,requested uuid)
RETURNS TABLE(id uuid,label text,preview boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT d.id,d.title,false FROM app_internal.list_diary_entries(h) d
    WHERE k='diary' AND requested IS NULL AND d.status<>'trashed'
  UNION ALL
  SELECT d.id,d.title,false FROM app_internal.read_diary_entry(h,requested) d
    WHERE k='diary' AND requested IS NOT NULL AND d.status<>'trashed'
  UNION ALL
  SELECT b.id,b.title,false FROM app_internal.list_photobooks(h) b
    WHERE k='photobook' AND (requested IS NULL OR b.id=requested)
  UNION ALL
  SELECT m.id,info.title,info.mime_type LIKE 'image/%' FROM media_library.media m
    CROSS JOIN LATERAL app_internal.read_media_detail(h,m.id) info
    WHERE k='media' AND (requested IS NULL OR m.id=requested)
  UNION ALL
  SELECT p.id,p.name,false FROM food_places.places p
    WHERE k='place' AND (requested IS NULL OR p.id=requested) AND app_internal.can_read_resource(h,p.id)
  UNION ALL
  SELECT v.id,p.name||' · '||v.visited_on::text,false FROM food_places.visits v
    JOIN food_places.places p ON p.id=v.place_id
    WHERE k='visit' AND (requested IS NULL OR v.id=requested)
      AND app_internal.can_read_resource(h,v.id) AND app_internal.can_read_resource(h,p.id)
  UNION ALL
  SELECT t.id,t.title,false FROM travel_planner.trips t
    WHERE k='trip' AND (requested IS NULL OR t.id=requested) AND app_internal.can_read_resource(h,t.id)
  UNION ALL
  SELECT a.id,a.title,false FROM travel_planner.activities a
    WHERE k='activity' AND (requested IS NULL OR a.id=requested)
      AND app_internal.can_read_resource(h,a.id) AND app_internal.can_read_resource(h,a.trip_id)
  UNION ALL
  SELECT g.id,i.title,false FROM bucket_list.goals g JOIN bucket_list.items i ON i.id=g.id
    WHERE k='goal' AND (requested IS NULL OR g.id=requested) AND app_internal.can_read_resource(h,g.id)
  UNION ALL
  SELECT a.id,a.title,false FROM bucket_list.achievements a
    WHERE k='achievement' AND (requested IS NULL OR a.id=requested)
      AND app_internal.can_read_resource(h,coalesce(a.goal_id,a.wish_id))
  UNION ALL
  SELECT t.id,t.title,false FROM bucket_list.tasks t
    WHERE k='task' AND (requested IS NULL OR t.id=requested) AND app_internal.can_read_resource(h,t.goal_id)
  UNION ALL
  SELECT e.id,e.title,false FROM budget_savings.expenses e
    WHERE k='expense' AND (requested IS NULL OR e.id=requested)
      AND app_internal.can_read_resource(h,e.id)
      AND (e.space_id IS NULL OR app_internal.can_read_resource(h,e.space_id))
  UNION ALL
  SELECT m.id,m.title,false FROM special_moments.moments m
    WHERE k='moment' AND (requested IS NULL OR m.id=requested)
      AND m.state='published' AND app_internal.m08_can_read_moment(h,m.id)
  UNION ALL
  SELECT m.id,m.title,false FROM app_internal.m08_mailbox(h) m
    WHERE k='letter' AND m.role='author' AND m.state<>'cancelled' AND (requested IS NULL OR m.id=requested)
  UNION ALL
  SELECT c.id,c.title,false FROM app_internal.list_my_capsules(h) c
    WHERE k='capsule' AND c.state IN ('draft','sealed') AND (requested IS NULL OR c.id=requested)
$$;
