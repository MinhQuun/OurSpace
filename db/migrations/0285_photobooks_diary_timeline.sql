-- Owner-only previous versions. Store the server-side prior version, never
-- a client-provided snapshot. Media remains governed by M02.
ALTER TABLE photobooks.diary_entries ADD COLUMN place_label text
  CHECK (place_label IS NULL OR length(btrim(place_label)) BETWEEN 1 AND 200),
  ADD COLUMN archived_publication timestamptz,
  ADD COLUMN trash_previous_status text CHECK (trash_previous_status IN ('draft','published','archived'));

CREATE TABLE photobooks.diary_entry_history (
  entry_id uuid NOT NULL REFERENCES photobooks.diary_entries(id) ON DELETE CASCADE,
  version bigint NOT NULL,
  event_date date NOT NULL,
  title text,
  body text NOT NULL,
  mood text,
  tags text[] NOT NULL,
  place_label text,
  status text NOT NULL,
  updated_at timestamptz NOT NULL,
  PRIMARY KEY(entry_id,version)
);
ALTER TABLE photobooks.diary_entry_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE photobooks.diary_entry_history FORCE ROW LEVEL SECURITY;
REVOKE ALL ON photobooks.diary_entry_history FROM PUBLIC,ourspace_runtime;

CREATE FUNCTION app_internal.retain_diary_entry_version()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  IF NEW.version>OLD.version THEN
    INSERT INTO photobooks.diary_entry_history(entry_id,version,event_date,title,body,mood,tags,place_label,status,updated_at)
      VALUES(OLD.id,OLD.version,OLD.event_date,OLD.title,OLD.body,OLD.mood,OLD.tags,OLD.place_label,OLD.status,OLD.updated_at);
  END IF;
  RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.retain_diary_entry_version() FROM PUBLIC,ourspace_runtime;
CREATE TRIGGER diary_entries_retain_version BEFORE UPDATE ON photobooks.diary_entries
  FOR EACH ROW EXECUTE FUNCTION app_internal.retain_diary_entry_version();

CREATE FUNCTION app_internal.read_diary_history(p_session_hash text,p_entry uuid,p_before bigint)
RETURNS SETOF jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT jsonb_build_object('version',h.version,'eventDate',h.event_date,'updatedAt',h.updated_at,
    'title',h.title,'body',h.body,'mood',h.mood,'tags',h.tags,'place',h.place_label,'status',h.status)
  FROM photobooks.diary_entry_history h JOIN photobooks.diary_entries e ON e.id=h.entry_id
  JOIN account_platform.resources r ON r.id=e.id AND r.owner_id=e.owner_id
  WHERE e.id=p_entry AND e.owner_id=app_internal.session_actor(p_session_hash)
    AND r.kind='diary_entry' AND r.module='M01' AND r.access_mode='standard'
    AND r.deleted_at IS NULL AND e.status<>'trashed' AND (p_before IS NULL OR h.version<p_before)
  ORDER BY h.version DESC LIMIT 11
$fn$;
REVOKE ALL ON FUNCTION app_internal.read_diary_history(text,uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.read_diary_history(text,uuid,bigint) TO ourspace_runtime;


-- DI-01 and DI-03. Keep the existing editor endpoints owner-only.
-- This separate projection filters object access before pagination.
CREATE FUNCTION app_internal.browse_diary(p_session_hash text,p_filter jsonb)
RETURNS SETOF jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_session_hash);
  target uuid:=(p_filter->>'entryId')::uuid;
  first_day date:=(p_filter->>'from')::date;
  last_day date:=(p_filter->>'to')::date;
  sort_order text:=coalesce(p_filter->>'sort','event');
  desired_status text:=coalesce(p_filter->>'status','active');
  author text:=coalesce(p_filter->>'author','all');
  access_filter text:=coalesce(p_filter->>'access','all');
  cursor_instant timestamptz:=(p_filter->>'before')::timestamptz;
  cursor_id uuid:=(p_filter->>'beforeId')::uuid;
  partner_space uuid;
