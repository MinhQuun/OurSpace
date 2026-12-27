-- REV-0082. Keep the original grouping, scopes and two-decimal M03/M04 contracts.
CREATE OR REPLACE FUNCTION food_places.read_integrations(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); target uuid:=(q->>'target')::uuid;
BEGIN
  IF actor IS NULL OR NOT app_internal.can_read_resource(h,target) OR NOT EXISTS(
    SELECT FROM account_platform.resources r WHERE r.id=target AND r.module='M03'
      AND r.kind=CASE WHEN q->>'view'='trip_options' THEN 'place' ELSE 'visit' END
      AND r.deleted_at IS NULL) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF q->>'view'='trip_options' THEN
    RETURN jsonb_build_object('trips',coalesce((SELECT jsonb_agg(jsonb_build_object('id',t.id,'title',t.title) ORDER BY t.title)
      FROM travel_planner.trips t JOIN account_platform.resources r ON r.id=t.id
      WHERE r.deleted_at IS NULL AND (r.owner_id=actor OR EXISTS(
        SELECT FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=t.id AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'))),'[]'));
  END IF;
  RETURN jsonb_build_object('expenses',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'id',e.id,'title',e.title,'amount',budget_savings.expense_net_amount(e.id)::text,'currency',e.currency) ORDER BY e.spent_on DESC,e.id)
    FROM budget_savings.expense_sources l JOIN budget_savings.expenses e ON e.id=l.expense_id
    JOIN account_platform.resources r ON r.id=e.id WHERE l.source_id=target AND l.source_kind='visit'
      AND e.status='confirmed' AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,e.id)),'[]'),
    'totals',coalesce((SELECT jsonb_agg(jsonb_build_object('currency',v.currency,'amount',v.amount::text)
      ORDER BY v.currency) FROM (
        SELECT e.currency,sum(budget_savings.expense_net_amount(e.id)) amount FROM budget_savings.expenses e
        JOIN account_platform.resources r ON r.id=e.id
        JOIN budget_savings.expense_sources l ON l.expense_id=e.id
        WHERE l.source_id=target AND l.source_kind='visit' AND e.status='confirmed'
          AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,e.id) GROUP BY e.currency
      ) v),'[]'),
    'options',CASE WHEN q->>'view'='expense_options' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id',e.id,'title',e.title,'amount',budget_savings.expense_net_amount(e.id)::text,'currency',e.currency)
        ORDER BY e.spent_on DESC,e.id) FROM budget_savings.expenses e
      JOIN account_platform.resources r ON r.id=e.id WHERE r.owner_id=actor AND r.deleted_at IS NULL
        AND e.status='confirmed' AND app_internal.can_read_resource(h,e.id)
        AND NOT EXISTS(SELECT FROM budget_savings.expense_sources l WHERE l.expense_id=e.id AND l.source_id=target)
    ),'[]') ELSE '[]'::jsonb END);
END $$;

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
    SELECT e.currency,sum(budget_savings.expense_net_amount(e.id)) AS amount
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

CREATE OR REPLACE FUNCTION travel_planner.trip_budget(h text,trip uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  WITH actual AS MATERIALIZED (
    SELECT e.id,e.title,budget_savings.expense_net_amount(e.id) AS amount,e.currency,e.spent_on,r.owner_id=app_internal.session_actor(h) AS mine,
      array_agg(s.source_id ORDER BY s.source_id) sources
    FROM budget_savings.expense_sources s JOIN budget_savings.expenses e ON e.id=s.expense_id
    JOIN account_platform.resources r ON r.id=e.id
    WHERE s.source_id IN (SELECT travel_planner.expense_targets(h,trip))
      AND e.status='confirmed' AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,e.id)
    GROUP BY e.id,r.owner_id
  ), planned AS (SELECT * FROM travel_planner.budget_lines WHERE trip_id=trip),
  summary AS (
    SELECT currency,coalesce(sum(plan),0) AS planned,coalesce(sum(spent),0) AS spent
    FROM (SELECT currency,amount AS plan,0 AS spent FROM planned
      UNION ALL SELECT currency,0,amount FROM actual) amounts GROUP BY currency
  )
  SELECT jsonb_build_object(
    'planned',coalesce((SELECT jsonb_agg(to_jsonb(p)||jsonb_build_object('amount',p.amount::text) ORDER BY category) FROM planned p),'[]'),
    'actual',coalesce((SELECT jsonb_agg(to_jsonb(a)||jsonb_build_object('amount',a.amount::text) ORDER BY spent_on,id) FROM actual a),'[]'),
    'totals',coalesce((SELECT jsonb_agg(jsonb_build_object('currency',currency,'planned',planned::text,
      'spent',spent::text,'remaining',(planned-spent)::text) ORDER BY currency) FROM summary),'[]')
  ) WHERE app_internal.can_read_resource(h,trip)
