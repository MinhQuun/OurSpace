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
     OR OLD.revoked_at IS NOT NULL
     OR (OLD.revoked_at IS DISTINCT FROM NEW.revoked_at AND NEW.revoked_at IS NULL) THEN
    RAISE EXCEPTION 'immutable grant binding' USING ERRCODE='23514';
  END IF;
  RETURN NEW;
END;
$function$;
