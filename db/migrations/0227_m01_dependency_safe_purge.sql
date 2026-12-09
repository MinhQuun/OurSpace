-- Permanently remove a Photobook only after Trash retention has elapsed.
-- The M01 object is removed without deleting M02 originals or Diary sources.
CREATE OR REPLACE FUNCTION app_internal.apply_photobook_trash_transition()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  recovery m01.photobook_trash_recoveries%ROWTYPE;
  book_resource_ids uuid[];
  next_version bigint;
  transition_command uuid;
  prior_purge_guard text;
BEGIN
  IF OLD.source_module<>'M01' OR OLD.source_type<>'photobook' OR NEW.state=OLD.state THEN
    RETURN NEW;
  END IF;

  IF OLD.state='restored' AND NEW.state='purged' THEN
    DELETE FROM m01.photobook_trash_recoveries WHERE trash_item_id=OLD.id AND restored_at IS NOT NULL;
    RETURN NEW;
  END IF;

  IF OLD.state<>'trashed' OR NEW.state NOT IN ('restored','purged') THEN
    RAISE EXCEPTION 'invalid photobook trash transition' USING ERRCODE='23505';
  END IF;

  SELECT * INTO recovery FROM m01.photobook_trash_recoveries r
    WHERE r.trash_item_id=OLD.id AND r.book_id=OLD.source_id AND r.restored_at IS NULL
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook trash recovery unavailable' USING ERRCODE='23505'; END IF;

  PERFORM 1 FROM m10.resources r JOIN m01.photobooks b ON b.id=r.id
    WHERE r.id=OLD.source_id AND r.owner_id=OLD.owner_id AND r.module='M01'
      AND r.kind='photobook' AND r.deleted_at IS NOT NULL AND b.owner_id=OLD.owner_id
      AND b.status='trashed' FOR UPDATE OF r,b;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook trash source unavailable' USING ERRCODE='23505'; END IF;

  IF NEW.state='restored' THEN
    IF OLD.expires_at<=clock_timestamp() THEN
      RAISE EXCEPTION 'photobook trash restore expired' USING ERRCODE='23505';
    END IF;
    UPDATE m10.resources SET deleted_at=NULL,version=version+1
      WHERE id=OLD.source_id AND owner_id=OLD.owner_id;
    UPDATE m01.photobooks SET status=recovery.prior_status,updated_at=clock_timestamp(),version=version+1
      WHERE id=OLD.source_id RETURNING version INTO next_version;
    UPDATE m01.photobook_trash_recoveries SET restored_at=clock_timestamp()
      WHERE trash_item_id=OLD.id;
    transition_command:=gen_random_uuid();
    INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
      VALUES(OLD.owner_id,transition_command,'M01','photobook.trash.restore',
        encode(sha256(convert_to(jsonb_build_array(OLD.id,'restored')::text,'UTF8')),'hex'),OLD.source_id);
    INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
      VALUES(gen_random_uuid(),OLD.owner_id,transition_command,'M01','photobook.trash.restore',OLD.source_id);
    INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
      VALUES(gen_random_uuid(),OLD.owner_id,transition_command,'M01',OLD.source_id,next_version,'photobook.trash.restored');
    RETURN NEW;
  END IF;

  IF OLD.expires_at>clock_timestamp() THEN
    RAISE EXCEPTION 'photobook retention period has not elapsed' USING ERRCODE='23505';
  END IF;
  SELECT coalesce(array_agg(p.id),'{}'::uuid[]) || ARRAY[OLD.source_id]
    INTO book_resource_ids FROM m01.pages p WHERE p.book_id=OLD.source_id;
  IF EXISTS (SELECT 1 FROM app_internal.binary_objects o WHERE o.resource_id=ANY(book_resource_ids)) THEN
    RAISE EXCEPTION 'photobook purge awaits binary cleanup' USING ERRCODE='23505';
  END IF;

  DELETE FROM app_internal.photobook_template_recoveries WHERE book_id=OLD.source_id;
  DELETE FROM m01.page_recoveries WHERE book_id=OLD.source_id;
  prior_purge_guard:=current_setting('ourspace.photobook_retention_purge',true);
  PERFORM set_config('ourspace.photobook_retention_purge','on',true);
  DELETE FROM m10.resource_links WHERE source_id=ANY(book_resource_ids) OR target_id=ANY(book_resource_ids);
  DELETE FROM m10.resource_grants WHERE resource_id=ANY(book_resource_ids);
  DELETE FROM m02.media_usage_links
    WHERE consumer_module='M01' AND consumer_resource_id=ANY(book_resource_ids);
  DELETE FROM m01.photobook_trash_recoveries WHERE book_id=OLD.source_id;
  UPDATE m01.photobooks SET published_publication_id=NULL WHERE id=OLD.source_id;
  DELETE FROM m01.pages WHERE book_id=OLD.source_id;
  DELETE FROM m01.photobook_publications WHERE book_id=OLD.source_id;
  PERFORM set_config('ourspace.photobook_retention_purge',coalesce(prior_purge_guard,''),true);
  DELETE FROM m01.photobooks WHERE id=OLD.source_id;
  DELETE FROM m10.resources WHERE id=ANY(book_resource_ids);
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION app_internal.reject_photobook_publication_mutation()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  IF TG_OP='DELETE'
    AND current_setting('ourspace.photobook_retention_purge',true)='on'
    AND current_user=pg_get_userbyid((SELECT c.relowner FROM pg_class c WHERE c.oid=TG_RELID)) THEN
    RETURN OLD;
  END IF;
  RAISE EXCEPTION 'photobook publication is immutable' USING ERRCODE='23514';
