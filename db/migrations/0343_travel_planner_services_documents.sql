-- M04 D11–D13. Each service has an independent identity. Trip sharing never
-- grants access to private references, contact details or the original bytes.
CREATE TABLE travel_planner.services (
  id uuid PRIMARY KEY REFERENCES account_platform.resources(id),
  trip_id uuid NOT NULL REFERENCES travel_planner.trips(id),
  kind text NOT NULL CHECK(kind IN ('transport','stay','booking')),
  title text NOT NULL CHECK(length(btrim(title)) BETWEEN 1 AND 180),
  service_type text NOT NULL CHECK(length(btrim(service_type)) BETWEEN 1 AND 80),
  provider text NOT NULL CHECK(length(provider)<=160),
  status text NOT NULL CHECK(status IN ('planned','booked','confirmed','used','cancelled')),
  booking_id uuid REFERENCES travel_planner.services(id),
  departure text NOT NULL CHECK(length(departure)<=240),
  arrival text NOT NULL CHECK(length(arrival)<=240),
  starts_local text NOT NULL,
  ends_local text NOT NULL,
  start_zone text NOT NULL,
  end_zone text NOT NULL,
  start_at timestamptz,
  end_at timestamptz,
  start_offset integer,
  end_offset integer,
  participants text NOT NULL CHECK(participants IN ('owner','partner','both','unknown')),
  estimate numeric(18,2) CHECK(estimate>=0 AND estimate<'Infinity'::numeric),
  currency text CHECK(currency ~ '^[A-Z]{3}$'),
  notes text NOT NULL CHECK(length(notes)<=2000),
  private_reference text NOT NULL DEFAULT '' CHECK(length(private_reference)<=200),
  needs_provider_recheck boolean NOT NULL DEFAULT false,
  created_by uuid NOT NULL REFERENCES account_platform.accounts(id),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (estimate IS NULL OR currency IS NOT NULL),
  CHECK (kind <> 'booking' OR booking_id IS NULL),
  CHECK (end_at >= start_at)
);
CREATE INDEX services_by_trip ON travel_planner.services(trip_id,kind);
-- Compatible projections for the 0341 reschedule contract.
CREATE VIEW travel_planner.transport_legs AS SELECT * FROM travel_planner.services WHERE kind='transport';
CREATE VIEW travel_planner.accommodation_stays AS SELECT * FROM travel_planner.services WHERE kind='stay';
CREATE VIEW travel_planner.bookings AS SELECT * FROM travel_planner.services WHERE kind='booking';
CREATE TABLE travel_planner.service_activities (
  service_id uuid REFERENCES travel_planner.services(id),
  activity_id uuid REFERENCES travel_planner.activities(id),
  PRIMARY KEY(service_id,activity_id)
);
CREATE TABLE travel_planner.documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES travel_planner.trips(id),
  service_id uuid REFERENCES travel_planner.services(id),
  owner_id uuid NOT NULL REFERENCES account_platform.accounts(id),
  command_id uuid NOT NULL,
  object_key uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
  file_name text NOT NULL CHECK(length(file_name) BETWEEN 1 AND 160 AND file_name !~ '[[:cntrl:]]'),
  mime text NOT NULL CHECK(mime IN ('application/pdf','image/jpeg','image/png','text/plain')),
  byte_size integer NOT NULL CHECK(byte_size>0),
  sha256 text NOT NULL CHECK(sha256 ~ '^[a-f0-9]{64}$'),
  is_ready boolean NOT NULL DEFAULT false,
  shared_grant_id uuid REFERENCES account_platform.resource_grants(id),
  can_download boolean NOT NULL DEFAULT false,
  version bigint NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(owner_id,command_id)
);
CREATE INDEX documents_by_trip ON travel_planner.documents(trip_id);
ALTER TABLE travel_planner.documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.documents FORCE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.services ENABLE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.services FORCE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.service_activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE travel_planner.service_activities FORCE ROW LEVEL SECURITY;
REVOKE ALL ON travel_planner.documents,travel_planner.services,travel_planner.service_activities,
  travel_planner.transport_legs,travel_planner.accommodation_stays,travel_planner.bookings FROM PUBLIC,ourspace_runtime;

