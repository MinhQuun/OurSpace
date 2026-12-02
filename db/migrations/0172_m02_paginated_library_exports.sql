-- Store full-library snapshots as rows and expose them to workers in pages.
-- Per-package ZIP32 limits remain local to each artifact; they do not cap a
-- library job's total item count or total exported bytes.
ALTER TABLE m02.media_export_jobs
  ALTER COLUMN item_count TYPE bigint,
  ALTER COLUMN exported_count TYPE bigint,
  ALTER COLUMN skipped_count TYPE bigint,
  ADD COLUMN library_cursor bigint NOT NULL DEFAULT 0 CHECK (library_cursor >= 0);

CREATE TABLE m02.media_export_items (
  job_id uuid NOT NULL REFERENCES m02.media_export_jobs(id) ON DELETE RESTRICT,
  ordinal bigint NOT NULL CHECK (ordinal > 0),
  media_id uuid NOT NULL REFERENCES m02.media(id) ON DELETE RESTRICT,
  state text NOT NULL DEFAULT 'pending' CHECK (state IN ('pending','exported','skipped')),
  part_number integer,
  PRIMARY KEY(job_id,ordinal),
  UNIQUE(job_id,media_id),
  CHECK ((state='pending') = (part_number IS NULL))
);
ALTER TABLE m02.media_export_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE m02.media_export_items FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE m02.media_export_items FROM PUBLIC;
CREATE INDEX media_export_items_pending ON m02.media_export_items(job_id,ordinal)
  WHERE state='pending';

ALTER TABLE m02.media_export_artifacts
  ADD COLUMN part_number integer NOT NULL DEFAULT 0 CHECK (part_number >= 0),
  DROP CONSTRAINT media_export_artifacts_pkey,
  ADD PRIMARY KEY(job_id,part_number);

CREATE TABLE m02.media_export_part_checkpoints (
  job_id uuid NOT NULL REFERENCES m02.media_export_jobs(id) ON DELETE RESTRICT,
  part_number integer NOT NULL CHECK (part_number > 0),
  cursor_after bigint NOT NULL CHECK (cursor_after > 0),
  object_key uuid,
  byte_size bigint,
  sha256 text,
  exported_ids uuid[] NOT NULL,
  skipped_ids uuid[] NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(job_id,part_number),
  CHECK ((object_key IS NULL AND byte_size IS NULL AND sha256 IS NULL
      AND cardinality(exported_ids)=0)
    OR (object_key IS NOT NULL AND byte_size BETWEEN 1 AND 524288000
      AND sha256 ~ '^[a-f0-9]{64}$' AND cardinality(exported_ids) BETWEEN 1 AND 1000)),
  CHECK (cardinality(skipped_ids) <= 1000)
);
ALTER TABLE m02.media_export_part_checkpoints ENABLE ROW LEVEL SECURITY;
ALTER TABLE m02.media_export_part_checkpoints FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE m02.media_export_part_checkpoints FROM PUBLIC;

-- Relax the legacy array invariant while active and historical library jobs
-- are copied into normalized rows; the replacement invariant is added below.
ALTER TABLE m02.media_export_jobs
  DROP CONSTRAINT media_export_jobs_check,
  DROP CONSTRAINT media_export_jobs_check1,
  DROP CONSTRAINT media_export_jobs_album_item_count;

-- Preserve existing jobs and artifacts while moving their snapshots to rows.
INSERT INTO m02.media_export_items(job_id,ordinal,media_id)
SELECT j.id,u.ordinality,u.media_id
FROM m02.media_export_jobs j
CROSS JOIN LATERAL unnest(j.media_ids) WITH ORDINALITY AS u(media_id,ordinality)
WHERE j.scope='library'
  AND cardinality(j.media_ids)>0
ON CONFLICT (job_id,ordinal) DO NOTHING;
UPDATE m02.media_export_jobs j
SET item_count=(SELECT count(*) FROM m02.media_export_items i WHERE i.job_id=j.id),
    media_ids='{}'::uuid[],library_cursor=0
