-- D09, BR-M03-26..30. Reviews are personal and independent of the Visit.
CREATE TABLE food_places.visit_reviews (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  visit_id uuid NOT NULL REFERENCES food_places.visits(id),
  reviewer_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  overall numeric(2,1) NOT NULL CHECK (overall BETWEEN 1 AND 5 AND mod(overall*2,1)=0),
  aspects jsonb NOT NULL DEFAULT '{}',
  notes text NOT NULL DEFAULT '' CHECK (length(notes)<=4000),
  would_revisit boolean,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(visit_id,reviewer_id)
);
CREATE TABLE food_places.visit_review_revisions (
  review_id uuid NOT NULL REFERENCES food_places.visit_reviews(id),
  version bigint NOT NULL,
  snapshot jsonb NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(review_id,version)
);
ALTER TABLE food_places.visit_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.visit_reviews FORCE ROW LEVEL SECURITY;
ALTER TABLE food_places.visit_review_revisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE food_places.visit_review_revisions FORCE ROW LEVEL SECURITY;
REVOKE ALL ON food_places.visit_reviews,food_places.visit_review_revisions FROM PUBLIC;
INSERT INTO app_internal.resource_role_policies(module,kind,role)
VALUES ('M03','visit_review','viewer') ON CONFLICT DO NOTHING;

CREATE FUNCTION food_places.read_reviews(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); visit uuid:=(q->>'visit')::uuid;
  place uuid:=(q->>'place')::uuid; result jsonb;
BEGIN
  IF actor IS NULL OR (visit IS NULL AND place IS NULL) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  IF (visit IS NOT NULL AND NOT app_internal.can_read_resource(h,visit))
    OR (place IS NOT NULL AND NOT app_internal.can_read_resource(h,place)) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  WITH visible AS (
    SELECT r.*,coalesce(p.display_name,'Người dùng') AS reviewer_name
    FROM food_places.visit_reviews r JOIN food_places.visits v ON v.id=r.visit_id
    LEFT JOIN account_platform.profiles p ON p.user_id=r.reviewer_id
    WHERE (visit IS NULL OR r.visit_id=visit) AND (place IS NULL OR v.place_id=place)
      AND app_internal.can_read_resource(h,v.id) AND app_internal.can_read_resource(h,r.id)
  )
  SELECT jsonb_build_object('count',count(*),'visitCount',count(DISTINCT visit_id),
    'average',avg(overall),'reviews',coalesce(jsonb_agg(
      food_places.access_info(h,id) || jsonb_build_object('visit',visit_id,
        'reviewer',reviewer_id,'reviewerName',reviewer_name,'mine',reviewer_id=actor,
        'overall',overall,'aspects',aspects,'notes',notes,'wouldRevisit',would_revisit,
        'updated',updated_at,'history',CASE WHEN reviewer_id=actor THEN coalesce((
          SELECT jsonb_agg(jsonb_build_object('version',rv.version,'overall',rv.snapshot->'overall',
            'notes',rv.snapshot->>'notes','recorded',rv.recorded_at) ORDER BY rv.version DESC)
          FROM food_places.visit_review_revisions rv WHERE rv.review_id=visible.id),'[]') ELSE '[]'::jsonb END) ORDER BY updated_at DESC,id),'[]'))
  INTO result FROM visible;
  RETURN result;
END $$;