$$;

CREATE OR REPLACE FUNCTION travel_planner.read_preparation(h text,trip uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF NOT app_internal.can_read_resource(h,trip) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object(
    'today',(now() AT TIME ZONE (SELECT time_zone FROM travel_planner.trips WHERE id=trip))::date,
    'people',(SELECT jsonb_agg(jsonb_build_object('id',p.id,'name',coalesce(p.display_name,'Người tham gia'))) FROM (
      SELECT r.owner_id id,pr.display_name FROM account_platform.resources r LEFT JOIN account_platform.profiles pr ON pr.user_id=r.owner_id WHERE r.id=trip
      UNION SELECT g.grantee_id,pr.display_name FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON g.space_id=s.id AND s.state='active'
        LEFT JOIN account_platform.profiles pr ON pr.user_id=g.grantee_id WHERE g.resource_id=trip AND g.revoked_at IS NULL
    ) p),
    'lists',coalesce((SELECT jsonb_agg(to_jsonb(c)||jsonb_build_object('items',coalesce((
      SELECT jsonb_agg(to_jsonb(i) ORDER BY i.created_at,i.id) FROM travel_planner.checklist_items i
        WHERE i.checklist_id=c.id),'[]'::jsonb)) ORDER BY c.created_at,c.id)
        FROM travel_planner.checklists c WHERE c.trip_id=trip),'[]'::jsonb),
    'templates',coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.id,'title',t.title||' · '||c.title,
      'items',coalesce((SELECT jsonb_agg(jsonb_build_object('id',i.id,'title',i.title) ORDER BY i.created_at)
      FROM travel_planner.checklist_items i WHERE i.checklist_id=c.id AND NOT i.is_deleted),'[]')))
      FROM travel_planner.checklists c JOIN travel_planner.trips t ON t.id=c.trip_id
      WHERE app_internal.can_read_resource(h,t.id)),'[]'),
    'budget',travel_planner.trip_budget(h,trip),
    'expenses',coalesce((SELECT jsonb_agg(jsonb_build_object('id',e.id,'title',e.title,'amount',budget_savings.expense_net_amount(e.id)::text,'currency',e.currency))
      FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id=e.id
      WHERE r.owner_id=app_internal.session_actor(h) AND e.status='confirmed' AND app_internal.can_read_resource(h,e.id)),'[]'),
    'targets',coalesce((SELECT jsonb_agg(jsonb_build_object('id',target,'title',coalesce(a.title,b.title,'Chuyến đi')))
      FROM travel_planner.expense_targets(h,trip) target
      LEFT JOIN travel_planner.activities a ON a.id=target LEFT JOIN travel_planner.bookings b ON b.id=target),'[]')
  );
END $$;

CREATE OR REPLACE FUNCTION budget_savings.budget_usage(h text, b budget_savings.budgets)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  scale integer := budget_savings.currency_scale(b.currency);
  actual_net numeric := 0;
  pending_total numeric := 0;
  matched_count integer := 0;
  pct numeric := 0;
  alert_state text := 'ok';
  th integer;
  matched_ids jsonb := '[]'::jsonb;