WHERE j.scope='library';
UPDATE m02.media_export_items i SET state='exported',part_number=0
FROM m02.media_export_artifacts f
WHERE f.job_id=i.job_id AND i.media_id=ANY(f.media_ids)
  AND (SELECT status FROM m02.media_export_jobs j WHERE j.id=i.job_id)='completed';
UPDATE m02.media_export_items i SET state='skipped',part_number=0
WHERE i.state='pending' AND (SELECT status FROM m02.media_export_jobs j WHERE j.id=i.job_id)
  IN ('completed','failed','cancelled');

ALTER TABLE m02.media_export_jobs
  ADD CONSTRAINT media_export_jobs_check CHECK (
    scope='library' OR item_count=cardinality(media_ids)
  ),
  ADD CONSTRAINT media_export_jobs_check1 CHECK (
    (scope='selection' AND album_id IS NULL AND item_count BETWEEN 1 AND 100
      AND cardinality(media_ids)=item_count)
    OR (scope='album' AND album_id IS NOT NULL AND item_count BETWEEN 1 AND 1000
      AND cardinality(media_ids)=item_count)
    OR (scope='library' AND album_id IS NULL AND item_count >= 0
      AND cardinality(media_ids)=0)
  ),
  ADD CONSTRAINT media_export_jobs_album_item_count
    CHECK (scope<>'album' OR item_count<=1000);

-- Upgrade request fingerprints for already queued library jobs so retries of
-- their original idempotency key continue to return the same job.
UPDATE app_internal.command_receipts r
SET request_hash=encode(sha256(convert_to(jsonb_build_array(
  j.scope,j.album_id,'{}'::uuid[],j.variant_choices
)::text,'UTF8')),'hex')
FROM m02.media_export_jobs j
WHERE j.id=r.result_ref AND j.scope='library' AND r.module='M02' AND r.action='media.export.request';