BEGIN
  IF actor IS NULL THEN RETURN; END IF;
  IF p_filter IS NULL OR jsonb_typeof(p_filter)<>'object'
    OR p_filter-ARRAY['entryId','from','to','sort','status','author','access','before','beforeId','query','mood','tag','place']<>'{}'::jsonb
    OR (cursor_instant IS NULL)<>(cursor_id IS NULL) OR first_day>last_day
    OR sort_order NOT IN ('event','created') OR author NOT IN ('all','mine','partner')
    OR access_filter NOT IN ('all','private','shared')
    OR desired_status NOT IN ('active','draft','published','archived','trashed')
    OR length(p_filter::text)>4000 THEN
    RAISE EXCEPTION 'Invalid Diary filters' USING ERRCODE='22023';
  END IF;
  SELECT s.id INTO partner_space FROM account_platform.couple_spaces s
    JOIN account_platform.couple_memberships mine ON mine.space_id=s.id AND mine.account_id=actor
    JOIN account_platform.couple_memberships peer ON peer.space_id=s.id AND peer.account_id<>actor
    JOIN account_platform.accounts a ON a.id=peer.account_id AND a.state='active'
    WHERE s.state='active' ORDER BY s.id LIMIT 1;

  RETURN QUERY
    WITH permitted AS MATERIALIZED (
      SELECT e.*, e.owner_id=actor AS mine, grants.is_shared,
        CASE WHEN sort_order='created' THEN e.created_at ELSE e.event_date::timestamp AT TIME ZONE 'UTC' END AS sort_key
      FROM photobooks.diary_entries e
      JOIN account_platform.resources r ON r.id=e.id AND r.owner_id=e.owner_id
      CROSS JOIN LATERAL (SELECT EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id AND s.state='active'
        WHERE g.resource_id=e.id AND g.revoked_at IS NULL AND g.role IN ('viewer','commenter','editor')
          AND (e.owner_id=actor OR g.grantee_id=actor)
      ) AS is_shared) grants
      WHERE (target IS NULL OR target=e.id) AND r.kind='diary_entry' AND r.module='M01' AND r.access_mode='standard'
        AND ((r.deleted_at IS NULL AND e.status<>'trashed' AND (
          e.owner_id=actor OR (e.status='published' AND grants.is_shared AND app_internal.can_read_resource(p_session_hash,e.id))
        )) OR (e.owner_id=actor AND e.status='trashed' AND r.deleted_at IS NOT NULL
          AND desired_status='trashed' AND EXISTS (
            SELECT 1 FROM account_platform.trashed_items t WHERE t.source_id=e.id AND t.owner_id=actor
              AND t.source_module='M01' AND t.source_type='diary_entry' AND t.state='trashed'
              AND t.expires_at>statement_timestamp()
          )))
    ), matched AS (
      SELECT p.* FROM permitted p
      WHERE (target IS NOT NULL OR CASE WHEN desired_status='active' THEN p.status IN ('draft','published') ELSE desired_status=p.status END)
        AND (author='all' OR p.mine=(author='mine'))
        AND (access_filter='all' OR p.is_shared=(access_filter='shared'))
        AND (first_day IS NULL OR p.event_date>=first_day) AND (last_day IS NULL OR p.event_date<=last_day)
        AND (NOT p_filter?'query' OR strpos(lower(concat_ws(' ',p.title,p.body,p.mood,p.place_label,array_to_string(p.tags,' '))),lower(p_filter->>'query'))>0)
        AND (NOT p_filter?'mood' OR lower(p.mood)=lower(p_filter->>'mood'))
        AND (NOT p_filter?'tag' OR EXISTS (SELECT 1 FROM unnest(p.tags) tag WHERE lower(tag)=lower(p_filter->>'tag')))
        AND (NOT p_filter?'place' OR strpos(lower(p.place_label),lower(p_filter->>'place'))>0)
        AND (cursor_id IS NULL OR (p.sort_key,p.id)<(cursor_instant,cursor_id))
      ORDER BY p.sort_key DESC,p.id DESC LIMIT 26
    )
    SELECT jsonb_build_object(
      'id',p.id,'eventDate',p.event_date,'createdAt',p.created_at,'updatedAt',p.updated_at,'version',p.version,
      'place',p.place_label,'title',p.title,'body',CASE WHEN target IS NULL THEN left(p.body,220) ELSE p.body END,
      'mood',p.mood,'tags',p.tags,'status',p.status,'mine',p.mine,'shared',p.is_shared,'sortKey',p.sort_key,
      'shareSpace',CASE WHEN p.mine AND target IS NOT NULL AND p.status='published' AND NOT p.is_shared THEN partner_space END,
      'media',coalesce((
        SELECT jsonb_agg(jsonb_build_object('id',visible.media_id,'variantId',visible.variant_id,'title',visible.title,'type',visible.mime_type)
          ORDER BY visible.created_at,visible.id)
        FROM (
          SELECT u.id,u.media_id,u.variant_id,m.title,m.mime_type,u.created_at
          FROM media_library.media_usage_links u JOIN media_library.media m ON m.id=u.media_id
          WHERE p.status<>'trashed' AND u.consumer_module='M01' AND u.consumer_resource_id=p.id
            AND u.placement_id=p.id AND u.usage_type='diary_entry' AND u.revoked_at IS NULL
            AND app_internal.can_read_resource(p_session_hash,m.id)
            AND (u.variant_id IS NULL OR EXISTS (
              SELECT 1 FROM media_library.media_variants v WHERE v.media_id=m.id AND v.id=u.variant_id AND v.state='ready'))
          ORDER BY u.created_at,u.id LIMIT CASE WHEN target IS NULL THEN 1 ELSE NULL END
        ) visible
      ),'[]'::jsonb)
    ) FROM matched p ORDER BY p.sort_key DESC,p.id DESC;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.browse_diary(text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.browse_diary(text,jsonb) TO ourspace_runtime;

-- Integrate with the existing Trash Center. Keep the current platform expiry.
CREATE FUNCTION app_internal.apply_diary_trash_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  revision bigint;
  cmd uuid:=gen_random_uuid();
BEGIN
  IF OLD.source_module<>'M01' OR OLD.source_type<>'diary_entry' OR OLD.state=NEW.state
    OR (OLD.state='restored' AND NEW.state='purged') THEN RETURN NEW; END IF;
  IF OLD.state<>'trashed' OR NEW.state NOT IN ('restored','purged') THEN
    RAISE EXCEPTION 'Invalid Diary trash transition' USING ERRCODE='23505';
  END IF;
  SELECT e.version INTO revision FROM photobooks.diary_entries e
    JOIN account_platform.resources r ON r.id=e.id AND r.owner_id=e.owner_id
    WHERE e.id=OLD.source_id AND e.owner_id=OLD.owner_id AND e.status='trashed'
      AND e.trash_previous_status IS NOT NULL AND r.deleted_at IS NOT NULL
      AND r.module='M01' AND r.kind='diary_entry' FOR UPDATE OF r,e;
  IF NOT FOUND THEN RAISE EXCEPTION 'Diary source unavailable' USING ERRCODE='23505'; END IF;
  IF NEW.state='restored' THEN
    IF OLD.expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'Restore expired' USING ERRCODE='23505'; END IF;
    UPDATE account_platform.resources SET deleted_at=NULL WHERE id=OLD.source_id;
    UPDATE photobooks.diary_entries SET status=trash_previous_status,trash_previous_status=NULL,
      published_at=CASE WHEN trash_previous_status='published' THEN archived_publication END,
      archived_publication=CASE WHEN trash_previous_status='archived' THEN archived_publication END,
      version=version+1,updated_at=clock_timestamp() WHERE id=OLD.source_id;
  ELSE
    IF OLD.expires_at>clock_timestamp() THEN RAISE EXCEPTION 'Diary still recoverable' USING ERRCODE='23505'; END IF;
    UPDATE media_library.media_usage_links SET revoked_at=clock_timestamp()
      WHERE consumer_module='M01' AND consumer_resource_id=OLD.source_id AND usage_type='diary_entry' AND revoked_at IS NULL;
    DELETE FROM photobooks.diary_entries WHERE id=OLD.source_id;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(OLD.owner_id,cmd,'M01','diary.trash.'||NEW.state,
      encode(sha256(convert_to(jsonb_build_array(OLD.id,NEW.state)::text,'UTF8')),'hex'),OLD.source_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),OLD.owner_id,cmd,'M01','diary.trash.'||NEW.state,OLD.source_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),OLD.owner_id,cmd,'M01',OLD.source_id,revision+1,'diary.trash.'||NEW.state);
  RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.apply_diary_trash_transition() FROM PUBLIC,ourspace_runtime;
