-- P0-M03-07 / BR-M03-40. Sum each readable confirmed M07 expense once across the matched visits.
CREATE OR REPLACE FUNCTION food_places.discover(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); list_id uuid:=nullif(q->>'list','')::uuid;
  min_rating numeric:=nullif(q->>'rating','')::numeric;
  since_date date:=nullif(q->>'since','')::date;
  page_offset int:=greatest(0,coalesce((q->>'offset')::int,0)); result jsonb;
BEGIN
  IF actor IS NULL OR (list_id IS NOT NULL AND NOT app_internal.can_read_resource(h,list_id)) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  IF min_rating IS NOT NULL AND min_rating NOT BETWEEN 1 AND 5 THEN
    RAISE EXCEPTION 'invalid rating' USING ERRCODE='22023';
  END IF;
  WITH visible_visits AS MATERIALIZED (
    SELECT v.id,v.place_id,v.visited_on FROM food_places.visits v
    WHERE app_internal.can_read_resource(h,v.id)
  ), visit_stats AS (
    SELECT place_id,count(*) AS total,max(visited_on) AS last_visit
    FROM visible_visits GROUP BY place_id
  ), ratings AS (
    SELECT v.place_id,avg(r.overall) AS average,count(*) AS samples
    FROM visible_visits v JOIN food_places.visit_reviews r ON r.visit_id=v.id
    WHERE app_internal.can_read_resource(h,r.id) GROUP BY v.place_id
  ), prefs AS (
    SELECT place_id,bool_or(favorite AND account_id=actor) AS mine_favorite,
      bool_or(revisit IS TRUE AND account_id=actor) AS mine_revisit,
      bool_or(favorite AND account_id<>actor) AS other_favorite
    FROM food_places.place_preferences WHERE app_internal.can_read_resource(h,id)
    GROUP BY place_id
  ), visible_lists AS (
    SELECT e.place_id,e.collection_id,c.is_wishlist
    FROM food_places.collection_entries e JOIN food_places.collections c ON c.id=e.collection_id
    WHERE NOT c.is_archived AND app_internal.can_read_resource(h,c.id)
  ), matched AS MATERIALIZED (
    SELECT p.*,r.owner_id,coalesce(v.total,0) AS visit_total,v.last_visit,
      coalesce(f.mine_favorite,false) AS favorite,coalesce(f.mine_revisit,false) AS revisit,
      coalesce(f.other_favorite,false) AS other_favorite,t.average,t.samples
    FROM food_places.places p JOIN account_platform.resources r ON r.id=p.id
    LEFT JOIN visit_stats v ON v.place_id=p.id LEFT JOIN prefs f ON f.place_id=p.id
    LEFT JOIN ratings t ON t.place_id=p.id
    WHERE NOT p.is_archived AND app_internal.can_read_resource(h,p.id)
      AND (coalesce(q->>'text','')='' OR strpos(lower(concat_ws(' ',p.name,p.details->>'note',
        array_to_string(p.tags,' '))),lower(q->>'text'))>0)
      AND (coalesce(q->>'category','')='' OR q->>'category'=ANY(p.categories))
      AND (coalesce(q->>'area','')='' OR strpos(lower(concat_ws(' ',p.details->>'area',
        p.details->>'address')),lower(q->>'area'))>0)
      AND NOT EXISTS(SELECT FROM regexp_split_to_table(coalesce(q->>'tags',''),',') tag
        WHERE btrim(tag)<>'' AND lower(btrim(tag)) NOT IN (SELECT lower(t) FROM unnest(p.tags) t))
      AND (coalesce(q->>'price','')='' OR p.details->>'price'=q->>'price')
      AND (coalesce(q->>'by','')='' OR (q->>'by'='me')=(r.owner_id=actor))
      AND (list_id IS NULL OR EXISTS(SELECT FROM visible_lists l WHERE l.place_id=p.id AND l.collection_id=list_id))
      AND (coalesce(q->>'pool','')<>'wishlist' OR EXISTS(SELECT FROM visible_lists l WHERE l.place_id=p.id AND l.is_wishlist))
      AND (coalesce(q->>'favorite','')='' OR (q->>'favorite'='mine' AND coalesce(f.mine_favorite,false))
        OR (q->>'favorite'='both' AND coalesce(f.mine_favorite,false) AND coalesce(f.other_favorite,false)))
      AND (coalesce(q->>'revisit','')='' OR coalesce(f.mine_revisit,false))
      AND (coalesce(q->>'visited','')='' OR (q->>'visited'='yes')=(coalesce(v.total,0)>0))
      AND (coalesce(q->>'planned','')='' OR EXISTS(SELECT FROM food_places.date_plans dp
        WHERE dp.primary_place_id=p.id AND dp.status IN ('idea','scheduled','postponed')
          AND app_internal.can_read_resource(h,dp.id)))
      AND (min_rating IS NULL OR t.average>=min_rating)
      AND (since_date IS NULL OR v.last_visit>=since_date)
  ), page AS (
    SELECT * FROM matched ORDER BY lower(name),id LIMIT 24 OFFSET page_offset
  ), picked AS (
    SELECT * FROM matched ORDER BY md5(id::text||coalesce(q->>'seed','')),id LIMIT 1
  ), visits_in_scope AS (
    SELECT v.* FROM visible_visits v JOIN matched m ON m.id=v.place_id
  ), spending AS (
    SELECT e.currency,sum(e.amount) AS amount
    FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id=e.id
    WHERE e.status='confirmed' AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,e.id)
      AND EXISTS(SELECT FROM budget_savings.expense_sources l
        JOIN visits_in_scope v ON v.id=l.source_id
        WHERE l.expense_id=e.id AND l.source_kind='visit')
    GROUP BY e.currency
  ), months AS (
    SELECT to_char(visited_on,'YYYY-MM') AS month,count(*) AS total
    FROM visits_in_scope GROUP BY 1
  ), mix AS (
    SELECT categories[1] AS category,count(*) AS total FROM matched GROUP BY 1
  )
  SELECT jsonb_build_object(
    'count',(SELECT count(*) FROM matched),'size',24,
    'places',coalesce((SELECT jsonb_agg(food_places.place_card(h,base)
      || jsonb_build_object('visits',p.visit_total,'lastVisited',p.last_visit,
        'rating',p.average,'ratingSamples',p.samples) ORDER BY lower(p.name),p.id)
      FROM page p JOIN food_places.places base ON base.id=p.id),'[]'),
    'picked',CASE WHEN q ? 'seed' THEN (SELECT food_places.place_card(h,base)
      FROM picked p JOIN food_places.places base ON base.id=p.id) ELSE NULL END,
    'insights',jsonb_build_object(
      'saved',(SELECT count(*) FROM matched),
      'distinctVisited',(SELECT count(*) FROM matched WHERE visit_total>0),
      'totalVisits',(SELECT count(*) FROM visits_in_scope),
      'revisited',(SELECT count(*) FROM matched WHERE visit_total>=2),
      'favorites',(SELECT count(*) FROM matched WHERE favorite),
      'wishlistEntries',(SELECT count(*) FROM visible_lists l JOIN matched m ON m.id=l.place_id WHERE l.is_wishlist),
      'spending',coalesce((SELECT jsonb_agg(jsonb_build_object('currency',currency,'amount',amount::text)
        ORDER BY currency) FROM spending),'[]'),
      'months',coalesce((SELECT jsonb_agg(to_jsonb(m) ORDER BY month) FROM months m),'[]'),
      'categoryMix',coalesce((SELECT jsonb_agg(to_jsonb(m) ORDER BY category) FROM mix m),'[]'),
      'mostVisited',coalesce((SELECT jsonb_agg(jsonb_build_object('id',id,'name',name,'visits',visit_total)
        ORDER BY visit_total DESC,name,id) FROM (SELECT * FROM matched WHERE visit_total>0
          ORDER BY visit_total DESC,name,id LIMIT 10) top_places),'[]')
    )
  ) INTO result;
  RETURN result;
EXCEPTION WHEN data_exception THEN RAISE EXCEPTION 'invalid filter' USING ERRCODE='22023';
END $$;