-- The six-argument export request remains the HTTP entry point. Library jobs
-- snapshot actor-authorized IDs to durable rows instead of building an array.
CREATE OR REPLACE FUNCTION app_internal.create_media_export_request(
  p_session_hash text,p_command uuid,p_scope text,p_album uuid,p_media_ids uuid[],p_variant_choices jsonb
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid;
  result uuid;
  selected_ids uuid[];
  normalized_choices jsonb;
  fingerprint text;
  snapshot_count bigint;
  prior app_internal.command_receipts%ROWTYPE;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_scope NOT IN ('selection','album','library')
    OR p_media_ids IS NULL OR p_variant_choices IS NULL
    OR jsonb_typeof(p_variant_choices)<>'array'
    OR jsonb_array_length(p_variant_choices)>1000 THEN
    RAISE EXCEPTION 'invalid media export request' USING ERRCODE='22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_variant_choices) choice
    WHERE jsonb_typeof(choice)<>'object' OR NOT (choice ?& ARRAY['mediaId','variantId'])
      OR EXISTS (SELECT 1 FROM jsonb_object_keys(choice) key WHERE key NOT IN ('mediaId','variantId'))
      OR jsonb_typeof(choice->'mediaId')<>'string' OR jsonb_typeof(choice->'variantId')<>'string'
      OR choice->>'mediaId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      OR choice->>'variantId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  ) OR (SELECT count(*) FROM jsonb_array_elements(p_variant_choices)) <>
       (SELECT count(DISTINCT (choice->>'mediaId')::uuid) FROM jsonb_array_elements(p_variant_choices) choice) THEN
    RAISE EXCEPTION 'invalid media export variant choices' USING ERRCODE='22023';
  END IF;
  SELECT coalesce(jsonb_object_agg(media_id::text,variant_id::text),'{}'::jsonb)
    INTO normalized_choices
  FROM (SELECT (choice->>'mediaId')::uuid media_id,(choice->>'variantId')::uuid variant_id
        FROM jsonb_array_elements(p_variant_choices) choice) c;

  PERFORM 1 FROM m10.accounts WHERE id=actor AND state='active' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM m10.sessions WHERE account_id=actor AND token_hash=p_session_hash
    AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501'; END IF;

  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command FOR UPDATE;
  IF FOUND THEN
    IF prior.module<>'M02' OR prior.action<>'media.export.request' THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='23505';
    END IF;
    SELECT j.id,j.media_ids INTO result,selected_ids FROM m02.media_export_jobs j
    WHERE j.id=prior.result_ref AND j.actor_id=actor AND j.scope=p_scope
      AND j.album_id IS NOT DISTINCT FROM p_album;
    IF NOT FOUND THEN RAISE EXCEPTION 'command conflict' USING ERRCODE='23505'; END IF;
    IF p_scope='library' THEN
      IF cardinality(p_media_ids)<>0 OR p_album IS NOT NULL OR jsonb_array_length(p_variant_choices)<>0 THEN
        RAISE EXCEPTION 'invalid library export request' USING ERRCODE='22023';
      END IF;
      selected_ids:='{}'::uuid[];
    ELSIF p_scope='selection' THEN
      IF (SELECT array_agg(x ORDER BY x) FROM unnest(p_media_ids) x) IS DISTINCT FROM selected_ids THEN
        RAISE EXCEPTION 'command conflict' USING ERRCODE='23505';
      END IF;
    ELSIF cardinality(p_media_ids)<>0 THEN
      RAISE EXCEPTION 'command conflict' USING ERRCODE='23505';
    END IF;
    fingerprint:=encode(sha256(convert_to(
      jsonb_build_array(p_scope,p_album,selected_ids,normalized_choices)::text,'UTF8'
    )),'hex');
    IF prior.request_hash<>fingerprint THEN RAISE EXCEPTION 'command conflict' USING ERRCODE='23505'; END IF;
    IF EXISTS (
      SELECT 1 FROM jsonb_each_text(normalized_choices) c(media_id,variant_id)
      WHERE NOT ((c.media_id::uuid)=ANY(selected_ids)
        AND app_internal.media_can_download_original(p_session_hash,c.media_id::uuid)
        AND EXISTS (SELECT 1 FROM m02.media_variants v JOIN app_internal.binary_objects b
          ON b.id=v.id AND b.purpose='variant'
          WHERE v.id=c.variant_id::uuid AND v.media_id=c.media_id::uuid AND v.state='ready'))
    ) THEN RAISE EXCEPTION 'media export variant unavailable' USING ERRCODE='42501'; END IF;
    RETURN result;
  END IF;

  IF p_scope='library' THEN
    IF p_album IS NOT NULL OR cardinality(p_media_ids)<>0 OR jsonb_array_length(p_variant_choices)<>0 THEN
      RAISE EXCEPTION 'invalid library export request' USING ERRCODE='22023';
    END IF;
    INSERT INTO m02.media_export_jobs(actor_id,scope,album_id,media_ids,item_count)
      VALUES(actor,'library',NULL,'{}'::uuid[],0) RETURNING id INTO result;
    INSERT INTO m02.media_export_items(job_id,ordinal,media_id)
    SELECT result,row_number() OVER (ORDER BY m.id),m.id
    FROM m02.media m JOIN m10.resources r ON r.id=m.id AND r.deleted_at IS NULL
    WHERE app_internal.media_actor_can_export(actor,m.id)
    ORDER BY m.id;
    SELECT count(*) INTO snapshot_count FROM m02.media_export_items WHERE job_id=result;
    UPDATE m02.media_export_jobs SET item_count=snapshot_count,
      status=CASE WHEN snapshot_count=0 THEN 'completed' ELSE status END,
      completed_at=CASE WHEN snapshot_count=0 THEN clock_timestamp() ELSE NULL END
      WHERE id=result;
    selected_ids:='{}'::uuid[];
    fingerprint:=encode(sha256(convert_to(
      jsonb_build_array(p_scope,p_album,'{}'::uuid[],normalized_choices)::text,'UTF8'
    )),'hex');
  ELSE
    result:=app_internal.create_media_export_request(
      p_session_hash,p_command,p_scope,p_album,p_media_ids
    );
    SELECT media_ids INTO selected_ids FROM m02.media_export_jobs WHERE id=result FOR UPDATE;
    IF EXISTS (
      SELECT 1 FROM jsonb_each_text(normalized_choices) c(media_id,variant_id)
      WHERE NOT ((c.media_id::uuid)=ANY(selected_ids)
        AND app_internal.media_can_download_original(p_session_hash,c.media_id::uuid)
        AND EXISTS (SELECT 1 FROM m02.media_variants v JOIN app_internal.binary_objects b
          ON b.id=v.id AND b.purpose='variant'
          WHERE v.id=c.variant_id::uuid AND v.media_id=c.media_id::uuid AND v.state='ready'))
    ) THEN RAISE EXCEPTION 'media export variant unavailable' USING ERRCODE='42501'; END IF;
    fingerprint:=encode(sha256(convert_to(
      jsonb_build_array(p_scope,p_album,selected_ids,normalized_choices)::text,'UTF8'
    )),'hex');
  END IF;

  UPDATE m02.media_export_jobs SET variant_choices=normalized_choices WHERE id=result;
  IF p_scope='library' THEN
    INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
      VALUES(actor,p_command,'M02','media.export.request',fingerprint,result);
    INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
      VALUES(gen_random_uuid(),actor,p_command,'M02','media.export.request',result);
    INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
      VALUES(gen_random_uuid(),actor,p_command,'M02',result,1,'media.export.requested');
  ELSE
    UPDATE app_internal.command_receipts SET request_hash=fingerprint
      WHERE actor_id=actor AND command_id=p_command;
  END IF;
  RETURN result;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.create_media_export_request(text,uuid,text,uuid,uuid[],jsonb) FROM PUBLIC;