CREATE TRIGGER trashed_items_apply_diary_transition AFTER UPDATE OF state ON account_platform.trashed_items
  FOR EACH ROW WHEN (OLD.source_module='M01' AND OLD.source_type='diary_entry')
  EXECUTE FUNCTION app_internal.apply_diary_trash_transition();

CREATE FUNCTION app_internal.change_diary_access(
  p_session_hash text,p_command uuid,p_entry uuid,p_expected bigint,p_action text,
  p_space uuid,p_place text,p_confirmed boolean
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid:=app_internal.session_actor(p_session_hash);
  recipient uuid;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  entry photobooks.diary_entries%ROWTYPE;
  expiry timestamptz;
  item uuid;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'Session denied' USING ERRCODE='42501'; END IF;
  IF p_entry IS NULL OR p_command IS NULL OR p_expected IS NULL OR p_expected<1 OR p_action IS NULL
    OR p_action NOT IN ('share','revoke','archive','unarchive','trash','restore','place')
    OR p_confirmed IS DISTINCT FROM true OR ((p_action='share')<>(p_space IS NOT NULL))
    OR (p_place IS NOT NULL AND (p_action<>'place' OR length(p_place)>200)) THEN
    RAISE EXCEPTION 'Invalid Diary action' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_entry,p_expected,p_action,p_space,p_place)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'diary.entry.'||p_action OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'Diary action conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;
  IF p_action='share' THEN
    IF app_internal.lock_active_space_write(p_session_hash,p_space) IS DISTINCT FROM actor THEN
      RAISE EXCEPTION 'Partner denied' USING ERRCODE='42501';
    END IF;
    SELECT m.account_id INTO recipient FROM account_platform.couple_memberships m
      JOIN account_platform.accounts a ON a.id=m.account_id AND a.state='active'
      WHERE m.space_id=p_space AND m.account_id<>actor FOR SHARE OF m,a;
    IF NOT FOUND THEN RAISE EXCEPTION 'Partner unavailable' USING ERRCODE='42501'; END IF;
  END IF;
  SELECT expires_at INTO expiry FROM account_platform.sessions WHERE token_hash=p_session_hash AND account_id=actor
    AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Session expired' USING ERRCODE='42501'; END IF;
  IF p_action='restore' THEN
    SELECT t.id INTO item FROM account_platform.trashed_items t
      WHERE t.owner_id=actor AND t.source_id=p_entry AND t.state='trashed' AND t.expires_at>clock_timestamp()
        AND t.source_module='M01' AND t.source_type='diary_entry' FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Diary restore denied' USING ERRCODE='42501'; END IF;
  END IF;
  SELECT e.* INTO entry FROM photobooks.diary_entries e
    JOIN account_platform.resources r ON r.id=e.id AND r.owner_id=e.owner_id
    WHERE e.id=p_entry AND e.owner_id=actor AND r.module='M01' AND r.kind='diary_entry'
      AND r.access_mode='standard' AND ((r.deleted_at IS NOT NULL)=(p_action='restore'))
      AND ((e.status='trashed')=(p_action='restore')) FOR UPDATE OF e,r;
  IF NOT FOUND THEN RAISE EXCEPTION 'Diary owner denied' USING ERRCODE='42501'; END IF;
  IF entry.version<>p_expected THEN RAISE EXCEPTION 'Diary changed' USING ERRCODE='40001'; END IF;
  IF (p_action IN ('archive','share') AND entry.status<>'published')
    OR (p_action='unarchive' AND entry.status<>'archived')
    OR (p_action='place' AND entry.status NOT IN ('draft','published')) THEN
    RAISE EXCEPTION 'Invalid Diary state' USING ERRCODE='22023';
  END IF;
  IF p_action='restore' THEN
    PERFORM app_internal.restore_trashed_item(p_session_hash,gen_random_uuid(),item);
  ELSE
    IF p_action='share' THEN
      IF EXISTS (SELECT 1 FROM account_platform.resource_grants g
        WHERE g.resource_id=p_entry AND g.grantee_id=recipient AND g.space_id=p_space AND g.revoked_at IS NULL)
        THEN RAISE EXCEPTION 'Already shared' USING ERRCODE='40001'; END IF;
      INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
        VALUES(gen_random_uuid(),p_entry,actor,recipient,p_space,'viewer');
    ELSIF p_action IN ('revoke','archive','trash') THEN
      UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp()
        WHERE resource_id=p_entry AND revoked_at IS NULL;
      IF NOT FOUND AND p_action='revoke' THEN RAISE EXCEPTION 'Grant changed' USING ERRCODE='40001'; END IF;
    END IF;
    IF p_action='trash' THEN
      INSERT INTO account_platform.trashed_items(owner_id,source_module,source_type,source_id,title_key)
        VALUES(actor,'M01','diary_entry',p_entry,'diary.entry');
    END IF;
    UPDATE account_platform.resources SET version=version+1,
      deleted_at=CASE WHEN p_action='trash' THEN clock_timestamp() END WHERE id=p_entry;
    UPDATE photobooks.diary_entries SET
      place_label=CASE WHEN p_action='place' THEN nullif(btrim(p_place),'') ELSE place_label END,
      status=CASE p_action WHEN 'archive' THEN 'archived' WHEN 'unarchive' THEN 'published'
        WHEN 'trash' THEN 'trashed' ELSE status END,
      trash_previous_status=CASE WHEN p_action='trash' THEN status END,
      archived_publication=CASE WHEN p_action IN ('archive','trash') THEN coalesce(published_at,archived_publication)
        WHEN p_action='unarchive' THEN NULL ELSE archived_publication END,
      published_at=CASE WHEN p_action IN ('archive','trash') THEN NULL WHEN p_action='unarchive' THEN archived_publication ELSE published_at END,
      updated_at=clock_timestamp(),version=version+1 WHERE id=p_entry;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','diary.entry.'||p_action,fingerprint,p_entry);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','diary.entry.'||p_action,p_entry);
  IF p_action<>'restore' THEN
    INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
      VALUES(gen_random_uuid(),actor,p_command,'M01',p_entry,p_expected+1,'diary.entry.'||p_action);
  END IF;
  IF expiry<=clock_timestamp() THEN RAISE EXCEPTION 'Session expired during write' USING ERRCODE='42501'; END IF;
  RETURN p_entry;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.change_diary_access(text,uuid,uuid,bigint,text,uuid,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.change_diary_access(text,uuid,uuid,bigint,text,uuid,text,boolean) TO ourspace_runtime;

-- Keep the editor cursor on editable rows. Archive and Trash have separate views.
DO $migration$
DECLARE
  definition text:=pg_get_functiondef('app_internal.list_diary_entries_editor_page(text,date,uuid,integer)'::regprocedure);
  marker text:='AND (p_before_id IS NULL OR';
BEGIN
  IF length(definition)-length(replace(definition,marker,''))<>length(marker) THEN
    RAISE EXCEPTION 'Diary editor cursor changed';
  END IF;
  EXECUTE replace(definition,marker,$new$AND e.status IN ('draft','published')
      AND (p_before_id IS NULL OR$new$);
END;
$migration$;
