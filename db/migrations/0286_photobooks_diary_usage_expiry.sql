-- DI-03. The platform action is authenticated as the trash item's owner.
-- Releasing a Diary usage requires both revocation fields in M02.
CREATE OR REPLACE FUNCTION app_internal.apply_diary_trash_transition()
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
    UPDATE media_library.media_usage_links SET revoked_at=clock_timestamp(),revoked_by=OLD.owner_id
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