BEGIN
  IF b.trip_id IS NOT NULL AND app_internal.can_read_resource(h,b.trip_id) IS NOT TRUE THEN
    RETURN NULL;
  END IF;
  WITH eligible AS (
    SELECT DISTINCT e.id, e.amount, e.status
    FROM budget_savings.expenses e
    JOIN account_platform.resources r ON r.id=e.id
    WHERE r.deleted_at IS NULL
      AND e.currency=b.currency
      AND e.spent_on BETWEEN b.period_start AND b.period_end
      AND e.status IN ('confirmed','pending')
      AND app_internal.can_read_resource(h, e.id)
      AND (b.space_id IS NULL OR e.space_id=b.space_id)
      AND (b.category_id IS NULL OR e.category_id=b.category_id)
      AND (b.trip_id IS NULL OR EXISTS (
        SELECT 1 FROM budget_savings.expense_sources es
        WHERE es.expense_id=e.id
          AND es.source_id IN (SELECT travel_planner.expense_targets(h,b.trip_id))
      ))
  )
  SELECT
    coalesce(sum(CASE WHEN status='confirmed' THEN budget_savings.expense_net_amount(id) ELSE 0 END), 0),
    coalesce(sum(CASE WHEN status='pending' THEN amount ELSE 0 END), 0),
    count(*) FILTER (WHERE status='confirmed')::integer,
    coalesce(jsonb_agg(id ORDER BY id) FILTER (WHERE status='confirmed'), '[]'::jsonb)
  INTO actual_net, pending_total, matched_count, matched_ids
  FROM eligible;

  IF b.limit_amount > 0 THEN
    pct := round((actual_net * 100) / b.limit_amount, 2);
  END IF;
  IF actual_net > b.limit_amount THEN
    alert_state := 'over_100';
  ELSIF actual_net = b.limit_amount THEN
    alert_state := 'at_100';
  ELSE
    FOREACH th IN ARRAY b.alert_thresholds LOOP
      IF actual_net * 100 >= th * b.limit_amount THEN alert_state := 'warning_' || th::text; END IF;
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'id', b.id, 'version', (SELECT version FROM account_platform.resources WHERE id=b.id),
    'owner',(SELECT owner_id=app_internal.session_actor(h) FROM account_platform.resources WHERE id=b.id),
    'title', b.title, 'scope', b.scope, 'currency', b.currency,
    'limitAmount', round(b.limit_amount, scale)::text,
    'actualNet', round(actual_net, scale)::text,
    'remaining', round(b.limit_amount - actual_net, scale)::text,
    'pendingAmount', round(pending_total, scale)::text,
    'usagePercent', pct::text,
    'alertState', alert_state,
    'alertThresholds', to_jsonb(b.alert_thresholds),
    'expenseCount', matched_count,
    'expenseIds', matched_ids,
    'periodStart', b.period_start, 'periodEnd', b.period_end, 'timezone', b.timezone,
    'categoryId', b.category_id, 'tripId', b.trip_id, 'spaceId', b.space_id,
    'status', b.status, 'closedSnapshot', CASE WHEN b.closed_snapshot IS NOT NULL
      AND EXISTS(SELECT FROM account_platform.resources WHERE id=b.id AND owner_id=app_internal.session_actor(h))
      AND NOT EXISTS (SELECT FROM jsonb_array_elements_text(b.closed_snapshot->'expenseIds') e
        WHERE app_internal.can_read_resource(h,e::uuid) IS NOT TRUE)
      THEN b.closed_snapshot END, 'closedAt', b.closed_at,
    'rolloverEnabled', false
  );
END $$;

CREATE OR REPLACE FUNCTION budget_savings.expense_details(h text, e budget_savings.expenses)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT budget_savings.expense_details_0361(h,e) || jsonb_build_object(
    -- Only the owner who made the link gets a warning about their deleted source.
    'unavailableSourceCount',(SELECT count(*) FROM budget_savings.expense_sources x
      JOIN account_platform.resources sr ON sr.id=x.source_id
      WHERE x.expense_id=e.id AND x.linked_by=u.actor AND sr.owner_id=u.actor AND sr.deleted_at IS NOT NULL),
    'spaceId',CASE WHEN app_internal.can_read_resource(h,e.space_id) THEN e.space_id END,
    'categoryId',cat.id,'categoryLabel',cat.label,
    'tripIds',coalesce((
      SELECT jsonb_agg(DISTINCT t.id ORDER BY t.id)
      FROM budget_savings.expense_sources s
      LEFT JOIN travel_planner.activities a ON a.id=s.source_id
      LEFT JOIN travel_planner.bookings b ON b.id=s.source_id
      LEFT JOIN travel_planner.activity_visit_links v ON v.visit_id=s.source_id
      LEFT JOIN travel_planner.activities linked ON linked.id=v.activity_id
      JOIN travel_planner.trips t ON t.id IN (s.source_id,a.trip_id,b.trip_id,linked.trip_id)
      WHERE s.expense_id=e.id AND app_internal.can_read_resource(h,s.source_id)
        AND app_internal.can_read_resource(h,t.id)
        AND s.source_id IN (SELECT travel_planner.expense_targets(h,t.id))
    ),'[]')
  )
  FROM (SELECT app_internal.session_actor(h) actor) u
  LEFT JOIN budget_savings.categories cat ON cat.id=e.category_id AND (cat.is_builtin OR cat.owner_id=u.actor)