INSERT INTO app_internal.resource_role_policies(module,kind,role)
SELECT 'M04',k,r FROM unnest(ARRAY['booking','transport','stay']) k
CROSS JOIN unnest(ARRAY['viewer','editor','commenter']) r ON CONFLICT DO NOTHING;

-- Binding to the original grant prevents re-sharing after revoke and re-grant.
CREATE FUNCTION travel_planner.document_visible(h text,d travel_planner.documents,download boolean)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT d.is_ready AND app_internal.can_read_resource(h,d.trip_id)
    AND (d.owner_id=app_internal.session_actor(h) OR (
      (NOT download OR d.can_download) AND EXISTS (
        SELECT FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
        JOIN account_platform.resources r ON r.id=g.resource_id AND r.deleted_at IS NULL
        WHERE g.resource_id=d.trip_id AND g.id=d.shared_grant_id AND g.revoked_at IS NULL
          AND (g.grantee_id=d.owner_id OR r.owner_id=d.owner_id)
          AND app_internal.session_actor(h) IN (g.grantee_id,r.owner_id)
      )
    ))
$$;

-- Only the server-side storage adapter calls this RPC. Reservation and
-- finalization both check current rights. Incomplete uploads are invisible.
CREATE FUNCTION app_internal.trip_document(h text,cmd uuid,q jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid:=app_internal.session_actor(h);
  d travel_planner.documents%ROWTYPE;
  trip uuid:=(q->>'tripId')::uuid;
  service uuid:=(q->>'serviceId')::uuid;
  op text:=q->>'op';
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF op IN ('preview','download') THEN
    SELECT * INTO d FROM travel_planner.documents x
      WHERE x.id=(q->>'id')::uuid AND travel_planner.document_visible(h,x,op='download');
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  ELSIF op IN ('reserve','finish') AND cmd IS NOT NULL THEN
    PERFORM travel_planner.require_trip_access(h,trip,'edit');
    IF EXISTS (SELECT FROM travel_planner.trips WHERE id=trip AND (status='cancelled' OR is_archived))
      OR (service IS NOT NULL AND NOT EXISTS (
        SELECT FROM travel_planner.services WHERE trip_id=trip AND id=service
      )) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    IF op='reserve' THEN
      INSERT INTO travel_planner.documents(trip_id,service_id,owner_id,command_id,file_name,mime,byte_size,sha256)
      VALUES(trip,service,actor,cmd,q->>'name',q->>'mime',(q->>'size')::int,q->>'sha256')
      ON CONFLICT(owner_id,command_id) DO NOTHING;
    END IF;
    SELECT * INTO d FROM travel_planner.documents WHERE owner_id=actor AND command_id=cmd FOR UPDATE;
    IF NOT FOUND OR (d.trip_id,d.service_id,d.file_name,d.mime,d.byte_size,d.sha256) IS DISTINCT FROM
       (trip,service,q->>'name',q->>'mime',(q->>'size')::int,q->>'sha256') THEN
      RAISE EXCEPTION 'upload conflict' USING ERRCODE='40001';
    END IF;
    IF op='finish' AND NOT d.is_ready THEN
      INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
        VALUES(actor,cmd,'M04','document.upload',encode(sha256(convert_to(q::text,'UTF8')),'hex'),d.id)
        ON CONFLICT(actor_id,command_id) DO NOTHING;
      IF NOT FOUND THEN RAISE EXCEPTION 'command conflict' USING ERRCODE='40001'; END IF;
      UPDATE travel_planner.documents SET is_ready=true WHERE id=d.id RETURNING * INTO d;
      INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
        VALUES(gen_random_uuid(),actor,cmd,'M04','document.upload',trip);
    END IF;
  ELSE RAISE EXCEPTION 'invalid action' USING ERRCODE='22023'; END IF;
  RETURN jsonb_build_object('id',d.id,'mime',d.mime,'bucket','trip-documents','object_key',d.object_key,
    'sha256',d.sha256,'byte_size',d.byte_size,'ready',d.is_ready);
END $$;

CREATE FUNCTION travel_planner.read_services(h text,trip uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h);
BEGIN
  IF actor IS NULL OR NOT app_internal.can_read_resource(h,trip) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  RETURN jsonb_build_object(
    'services',coalesce((
      SELECT jsonb_agg((to_jsonb(s)-'private_reference'-'created_by') || jsonb_build_object(
        'version',r.version,'mine',s.created_by=actor,
        'private_reference',CASE WHEN s.created_by=actor THEN s.private_reference END,
        'activities',coalesce((SELECT jsonb_agg(a.activity_id) FROM travel_planner.service_activities a
          WHERE a.service_id=s.id AND app_internal.can_read_resource(h,a.activity_id)),'[]'::jsonb)
      ) ORDER BY s.starts_local,s.id)
      FROM travel_planner.services s JOIN account_platform.resources r ON r.id=s.id
      WHERE s.trip_id=trip AND r.deleted_at IS NULL
    ),'[]'::jsonb),
    'documents',coalesce((
      SELECT jsonb_agg(jsonb_build_object('id',d.id,'name',d.file_name,'serviceId',d.service_id,
        'mine',d.owner_id=actor,'version',d.version,'download',d.can_download,
        'shared',EXISTS(SELECT FROM account_platform.resource_grants g WHERE g.id=d.shared_grant_id AND g.revoked_at IS NULL)
      ) ORDER BY d.created_at) FROM travel_planner.documents d
      WHERE d.trip_id=trip AND travel_planner.document_visible(h,d,false)
    ),'[]'::jsonb)
  );
END $$;

-- Verify each wall clock and explicit offset against PostgreSQL's zone data.
CREATE FUNCTION travel_planner.service_time(local_value text,zone text,utc_offset integer)
RETURNS timestamptz LANGUAGE plpgsql STABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE instant timestamptz;
BEGIN
  IF local_value='' THEN RETURN NULL; END IF;
  IF local_value ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
    PERFORM local_value::date;
    RETURN NULL;
  END IF;
  IF local_value !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}$' OR utc_offset IS NULL
    OR NOT travel_planner.validate_timezone(zone) THEN
    RAISE EXCEPTION 'invalid local time' USING ERRCODE='22023';
  END IF;
  instant:=(local_value::timestamp AT TIME ZONE 'UTC')-make_interval(mins=>utc_offset);
  IF instant AT TIME ZONE zone IS DISTINCT FROM local_value::timestamp THEN
    RAISE EXCEPTION 'invalid offset' USING ERRCODE='22023';
  END IF;
  RETURN instant;