END;
$function$;

CREATE OR REPLACE FUNCTION app_internal.guard_resource_grant()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  IF TG_OP='DELETE' THEN
    IF current_setting('ourspace.photobook_retention_purge',true)='on'
      AND current_user=pg_get_userbyid((SELECT c.relowner FROM pg_class c WHERE c.oid=TG_RELID)) THEN
      RETURN OLD;
    END IF;
    RAISE EXCEPTION 'retain grant history' USING ERRCODE='23514';
  END IF;
  IF (NEW.id,NEW.resource_id,NEW.granted_by,NEW.grantee_id,NEW.space_id,NEW.role,NEW.granted_at)
     IS DISTINCT FROM (OLD.id,OLD.resource_id,OLD.granted_by,OLD.grantee_id,OLD.space_id,OLD.role,OLD.granted_at)
     OR OLD.revoked_at IS NOT NULL OR NEW.revoked_at IS NULL THEN
    RAISE EXCEPTION 'immutable grant binding' USING ERRCODE='23514';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION app_internal.list_trashed_items(p_session_hash text)
RETURNS TABLE(
  id uuid,source_module text,source_type text,source_id uuid,title_key text,
  trashed_at timestamptz,expires_at timestamptz
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT t.id,t.source_module,t.source_type,t.source_id,t.title_key,t.trashed_at,t.expires_at
    FROM m10.trashed_items t
    WHERE t.owner_id=app_internal.session_actor(p_session_hash) AND t.state='trashed'
      AND (t.expires_at>clock_timestamp() OR
        (t.source_module='M01' AND t.source_type='photobook'))
    ORDER BY t.trashed_at DESC;
$function$;

CREATE OR REPLACE FUNCTION app_internal.purge_expired_trashed_items(p_session_hash text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; updated bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL THEN RETURN 0; END IF;
  WITH purged AS (
    UPDATE m10.trashed_items t SET state='purged'
      WHERE t.owner_id=actor AND t.state='trashed' AND t.expires_at<=clock_timestamp()
        AND NOT (t.source_module='M02' AND t.source_type='media')
        AND NOT (t.source_module='M01' AND t.source_type='photobook' AND EXISTS (
          SELECT 1 FROM app_internal.binary_objects o
          WHERE o.resource_id=t.source_id OR o.resource_id IN (
            SELECT p.id FROM m01.pages p WHERE p.book_id=t.source_id
          )
        ))
      RETURNING t.id
  )
  SELECT count(*) INTO updated FROM purged;
  RETURN updated;
END;
$function$;