CREATE FUNCTION food_places.change_review(h text,actor uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE target uuid:=nullif(q->>'id','')::uuid; visit uuid:=(q->>'visit')::uuid;
  op text:=q->>'op'; rev bigint:=coalesce((q->>'version')::bigint,0);
  rating numeric; aspects_input jsonb:=coalesce(q->'aspects','{}'); item record;
  opt record; previous food_places.visit_reviews%ROWTYPE; k text;
BEGIN
  IF visit IS NULL OR NOT EXISTS(SELECT FROM food_places.visits WHERE id=visit)
    OR NOT app_internal.can_read_resource(h,visit) THEN
    RAISE EXCEPTION 'visit unavailable' USING ERRCODE='42501';
  END IF;
  IF op IN ('review.grant','review.revoke') THEN
    IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
      RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023';
    END IF;
    PERFORM food_places.require_access(h,target,'visit_review',
      CASE WHEN op='review.grant' THEN 'owner' ELSE 'revoke' END,rev);
    IF NOT EXISTS(SELECT FROM food_places.visit_reviews
        WHERE id=target AND visit_id=visit AND reviewer_id=actor) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    IF op='review.grant' THEN
      SELECT * INTO opt FROM app_internal.resource_sharing_options(h,target)
        WHERE role='viewer' AND space_id=(q->>'space')::uuid
          AND recipient_id=(q->>'recipient')::uuid;
      IF NOT FOUND THEN RAISE EXCEPTION 'sharing denied' USING ERRCODE='42501'; END IF;
      PERFORM app_internal.issue_resource_grant(h,gen_random_uuid(),target,
        opt.space_id,opt.recipient_id,'viewer',rev,true);
    ELSE
      PERFORM app_internal.revoke_resource_grant(h,gen_random_uuid(),target,
        (q->>'grant')::uuid,rev,true);
    END IF;
    RETURN target;
  END IF;
  IF op<>'review' OR jsonb_typeof(q->'overall') IS DISTINCT FROM 'number'
    OR jsonb_typeof(aspects_input) IS DISTINCT FROM 'object'
    OR coalesce(length(q->>'notes'),0)>4000
    OR (q ? 'wouldRevisit' AND q->'wouldRevisit'<>'null'::jsonb
      AND jsonb_typeof(q->'wouldRevisit')<>'boolean') THEN
    RAISE EXCEPTION 'invalid review' USING ERRCODE='22023';
  END IF;
  rating:=(q->>'overall')::numeric;
  IF rating NOT BETWEEN 1 AND 5 OR mod(rating*2,1)<>0 THEN
    RAISE EXCEPTION 'invalid rating' USING ERRCODE='22023';
  END IF;
  FOR item IN SELECT * FROM jsonb_each(aspects_input) LOOP
    k:=item.key;
    IF k NOT IN ('food','service','atmosphere','value','experience')
      OR jsonb_typeof(item.value)<>'number'
      OR (item.value::text)::numeric NOT BETWEEN 1 AND 5
      OR mod((item.value::text)::numeric*2,1)<>0 THEN
      RAISE EXCEPTION 'invalid aspect' USING ERRCODE='22023';
    END IF;
  END LOOP;
  PERFORM pg_advisory_xact_lock(hashtextextended('review:'||visit::text||actor::text,0));
  SELECT * INTO previous FROM food_places.visit_reviews
    WHERE visit_id=visit AND reviewer_id=actor FOR UPDATE;
  IF FOUND THEN
    IF target IS DISTINCT FROM previous.id THEN
      RAISE EXCEPTION 'stale version' USING ERRCODE='40001';
    END IF;
    PERFORM food_places.require_access(h,target,'visit_review','owner',rev);
    INSERT INTO food_places.visit_review_revisions(review_id,version,snapshot)
      VALUES(target,rev,to_jsonb(previous));
    UPDATE food_places.visit_reviews SET overall=rating,aspects=aspects_input,
      notes=coalesce(q->>'notes',''),would_revisit=(q->>'wouldRevisit')::boolean,
      updated_at=clock_timestamp() WHERE id=target;
    UPDATE account_platform.resources SET version=version+1 WHERE id=target;
  ELSE
    IF target IS NOT NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    target:=gen_random_uuid();
    INSERT INTO account_platform.resources(id,module,kind,owner_id)
      VALUES(target,'M03','visit_review',actor);
    INSERT INTO food_places.visit_reviews(id,visit_id,reviewer_id,overall,aspects,notes,would_revisit)
      VALUES(target,visit,actor,rating,aspects_input,coalesce(q->>'notes',''),(q->>'wouldRevisit')::boolean);
  END IF;
  RETURN target;
END $$;

ALTER FUNCTION app_internal.read_food_places(text,jsonb) RENAME TO read_food_places_base;
ALTER FUNCTION app_internal.write_food_places(text,uuid,jsonb) RENAME TO write_food_places_base;

CREATE FUNCTION app_internal.read_food_places(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF q->>'view'='reviews' THEN RETURN food_places.read_reviews(h,q); END IF;
  RETURN app_internal.read_food_places_base(h,q);
END $$;

CREATE FUNCTION app_internal.write_food_places(h text,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); target uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text:=encode(sha256(convert_to(q::text,'UTF8')),'hex');
BEGIN
  IF coalesce(q->>'op','') NOT IN ('review','review.grant','review.revoke') THEN
    RETURN app_internal.write_food_places_base(h,cmd,q);
  END IF;
  IF actor IS NULL OR cmd IS NULL OR octet_length(q::text)>32768 THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('places:'||actor::text||cmd::text,0));
  PERFORM 1 FROM account_platform.accounts WHERE id=actor AND state='active' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM account_platform.sessions WHERE token_hash=h AND account_id=actor
    AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M03' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'different command' USING ERRCODE='40001';
    END IF;
    PERFORM food_places.require_access(h,prior.result_ref,'visit_review','owner');
    IF NOT app_internal.can_read_resource(h,(q->>'visit')::uuid) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
    END IF;
    RETURN prior.result_ref;
  END IF;
  target:=food_places.change_review(h,actor,q);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M03',q->>'op',fingerprint,target);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,'M03',q->>'op',target);
  RETURN target;
EXCEPTION WHEN data_exception OR check_violation OR not_null_violation THEN
  RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA food_places FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_food_places(text,jsonb),
  app_internal.write_food_places(text,uuid,jsonb),
  app_internal.read_food_places_base(text,jsonb),
  app_internal.write_food_places_base(text,uuid,jsonb) FROM PUBLIC;
DO $runtime$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.read_food_places_base(text,jsonb),
      app_internal.write_food_places_base(text,uuid,jsonb) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.read_food_places(text,jsonb),
      app_internal.write_food_places(text,uuid,jsonb) TO ourspace_runtime;
  END IF;
END $runtime$;