DROP FUNCTION app_internal.record_media_export_progress(uuid,uuid,integer,integer);
CREATE FUNCTION app_internal.record_media_export_progress(
  p_job uuid,p_lease uuid,p_exported bigint,p_skipped bigint
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE requested bigint;
BEGIN
  SELECT item_count INTO requested FROM m02.media_export_jobs
    WHERE id=p_job AND status='processing' AND lease_token=p_lease
      AND lease_expires_at>clock_timestamp() FOR UPDATE;
  IF NOT FOUND OR p_exported IS NULL OR p_skipped IS NULL OR p_exported<0 OR p_skipped<0
    OR p_exported+p_skipped>requested THEN
    RAISE EXCEPTION 'media export lease unavailable' USING ERRCODE='42501';
  END IF;
  UPDATE m02.media_export_jobs SET exported_count=p_exported,skipped_count=p_skipped,
    lease_expires_at=clock_timestamp()+interval '120 seconds',updated_at=clock_timestamp()
    WHERE id=p_job;
  RETURN true;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.record_media_export_progress(uuid,uuid,bigint,bigint) FROM PUBLIC;

DROP FUNCTION app_internal.claim_media_export_job(integer);
CREATE FUNCTION app_internal.claim_media_export_job(p_lease_seconds integer DEFAULT 60)
RETURNS TABLE(job_id uuid,actor_id uuid,scope text,album_id uuid,media_ids uuid[],lease_token uuid,
              attempt_count integer,library_cursor bigint,next_part integer,item_count bigint,
              exported_count bigint,skipped_count bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF p_lease_seconds IS NULL OR p_lease_seconds NOT BETWEEN 15 AND 300 THEN
    RAISE EXCEPTION 'invalid export lease duration' USING ERRCODE='22023';
  END IF;
  RETURN QUERY
  WITH candidate AS (
    SELECT j.id FROM m02.media_export_jobs j
    WHERE j.status='queued' OR (j.status='processing' AND j.lease_expires_at<=clock_timestamp())
    ORDER BY j.created_at,j.id FOR UPDATE SKIP LOCKED LIMIT 1
  )
  UPDATE m02.media_export_jobs j
  SET status='processing',lease_token=gen_random_uuid(),
      lease_expires_at=clock_timestamp()+make_interval(secs=>p_lease_seconds),
      attempt_count=j.attempt_count+1,updated_at=clock_timestamp()
  FROM candidate c WHERE j.id=c.id
  RETURNING j.id,j.actor_id,j.scope,j.album_id,j.media_ids,j.lease_token,j.attempt_count,
    j.library_cursor,
    coalesce((SELECT max(cp.part_number)+1 FROM m02.media_export_part_checkpoints cp
              WHERE cp.job_id=j.id),1),j.item_count,j.exported_count,j.skipped_count;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.claim_media_export_job(integer) FROM PUBLIC;

CREATE FUNCTION app_internal.list_media_export_snapshot_page(
  p_job uuid,p_lease uuid,p_after bigint,p_limit integer
) RETURNS TABLE(ordinal bigint,media_id uuid)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF p_job IS NULL OR p_lease IS NULL OR p_after IS NULL OR p_after<0
     OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'invalid media export page' USING ERRCODE='22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM m02.media_export_jobs j WHERE j.id=p_job
      AND j.scope='library' AND j.status='processing' AND j.lease_token=p_lease
      AND j.lease_expires_at>clock_timestamp()) THEN
    RAISE EXCEPTION 'media export lease unavailable' USING ERRCODE='42501';
  END IF;
  RETURN QUERY SELECT i.ordinal,i.media_id FROM m02.media_export_items i
    WHERE i.job_id=p_job AND i.ordinal>p_after AND i.state='pending'
    ORDER BY i.ordinal LIMIT p_limit;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.list_media_export_snapshot_page(uuid,uuid,bigint,integer) FROM PUBLIC;

-- The source resolver remains the sole worker entry point for bytes. Library
-- items are bound to durable snapshot rows; selection/album still use arrays.
DROP FUNCTION app_internal.resolve_media_export_source(uuid,uuid,uuid);
CREATE FUNCTION app_internal.resolve_media_export_source(p_job uuid,p_lease uuid,p_media uuid)
RETURNS TABLE(binary_id uuid,bucket text,object_key uuid,byte_size bigint,sha256 text,
  original_name text,mime_type text,title text,album_title text,memory_date text,tags jsonb,source_variant_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT b.id,b.bucket,b.object_key,b.byte_size,b.sha256,m.original_name,
         coalesce(v.mime_type,m.mime_type),m.title,
         CASE WHEN j.scope='album' AND EXISTS (
           SELECT 1 FROM m10.resources ar WHERE ar.id=j.album_id AND ar.module='M02'
             AND ar.kind='album' AND ar.deleted_at IS NULL AND ar.access_mode='standard'
             AND (ar.owner_id=j.actor_id OR EXISTS (
               SELECT 1 FROM m10.resource_grants ag JOIN m10.couple_spaces s ON s.id=ag.space_id
               LEFT JOIN m10.space_disconnects d ON d.space_id=s.id
               WHERE ag.resource_id=ar.id AND ag.grantee_id=j.actor_id AND ag.revoked_at IS NULL
                 AND ag.role IN ('viewer','commenter','editor')
                 AND (s.state='active' OR (s.state IN ('disconnecting','frozen')
                   AND d.processing_until>statement_timestamp()))
             ))
         ) THEN (SELECT a.title FROM m02.album a WHERE a.id=j.album_id) END,
         CASE WHEN m.memory_date IS NULL THEN NULL ELSE to_char(m.memory_date,'YYYY-MM-DD') END,
         coalesce((SELECT jsonb_agg(jsonb_build_object('id',t.id,'value',t.value)
           ORDER BY t.value COLLATE "C",t.id) FROM m02.media_tags mt JOIN m02.tags t ON t.id=mt.tag_id
           WHERE mt.media_id=m.id),'[]'::jsonb),requested.variant_id
  FROM m02.media_export_jobs j
  JOIN m10.accounts account ON account.id=j.actor_id AND account.state='active'
  JOIN m10.resources r ON r.id=p_media AND r.module='M02' AND r.kind='media'
    AND r.deleted_at IS NULL AND r.access_mode='standard'
  JOIN m02.media m ON m.id=r.id
  LEFT JOIN m02.media_copy_sources copy ON copy.copy_id=m.id
  LEFT JOIN LATERAL (SELECT (j.variant_choices->>p_media::text)::uuid variant_id) requested ON true
  LEFT JOIN m02.media_variants v ON v.id=requested.variant_id AND v.media_id=m.id AND v.state='ready'
  JOIN app_internal.binary_objects b ON (
    (requested.variant_id IS NULL AND b.purpose='original' AND (b.resource_id=m.id OR b.id=copy.binary_id))
    OR (requested.variant_id IS NOT NULL AND v.id IS NOT NULL AND b.id=requested.variant_id AND b.purpose='variant')
  )
  WHERE j.id=p_job AND j.status='processing' AND j.lease_token=p_lease
    AND j.lease_expires_at>clock_timestamp()
    AND ((j.scope='library' AND EXISTS (SELECT 1 FROM m02.media_export_items i
          WHERE i.job_id=j.id AND i.media_id=p_media))
      OR (j.scope<>'library' AND p_media=ANY(j.media_ids)))
    AND app_internal.media_actor_can_export(j.actor_id,m.id)
    AND (requested.variant_id IS NULL OR EXISTS (SELECT 1 FROM app_internal.binary_objects vb
      WHERE vb.id=requested.variant_id AND vb.resource_id=m.id AND vb.purpose='variant'))
  ORDER BY b.created_at DESC,b.id DESC LIMIT 1;
$fn$;
REVOKE ALL ON FUNCTION app_internal.resolve_media_export_source(uuid,uuid,uuid) FROM PUBLIC;

CREATE FUNCTION app_internal.complete_media_export_library_part(
  p_job uuid,p_lease uuid,p_part integer,p_object uuid,p_byte_size bigint,p_sha256 text,
  p_exported_ids uuid[],p_skipped_ids uuid[],p_cursor bigint,p_expires timestamptz
) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  current_job m02.media_export_jobs%ROWTYPE;
  prior m02.media_export_part_checkpoints%ROWTYPE;
  expected_count bigint;
  current_part integer;
BEGIN
  IF p_job IS NULL OR p_lease IS NULL OR p_part IS NULL OR p_part<1
    OR p_exported_ids IS NULL OR p_skipped_ids IS NULL OR p_cursor IS NULL
    OR cardinality(p_exported_ids)>1000 OR cardinality(p_skipped_ids)>1000
    OR array_position(p_exported_ids,NULL) IS NOT NULL OR array_position(p_skipped_ids,NULL) IS NOT NULL
    OR cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_exported_ids) x))<>cardinality(p_exported_ids)
    OR cardinality(ARRAY(SELECT DISTINCT x FROM unnest(p_skipped_ids) x))<>cardinality(p_skipped_ids)
    OR p_exported_ids && p_skipped_ids
    OR p_expires IS NULL OR p_expires<=clock_timestamp()
    OR p_expires>clock_timestamp()+interval '24 hours'
    OR (cardinality(p_exported_ids)=0 AND (p_object IS NOT NULL OR p_byte_size IS NOT NULL OR p_sha256 IS NOT NULL))
    OR (cardinality(p_exported_ids)>0 AND (p_object IS NULL OR p_byte_size NOT BETWEEN 1 AND 524288000
      OR p_sha256 IS NULL OR p_sha256 !~ '^[a-f0-9]{64}$')) THEN
    RAISE EXCEPTION 'invalid media export part' USING ERRCODE='22023';
  END IF;
  SELECT * INTO current_job FROM m02.media_export_jobs WHERE id=p_job FOR UPDATE;
  IF NOT FOUND OR current_job.scope<>'library' THEN
    RAISE EXCEPTION 'media export unavailable' USING ERRCODE='42501';
  END IF;
  SELECT * INTO prior FROM m02.media_export_part_checkpoints
    WHERE job_id=p_job AND part_number=p_part;
  IF FOUND THEN
    RETURN prior.cursor_after=p_cursor AND prior.object_key IS NOT DISTINCT FROM p_object
      AND prior.byte_size IS NOT DISTINCT FROM p_byte_size AND prior.sha256 IS NOT DISTINCT FROM p_sha256
      AND prior.exported_ids=p_exported_ids AND prior.skipped_ids=p_skipped_ids;
  END IF;
  IF current_job.status<>'processing' OR current_job.lease_token<>p_lease
    OR current_job.lease_expires_at<=clock_timestamp()
    OR p_cursor<=current_job.library_cursor OR p_cursor>current_job.item_count THEN
    RAISE EXCEPTION 'media export lease unavailable' USING ERRCODE='42501';
  END IF;
  SELECT coalesce(max(part_number),0)+1 INTO current_part
    FROM m02.media_export_part_checkpoints WHERE job_id=p_job;
  IF current_part<>p_part THEN RAISE EXCEPTION 'media export part order conflict' USING ERRCODE='23505'; END IF;
  SELECT count(*) INTO expected_count FROM m02.media_export_items i
    WHERE i.job_id=p_job AND i.ordinal>current_job.library_cursor AND i.ordinal<=p_cursor AND i.state='pending';
  IF expected_count<>cardinality(p_exported_ids)+cardinality(p_skipped_ids)
    OR (SELECT count(*) FROM m02.media_export_items i WHERE i.job_id=p_job
      AND i.ordinal>current_job.library_cursor AND i.ordinal<=p_cursor AND i.state='pending'
      AND (i.media_id=ANY(p_exported_ids) OR i.media_id=ANY(p_skipped_ids)))<>expected_count THEN
    RAISE EXCEPTION 'media export snapshot page mismatch' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(p_exported_ids) x
      WHERE NOT app_internal.media_actor_can_export(current_job.actor_id,x)) THEN
    RAISE EXCEPTION 'media export authorization changed' USING ERRCODE='42501';
  END IF;
  INSERT INTO m02.media_export_part_checkpoints(job_id,part_number,cursor_after,object_key,byte_size,
    sha256,exported_ids,skipped_ids)
  VALUES(p_job,p_part,p_cursor,p_object,p_byte_size,p_sha256,p_exported_ids,p_skipped_ids);
  IF cardinality(p_exported_ids)>0 THEN
    INSERT INTO m02.media_export_artifacts(job_id,part_number,bucket,object_key,byte_size,sha256,media_ids,expires_at)
      VALUES(p_job,p_part,'media-exports',p_object,p_byte_size,p_sha256,p_exported_ids,p_expires);
  END IF;
  UPDATE m02.media_export_items SET state='exported',part_number=p_part
    WHERE job_id=p_job AND media_id=ANY(p_exported_ids) AND state='pending';
  UPDATE m02.media_export_items SET state='skipped',part_number=p_part
    WHERE job_id=p_job AND media_id=ANY(p_skipped_ids) AND state='pending';
  UPDATE m02.media_export_jobs j SET library_cursor=p_cursor,
    exported_count=(SELECT count(*) FROM m02.media_export_items i WHERE i.job_id=p_job AND i.state='exported'),
    skipped_count=(SELECT count(*) FROM m02.media_export_items i WHERE i.job_id=p_job AND i.state='skipped'),
    status=CASE WHEN NOT EXISTS (SELECT 1 FROM m02.media_export_items i
      WHERE i.job_id=p_job AND i.state='pending') THEN 'completed' ELSE 'processing' END,
    completed_at=CASE WHEN NOT EXISTS (SELECT 1 FROM m02.media_export_items i
      WHERE i.job_id=p_job AND i.state='pending') THEN clock_timestamp() ELSE NULL END,
    lease_token=CASE WHEN NOT EXISTS (SELECT 1 FROM m02.media_export_items i
      WHERE i.job_id=p_job AND i.state='pending') THEN NULL ELSE p_lease END,
    lease_expires_at=CASE WHEN NOT EXISTS (SELECT 1 FROM m02.media_export_items i
      WHERE i.job_id=p_job AND i.state='pending') THEN NULL ELSE clock_timestamp()+interval '120 seconds' END,
    updated_at=clock_timestamp() WHERE j.id=p_job;
  RETURN true;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.complete_media_export_library_part(uuid,uuid,integer,uuid,bigint,text,uuid[],uuid[],bigint,timestamptz) FROM PUBLIC;

