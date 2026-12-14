-- M01 DI-02: version Diary mood/tag metadata with the entry body.
ALTER TABLE photobooks.diary_entries
  ADD COLUMN mood text CHECK (mood IS NULL OR length(mood) <= 200),
  ADD COLUMN tags text[] NOT NULL DEFAULT '{}',
  ADD CONSTRAINT diary_entries_tags_count_check
    CHECK (cardinality(tags) <= 30 AND array_position(tags, NULL) IS NULL);

CREATE FUNCTION app_internal.list_diary_entries_editor_page(
  p_session_hash text,
  p_before_event_date date,
  p_before_id uuid,
  p_page_size integer
)
RETURNS TABLE(
  id uuid,event_date date,title text,body text,mood text,tags text[],status text,
  published_at timestamptz,created_at timestamptz,updated_at timestamptz,version bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid;
BEGIN
  IF p_page_size IS NULL OR p_page_size<1 OR p_page_size>100
    OR ((p_before_event_date IS NULL)<>(p_before_id IS NULL)) THEN
    RAISE EXCEPTION 'invalid Diary page cursor' USING ERRCODE='22023';
  END IF;
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN RETURN; END IF;
  RETURN QUERY
    SELECT e.id,e.event_date,e.title,e.body,e.mood,e.tags,e.status,e.published_at,
      e.created_at,e.updated_at,e.version
    FROM photobooks.diary_entries e JOIN account_platform.resources r ON r.id=e.id
    WHERE r.owner_id=actor AND r.module='M01' AND r.kind='diary_entry'
      AND r.deleted_at IS NULL
      AND (p_before_id IS NULL OR (e.event_date,e.id)<(p_before_event_date,p_before_id))
    ORDER BY e.event_date DESC,e.id DESC
    LIMIT p_page_size+1;
END
$function$;

CREATE FUNCTION app_internal.read_diary_entry_editor(
  p_session_hash text,p_entry_id uuid
)
RETURNS TABLE(
  id uuid,event_date date,title text,body text,mood text,tags text[],status text,
  published_at timestamptz,created_at timestamptz,updated_at timestamptz,version bigint
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT e.id,e.event_date,e.title,e.body,e.mood,e.tags,e.status,e.published_at,
    e.created_at,e.updated_at,e.version
  FROM photobooks.diary_entries e
  JOIN account_platform.resources r ON r.id=e.id
  WHERE e.id=p_entry_id AND r.owner_id=app_internal.session_actor(p_session_hash)
    AND r.module='M01' AND r.kind='diary_entry' AND r.deleted_at IS NULL
$function$;

CREATE FUNCTION app_internal.create_diary_entry_with_metadata(
  p_session_hash text,p_command uuid,p_event_date date,p_title text,p_body text,
  p_mood text,p_tags text[]
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  entry_id uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  normalized_tags text[];
  normalized_mood text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_event_date IS NULL
    OR (p_title IS NOT NULL AND length(p_title)>300)
    OR p_body IS NULL OR length(p_body)>20000
    OR (p_mood IS NOT NULL AND length(btrim(p_mood))>200)
    OR p_tags IS NULL OR cardinality(p_tags)>30
    OR EXISTS (
      SELECT 1 FROM unnest(p_tags) AS item(tag)
      WHERE tag IS NULL OR btrim(tag)='' OR length(btrim(tag))>100
    )
    OR (SELECT count(DISTINCT lower(btrim(tag))) FROM unnest(p_tags) AS item(tag))
      <> cardinality(p_tags) THEN
    RAISE EXCEPTION 'invalid Diary authoring fields' USING ERRCODE='22023';
  END IF;
  normalized_mood:=nullif(btrim(p_mood),'');
  SELECT coalesce(array_agg(btrim(tag) ORDER BY ordinality),'{}'::text[])
    INTO normalized_tags FROM unnest(p_tags) WITH ORDINALITY AS item(tag,ordinality);
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_event_date,nullif(btrim(p_title),''),p_body,normalized_mood,normalized_tags
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'diary.entry.create'
      OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'Diary entry command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;
  entry_id:=gen_random_uuid();
  INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode)
    VALUES(entry_id,'M01','diary_entry',actor,'standard');
  INSERT INTO photobooks.diary_entries(id,owner_id,event_date,title,body,mood,tags)
    VALUES(entry_id,actor,p_event_date,nullif(btrim(p_title),''),p_body,
      normalized_mood,normalized_tags);
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','diary.entry.create',fingerprint,entry_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','diary.entry.create',entry_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',entry_id,1,'diary.entry.created');
  RETURN entry_id;
END
$function$;

CREATE FUNCTION app_internal.update_diary_entry_with_metadata(
  p_session_hash text,p_command uuid,p_entry_id uuid,p_expected_version bigint,
  p_event_date date,p_title text,p_body text,p_mood text,p_tags text[]
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  current_entry photobooks.diary_entries%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  next_version bigint;
  normalized_tags text[];
  normalized_mood text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_entry_id IS NULL
    OR p_expected_version IS NULL OR p_expected_version<1 OR p_event_date IS NULL
    OR (p_title IS NOT NULL AND length(p_title)>300)
    OR p_body IS NULL OR length(p_body)>20000
    OR (p_mood IS NOT NULL AND length(btrim(p_mood))>200)
    OR p_tags IS NULL OR cardinality(p_tags)>30
    OR EXISTS (
      SELECT 1 FROM unnest(p_tags) AS item(tag)
      WHERE tag IS NULL OR btrim(tag)='' OR length(btrim(tag))>100
    )
    OR (SELECT count(DISTINCT lower(btrim(tag))) FROM unnest(p_tags) AS item(tag))
      <> cardinality(p_tags) THEN
    RAISE EXCEPTION 'invalid Diary authoring fields' USING ERRCODE='22023';
  END IF;
  normalized_mood:=nullif(btrim(p_mood),'');
  SELECT coalesce(array_agg(btrim(tag) ORDER BY ordinality),'{}'::text[])
    INTO normalized_tags FROM unnest(p_tags) WITH ORDINALITY AS item(tag,ordinality);
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_entry_id,p_expected_version,p_event_date,nullif(btrim(p_title),''),p_body,
    normalized_mood,normalized_tags
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'diary.entry.update'
      OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'Diary update command conflict' USING ERRCODE='22023';
    END IF;
    RETURN p_expected_version+1;
  END IF;
  SELECT e.* INTO current_entry
    FROM photobooks.diary_entries e
    JOIN account_platform.resources r ON r.id=e.id
    WHERE e.id=p_entry_id AND e.owner_id=actor AND r.owner_id=actor
      AND r.module='M01' AND r.kind='diary_entry' AND r.deleted_at IS NULL
    FOR UPDATE OF e,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'Diary entry denied' USING ERRCODE='42501'; END IF;
  IF current_entry.version IS DISTINCT FROM p_expected_version THEN
    RAISE EXCEPTION 'Diary version conflict' USING ERRCODE='40001';
  END IF;
  IF current_entry.status IN ('archived','trashed') THEN
    RAISE EXCEPTION 'Diary entry is not editable' USING ERRCODE='22023';
  END IF;
  UPDATE photobooks.diary_entries
    SET event_date=p_event_date,title=nullif(btrim(p_title),''),body=p_body,
      mood=normalized_mood,tags=normalized_tags,
      updated_at=clock_timestamp(),version=version+1
    WHERE id=p_entry_id RETURNING version INTO next_version;
  UPDATE account_platform.resources SET version=version+1 WHERE id=p_entry_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','diary.entry.update',fingerprint,p_entry_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','diary.entry.update',p_entry_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_entry_id,next_version,'diary.entry.updated');
  RETURN next_version;
END
$function$;

REVOKE ALL ON FUNCTION app_internal.list_diary_entries_editor_page(text,date,uuid,integer),
  app_internal.read_diary_entry_editor(text,uuid),
  app_internal.create_diary_entry_with_metadata(text,uuid,date,text,text,text,text[]),
  app_internal.update_diary_entry_with_metadata(text,uuid,uuid,bigint,date,text,text,text,text[])
  FROM PUBLIC;

DO $runtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.list_diary_entries_editor_page(text,date,uuid,integer),
      app_internal.read_diary_entry_editor(text,uuid),
      app_internal.create_diary_entry_with_metadata(text,uuid,date,text,text,text,text[]),
      app_internal.update_diary_entry_with_metadata(text,uuid,uuid,bigint,date,text,text,text,text[])
      TO ourspace_runtime;
  END IF;
END;
$runtime$;
