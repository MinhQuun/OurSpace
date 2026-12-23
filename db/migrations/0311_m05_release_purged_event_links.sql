-- Release references only after M10 has made a deleted Event unrecoverable.
CREATE FUNCTION app_internal.release_purged_calendar_links(p_event uuid,p_owner uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  link record;
  cmd uuid;
BEGIN
  IF NOT EXISTS (
    SELECT FROM account_platform.resources r
    WHERE r.id=p_event AND r.owner_id=p_owner AND r.module='M05' AND r.kind='event'
      AND r.deleted_at IS NOT NULL
  ) OR EXISTS (
    SELECT FROM account_platform.trashed_items t
    WHERE t.source_id=p_event AND t.source_module='M05' AND t.source_type='event'
      AND t.state='trashed'
  ) THEN RETURN; END IF;

  -- UPDATE rechecks state after waiting for a concurrent explicit unlink.
  FOR link IN
    UPDATE couple_calendar.event_source_links
    SET state='unlinked',version=version+1,updated_at=clock_timestamp(),updated_by=p_owner
    WHERE event_id=p_event AND state<>'unlinked'
    RETURNING id,version
  LOOP
    cmd:=gen_random_uuid();
    INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
      VALUES(p_owner,cmd,'M05','calendar.source.purge',
        encode(sha256(convert_to(jsonb_build_array(p_event,link.id,link.version)::text,'UTF8')),'hex'),link.id);
    INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
      VALUES(gen_random_uuid(),p_owner,cmd,'M05','calendar.source.purge',p_event);
    INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
      VALUES(gen_random_uuid(),p_owner,cmd,'M05',link.id,link.version,'calendar.source.unlinked');
  END LOOP;
  UPDATE media_library.media_usage_links SET revoked_at=clock_timestamp(),revoked_by=p_owner
    WHERE consumer_module='M05' AND consumer_resource_id=p_event AND usage_type='event'
      AND revoked_at IS NULL;
END
$fn$;
REVOKE ALL ON FUNCTION app_internal.release_purged_calendar_links(uuid,uuid) FROM PUBLIC,ourspace_runtime;

CREATE FUNCTION app_internal.on_calendar_event_purged()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
BEGIN
  PERFORM app_internal.release_purged_calendar_links(OLD.source_id,OLD.owner_id);
  RETURN NEW;
END
$fn$;
REVOKE ALL ON FUNCTION app_internal.on_calendar_event_purged() FROM PUBLIC,ourspace_runtime;
CREATE TRIGGER trashed_items_release_calendar_links AFTER UPDATE OF state ON account_platform.trashed_items
  FOR EACH ROW WHEN (OLD.source_module='M05' AND OLD.source_type='event'
    AND OLD.state='trashed' AND NEW.state='purged')
  EXECUTE FUNCTION app_internal.on_calendar_event_purged();

-- Repair pre-migration purges, excluding restored Events and later recoverable deletions.
DO $repair$
DECLARE item record;
BEGIN
  FOR item IN SELECT DISTINCT source_id,owner_id FROM account_platform.trashed_items
    WHERE source_module='M05' AND source_type='event' AND state='purged'
  LOOP
    PERFORM app_internal.release_purged_calendar_links(item.source_id,item.owner_id);
  END LOOP;
END
$repair$;