$$;

CREATE OR REPLACE FUNCTION budget_savings.create_personal_visit_expense(h text,visit uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); result uuid:=gen_random_uuid();
  amount numeric:=(q->>'amount')::numeric; currency text:=q->>'currency';
BEGIN
  IF actor IS NULL OR q->'confirmed' IS DISTINCT FROM 'true'::jsonb
    OR coalesce(q->>'payer','') NOT IN ('self',actor::text) OR amount IS NULL OR amount<=0
    OR amount<>trunc(amount,budget_savings.currency_scale(currency)) OR NOT isfinite((q->>'date')::date) OR amount>=10000000000000000
    OR currency IS NULL OR currency !~ '^[A-Z]{3}$' THEN
    RAISE EXCEPTION 'invalid expense' USING ERRCODE='22023';
  END IF;
  PERFORM food_places.require_access(h,visit,'visit','edit');
  INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES(result,'M07','expense',actor);
  INSERT INTO budget_savings.expenses(id,title,amount,currency,spent_on,payer_id,status,confirmed_at,notes)
    VALUES(result,q->>'title',amount,currency,(q->>'date')::date,actor,'confirmed',clock_timestamp(),coalesce(q->>'notes',''));
  INSERT INTO budget_savings.expense_payments VALUES(result,actor,amount);
  INSERT INTO budget_savings.expense_allocations VALUES(result,actor,amount);
  INSERT INTO budget_savings.expense_sources VALUES(result,visit,'visit',actor);
  RETURN result;
END $$;

CREATE OR REPLACE FUNCTION budget_savings.trip_expense(h text,trip uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid:=app_internal.session_actor(h);
  target uuid:=coalesce((q->>'source')::uuid,trip);
  kind text;
  expense uuid:=(q->>'expense')::uuid;
  amount numeric:=(q->>'amount')::numeric;
BEGIN
  PERFORM travel_planner.require_trip_access(h,trip,'edit');
  IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
    RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023'; END IF;
  SELECT r.kind INTO kind FROM account_platform.resources r
    WHERE r.id=target AND r.deleted_at IS NULL AND app_internal.can_read_resource(h,target)
    AND r.id IN (SELECT travel_planner.expense_targets(h,trip)) FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF q->>'op'='expense.create' THEN
    IF q->>'payer' IS DISTINCT FROM 'self' OR amount IS NULL OR amount<=0 OR amount>=1e16
      OR amount<>trunc(amount,budget_savings.currency_scale(q->>'currency')) OR NOT isfinite((q->>'date')::date) THEN
      RAISE EXCEPTION 'invalid amount' USING ERRCODE='22023'; END IF;
    expense:=gen_random_uuid();
    INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES(expense,'M07','expense',actor);
    INSERT INTO budget_savings.expenses(id,title,amount,currency,spent_on,payer_id,status,confirmed_at,notes)
      VALUES(expense,q->>'title',amount,q->>'currency',(q->>'date')::date,actor,'confirmed',clock_timestamp(),'');
    INSERT INTO budget_savings.expense_payments VALUES(expense,actor,amount);
    INSERT INTO budget_savings.expense_allocations VALUES(expense,actor,amount);
  ELSE
    PERFORM FROM budget_savings.expenses e JOIN account_platform.resources r ON r.id=e.id
      WHERE e.id=expense AND r.owner_id=actor AND e.status='confirmed' AND r.deleted_at IS NULL
        AND app_internal.can_read_resource(h,r.id) FOR UPDATE OF e,r;
    IF NOT FOUND THEN RAISE EXCEPTION 'expense unavailable' USING ERRCODE='42501'; END IF;
  END IF;
  IF q->>'op'='expense.unlink' THEN
    DELETE FROM budget_savings.expense_sources WHERE expense_id=expense AND source_id=target;
  ELSE
    INSERT INTO budget_savings.expense_sources VALUES(expense,target,kind,actor) ON CONFLICT DO NOTHING;
  END IF;
  RETURN expense;
END $$;