CREATE FUNCTION app_internal.read_media_export_artifact_part(
  p_session_hash text,p_job uuid,p_part integer
) RETURNS TABLE(bucket text,object_key uuid,byte_size bigint,sha256 text,expires_at timestamptz,
  exported_count bigint,skipped_count bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT f.bucket,f.object_key,f.byte_size,f.sha256,f.expires_at,j.exported_count,j.skipped_count
  FROM m02.media_export_jobs j JOIN m02.media_export_artifacts f ON f.job_id=j.id
  JOIN m10.accounts a ON a.id=j.actor_id AND a.state='active'
  WHERE j.id=p_job AND j.scope='library' AND j.actor_id=app_internal.session_actor(p_session_hash)
    AND j.status='completed' AND f.part_number=p_part AND f.expires_at>clock_timestamp()
    AND NOT EXISTS (SELECT 1 FROM unnest(f.media_ids) x
      WHERE NOT app_internal.media_can_download_original(p_session_hash,x))
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_media_export_artifact_part(text,uuid,integer) FROM PUBLIC;

DROP FUNCTION app_internal.read_media_export_artifact(text,uuid);
CREATE FUNCTION app_internal.read_media_export_artifact(p_session_hash text,p_job uuid)
RETURNS TABLE(bucket text,object_key uuid,byte_size bigint,sha256 text,expires_at timestamptz,
  exported_count bigint,skipped_count bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT f.bucket,f.object_key,f.byte_size,f.sha256,f.expires_at,j.exported_count,j.skipped_count
  FROM m02.media_export_jobs j JOIN m02.media_export_artifacts f ON f.job_id=j.id AND f.part_number=0
  JOIN m10.accounts a ON a.id=j.actor_id AND a.state='active'
  WHERE j.id=p_job AND j.actor_id=app_internal.session_actor(p_session_hash)
    AND j.status='completed' AND f.expires_at>clock_timestamp()
    AND (j.scope<>'album' OR app_internal.can_read_resource(p_session_hash,j.album_id))
    AND NOT EXISTS (SELECT 1 FROM unnest(f.media_ids) x
      WHERE NOT app_internal.media_can_download_original(p_session_hash,x))
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_media_export_artifact(text,uuid) FROM PUBLIC;

DROP FUNCTION app_internal.list_media_export_progress(text);
CREATE FUNCTION app_internal.list_media_export_progress(p_session_hash text)
RETURNS TABLE(id uuid,scope text,status text,item_count bigint,exported_count bigint,skipped_count bigint,
  created_at timestamptz,completed_at timestamptz,expires_at timestamptz,parts jsonb)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT j.id,j.scope,
    CASE WHEN j.status='completed' AND j.exported_count>0 AND NOT EXISTS (
      SELECT 1 FROM m02.media_export_artifacts live WHERE live.job_id=j.id
        AND live.expires_at>statement_timestamp()) THEN 'expired' ELSE j.status END,
    j.item_count,j.exported_count,j.skipped_count,j.created_at,j.completed_at,
    max(f.expires_at),
    coalesce(jsonb_agg(jsonb_build_object('partNumber',f.part_number,'expiresAt',f.expires_at)
      ORDER BY f.part_number) FILTER (WHERE f.job_id IS NOT NULL),'[]'::jsonb)
  FROM m02.media_export_jobs j LEFT JOIN m02.media_export_artifacts f ON f.job_id=j.id
  WHERE j.actor_id=app_internal.session_actor(p_session_hash)
  GROUP BY j.id ORDER BY j.created_at DESC,j.id DESC LIMIT 50;
$fn$;
REVOKE ALL ON FUNCTION app_internal.list_media_export_progress(text) FROM PUBLIC;

DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.create_media_export_request(text,uuid,text,uuid,uuid[]) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.create_media_export_request(text,uuid,text,uuid,uuid[],jsonb) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.claim_media_export_job(integer) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.record_media_export_progress(uuid,uuid,bigint,bigint) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.list_media_export_snapshot_page(uuid,uuid,bigint,integer) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.resolve_media_export_source(uuid,uuid,uuid) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.complete_media_export_library_part(uuid,uuid,integer,uuid,bigint,text,uuid[],uuid[],bigint,timestamptz) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.read_media_export_artifact_part(text,uuid,integer) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.read_media_export_artifact(text,uuid) TO ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.list_media_export_progress(text) TO ourspace_runtime;
  END IF;
END;
$grant$;
