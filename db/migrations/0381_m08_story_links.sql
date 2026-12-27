-- M08 D11, D25, D26. Source ownership, lifecycle and content remain in M01–M07.
-- Store only IDs. A source purge must not cascade into the story or be blocked by it.
CREATE TABLE special_moments.story_links (
  link_id uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
  story_id uuid NOT NULL REFERENCES account_platform.resources(id),
  kind text NOT NULL CHECK(kind IN ('diary','photobook','media','place','visit',
    'trip','activity','goal','achievement','task','expense','moment')),
  source_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(story_id,kind,source_id)
);
ALTER TABLE special_moments.story_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE special_moments.story_links FORCE ROW LEVEL SECURITY;
REVOKE ALL ON special_moments.story_links FROM PUBLIC;

-- Return only labels permitted by the source, never notes, costs or storage paths.
CREATE FUNCTION app_internal.m08_source_rows(h text,k text,requested uuid)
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
$$;

CREATE FUNCTION app_internal.m08_link_target(h text,p_id uuid,k text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT EXISTS(SELECT FROM account_platform.resources r
    WHERE r.id=p_id AND r.owner_id=app_internal.session_actor(h)
      AND r.deleted_at IS NULL AND r.module='M08' AND r.access_mode='standard'
      AND CASE r.kind
        WHEN 'surprise' THEN k IN ('goal','task','expense','place','trip','activity','media')
          AND EXISTS(SELECT FROM special_moments.secret_surprises s WHERE s.id=p_id
            AND s.state IN ('draft','preparing','scheduled') AND app_internal.m08_reveal_policy(s.space_id)='Allowed')
        WHEN 'milestone' THEN k NOT IN ('task','expense')
        WHEN 'moment' THEN k NOT IN ('moment','task')
        ELSE false END)
$$;

CREATE FUNCTION app_internal.m08_picker(h text,p_id uuid,k text,term text)
RETURNS TABLE(id uuid,label text,preview boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF NOT app_internal.m08_link_target(h,p_id,k) OR length(term)>160 THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  RETURN QUERY SELECT x.id,x.label,x.preview FROM app_internal.m08_source_rows(h,k,NULL) x
    WHERE strpos(lower(x.label),lower(term))>0
      AND NOT EXISTS(SELECT FROM special_moments.story_links s WHERE s.story_id=p_id
        AND s.kind=k AND s.source_id=x.id)
    ORDER BY lower(x.label),x.id LIMIT 40;
END $$;

CREATE FUNCTION app_internal.m08_story_links(h text,p_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE target account_platform.resources%ROWTYPE; actor uuid:=app_internal.session_actor(h);
BEGIN
  SELECT * INTO target FROM account_platform.resources r WHERE r.id=p_id AND r.module='M08'
    AND r.kind IN ('moment','milestone','surprise') AND r.deleted_at IS NULL;
  IF NOT FOUND OR actor IS NULL OR NOT app_internal.can_read_resource(h,p_id)
    OR (target.kind='surprise' AND actor<>target.owner_id) THEN RETURN NULL; END IF;
  RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('kind',l.kind,'id',src.id,
    'ref',CASE WHEN actor=target.owner_id THEN l.link_id END,
    'label',src.label,'preview',coalesce(src.preview,false)) ORDER BY l.created_at,l.source_id),'[]')
    FROM special_moments.story_links l
      LEFT JOIN LATERAL app_internal.m08_source_rows(h,l.kind,l.source_id) src ON true
    WHERE l.story_id=p_id AND (src.id IS NOT NULL OR actor=target.owner_id));
END $$;

CREATE FUNCTION app_internal.m08_change_link(h text,cmd uuid,p_id uuid,k text,source uuid,attach boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); request_key text;
  prior app_internal.command_receipts%ROWTYPE;
BEGIN
  IF actor IS NULL OR cmd IS NULL OR source IS NULL OR attach IS NULL OR k IS NULL THEN
    RAISE EXCEPTION 'denied' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||cmd::text,0));
  PERFORM FROM special_moments.secret_surprises WHERE id=p_id FOR UPDATE;
  PERFORM FROM account_platform.resources WHERE id=p_id AND owner_id=actor FOR UPDATE;
  IF NOT app_internal.m08_link_target(h,p_id,k) THEN RAISE EXCEPTION 'denied' USING ERRCODE='42501'; END IF;
  request_key:=encode(sha256(convert_to(jsonb_build_array(p_id,k,source,attach)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.action<>'story.link' OR prior.module<>'M08' OR prior.request_hash<>request_key THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF attach THEN
    IF NOT EXISTS(SELECT FROM app_internal.m08_source_rows(h,k,source)) THEN
      RAISE EXCEPTION 'denied' USING ERRCODE='42501';
    END IF;
    INSERT INTO special_moments.story_links(story_id,kind,source_id)
      VALUES(p_id,k,source) ON CONFLICT DO NOTHING;
  ELSE
    DELETE FROM special_moments.story_links WHERE story_id=p_id AND kind=k AND link_id=source;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M08','story.link',request_key,p_id);
  PERFORM app_internal.m08_audit(actor,cmd,CASE WHEN attach THEN 'story.attach' ELSE 'story.detach' END,p_id);
  RETURN p_id;
END $$;

REVOKE ALL ON FUNCTION app_internal.m08_source_rows(text,text,uuid),
    app_internal.m08_link_target(text,uuid,text),
    app_internal.m08_story_links(text,uuid),
    app_internal.m08_picker(text,uuid,text,text),
    app_internal.m08_change_link(text,uuid,uuid,text,uuid,boolean) FROM PUBLIC;