END $$;

CREATE FUNCTION travel_planner.change_service(h text,actor uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  trip uuid:=(q->>'tripId')::uuid;
  target uuid:=(q->>'id')::uuid;
  parent account_platform.resources%ROWTYPE;
  old_service travel_planner.services%ROWTYPE;
  item travel_planner.services%ROWTYPE;
  activity uuid;
  grant_id uuid;
  mode text:=q->>'access';
BEGIN
  IF q->>'op'='document.access' THEN
    PERFORM travel_planner.require_trip_access(h,trip,'read');
    IF q->'confirmed' IS DISTINCT FROM 'true'::jsonb OR mode IS NULL OR mode NOT IN ('private','preview','download') THEN
      RAISE EXCEPTION 'invalid access' USING ERRCODE='22023';
    END IF;
    IF mode<>'private' THEN
      PERFORM travel_planner.require_trip_access(h,trip,'edit');
      SELECT g.id INTO grant_id FROM account_platform.resource_grants g
      JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
      WHERE g.resource_id=trip AND g.revoked_at IS NULL FOR SHARE OF g,s;
      IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    END IF;
    PERFORM FROM travel_planner.documents WHERE id=target AND owner_id=actor AND trip_id=trip AND is_ready FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    UPDATE travel_planner.documents SET shared_grant_id=grant_id,can_download=(mode='download'),version=version+1
      WHERE id=target AND version=(q->>'version')::bigint;
    IF NOT FOUND THEN RAISE EXCEPTION 'access conflict' USING ERRCODE='40001'; END IF;
    RETURN target;
  END IF;
  parent:=travel_planner.require_trip_access(h,trip,'edit');
  IF EXISTS(SELECT FROM travel_planner.trips WHERE id=trip AND (status='cancelled' OR is_archived)) THEN
    RAISE EXCEPTION 'trip conflict' USING ERRCODE='40001'; END IF;
  IF target IS NOT NULL THEN
    SELECT * INTO old_service FROM travel_planner.services WHERE id=target AND trip_id=trip FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
    UPDATE account_platform.resources SET version=version+1
      WHERE id=target AND version=(q->>'version')::bigint AND deleted_at IS NULL;
    IF NOT FOUND THEN RAISE EXCEPTION 'service conflict' USING ERRCODE='40001'; END IF;
    IF old_service.kind IS DISTINCT FROM q->>'kind' THEN RAISE EXCEPTION 'invalid kind' USING ERRCODE='22023'; END IF;
  ELSE
    target:=gen_random_uuid();
    INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES(target,'M04',q->>'kind',parent.owner_id);
  END IF;
  item.id:=target;
  item.trip_id:=trip;
  item.kind:=q->>'kind';
  item.title:=btrim(q->>'title');
  item.service_type:=btrim(q->>'service_type');
  item.provider:=coalesce(q->>'provider','');
  item.status:=coalesce(q->>'status','planned');
  item.booking_id:=nullif(q->>'booking_id','')::uuid;
  item.departure:=coalesce(q->>'departure','');
  item.arrival:=coalesce(q->>'arrival','');
  item.starts_local:=coalesce(q->>'starts_local','');
  item.ends_local:=coalesce(q->>'ends_local','');
  item.start_zone:=coalesce(q->>'start_zone','');
  item.end_zone:=coalesce(q->>'end_zone','');
  item.start_offset:=(q->>'start_offset')::int;
  item.end_offset:=(q->>'end_offset')::int;
  item.start_at:=travel_planner.service_time(item.starts_local,item.start_zone,item.start_offset);
  item.end_at:=travel_planner.service_time(item.ends_local,item.end_zone,item.end_offset);
  item.participants:=coalesce(q->>'participants','unknown');
  item.estimate:=nullif(q->>'estimate','')::numeric;
  item.currency:=nullif(upper(q->>'currency'),'');
  item.notes:=coalesce(q->>'notes','');
  item.created_by:=coalesce(old_service.created_by,actor);
  item.private_reference:=CASE WHEN item.created_by=actor THEN coalesce(q->>'private_reference','')
    ELSE old_service.private_reference END;
  item.needs_provider_recheck:=coalesce(old_service.needs_provider_recheck,false)
    AND q->'checkedProvider' IS DISTINCT FROM 'true'::jsonb;
  item.updated_at:=clock_timestamp();
  IF item.booking_id IS NOT NULL AND NOT EXISTS (
    SELECT FROM travel_planner.bookings b WHERE b.id=item.booking_id AND b.trip_id=trip
  ) THEN RAISE EXCEPTION 'invalid booking' USING ERRCODE='22023'; END IF;
  IF item.kind='transport' AND (btrim(item.departure)='' OR btrim(item.arrival)='') THEN
    RAISE EXCEPTION 'invalid route' USING ERRCODE='22023'; END IF;
  IF item.starts_local<>'' AND item.ends_local<>'' AND (
    ((item.start_at IS NULL OR item.end_at IS NULL) AND left(item.ends_local,10)<left(item.starts_local,10))
    OR (item.kind='stay' AND left(item.ends_local,10)=left(item.starts_local,10)
      AND q->'sameDay' IS DISTINCT FROM 'true'::jsonb)
  ) THEN RAISE EXCEPTION 'invalid range' USING ERRCODE='22023'; END IF;
  IF item.status='cancelled' AND q->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN
    RAISE EXCEPTION 'confirmation required' USING ERRCODE='22023'; END IF;
  INSERT INTO travel_planner.services SELECT item.*
  ON CONFLICT(id) DO UPDATE SET
    title=item.title,service_type=item.service_type,provider=item.provider,status=item.status,
    booking_id=item.booking_id,departure=item.departure,arrival=item.arrival,starts_local=item.starts_local,
    ends_local=item.ends_local,start_zone=item.start_zone,end_zone=item.end_zone,start_at=item.start_at,
    end_at=item.end_at,start_offset=item.start_offset,end_offset=item.end_offset,participants=item.participants,
    estimate=item.estimate,currency=item.currency,notes=item.notes,private_reference=item.private_reference,
    needs_provider_recheck=item.needs_provider_recheck,updated_at=item.updated_at;
  IF old_service.id IS NULL THEN PERFORM travel_planner.sync_child_grants_from_trip(trip,target); END IF;
  IF q ? 'activities' THEN
    DELETE FROM travel_planner.service_activities WHERE service_id=target;
    FOR activity IN SELECT value::uuid FROM jsonb_array_elements_text(q->'activities') LOOP
      IF NOT EXISTS(SELECT FROM travel_planner.activities WHERE id=activity AND trip_id=trip
        AND app_internal.can_read_resource(h,id)) THEN RAISE EXCEPTION 'invalid activity' USING ERRCODE='22023'; END IF;
      INSERT INTO travel_planner.service_activities VALUES(target,activity) ON CONFLICT DO NOTHING;
    END LOOP;
  END IF;
  UPDATE travel_planner.trips SET updated_at=clock_timestamp() WHERE id=trip;
  UPDATE account_platform.resources SET version=version+1 WHERE id=trip;
  PERFORM travel_planner.log_history(trip,actor,'service.save',
    item.title||' · '||coalesce(old_service.status||' → ','')||item.status,
    jsonb_build_object('service',target,'previousBooking',old_service.booking_id,'booking',item.booking_id));
  RETURN target;
END $$;

ALTER FUNCTION app_internal.read_travel_planner(text,jsonb) RENAME TO read_travel_planner_0342;
ALTER FUNCTION app_internal.write_travel_planner(text,uuid,jsonb) RENAME TO write_travel_planner_0342;
CREATE FUNCTION app_internal.read_travel_planner(h text,q jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  IF q->>'view'='logistics' THEN RETURN travel_planner.read_services(h,(q->>'id')::uuid); END IF;
  RETURN app_internal.read_travel_planner_0342(h,q);
END $$;
CREATE FUNCTION app_internal.write_travel_planner(h text,cmd uuid,q jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  actor uuid:=app_internal.session_actor(h);
  fingerprint text:=encode(sha256(convert_to(q::text,'UTF8')),'hex');
  prior app_internal.command_receipts%ROWTYPE;
  result uuid;
  child uuid;
BEGIN
  IF q->>'op' NOT IN ('service.save','document.access') THEN
    result:=app_internal.write_travel_planner_0342(h,cmd,q);
    IF q->>'op' IN ('trip.grant','trip.revoke') THEN
      FOR child IN SELECT id FROM travel_planner.services WHERE trip_id=result AND kind<>'booking' LOOP
        PERFORM travel_planner.sync_child_grants_from_trip(result,child);
      END LOOP;
    END IF;
    RETURN result;
  END IF;
  IF actor IS NULL OR cmd IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('trips:'||actor::text||cmd::text,0));
  PERFORM travel_planner.require_trip_access(h,(q->>'tripId')::uuid,'read');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=cmd;
  IF FOUND THEN
    IF prior.module<>'M04' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'different command' USING ERRCODE='40001'; END IF;
    RETURN prior.result_ref;
  END IF;
  result:=travel_planner.change_service(h,actor,q);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,cmd,'M04',q->>'op',fingerprint,result);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,cmd,'M04',q->>'op',(q->>'tripId')::uuid);
  RETURN result;
EXCEPTION WHEN data_exception OR check_violation OR not_null_violation THEN
  RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';
END $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA travel_planner FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.read_travel_planner_0342(text,jsonb),
  app_internal.write_travel_planner_0342(text,uuid,jsonb),
  app_internal.read_travel_planner(text,jsonb),app_internal.write_travel_planner(text,uuid,jsonb),
  app_internal.trip_document(text,uuid,jsonb) FROM PUBLIC,ourspace_runtime;
GRANT EXECUTE ON FUNCTION app_internal.read_travel_planner(text,jsonb),
  app_internal.write_travel_planner(text,uuid,jsonb),app_internal.trip_document(text,uuid,jsonb) TO ourspace_runtime;
