CREATE FUNCTION app_internal.notify_photobook_presence_access_changed()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,pg_temp AS $function$
DECLARE resource_key uuid; relevant boolean := true;
BEGIN
  IF TG_TABLE_NAME='resource_grants' THEN
    resource_key:=CASE WHEN TG_OP='DELETE' THEN OLD.resource_id ELSE NEW.resource_id END;
    relevant:=EXISTS (SELECT 1 FROM m10.resources r WHERE r.id=resource_key AND r.module='M01')
      OR EXISTS (SELECT 1 FROM m01.pages p WHERE p.id=resource_key);
  ELSIF TG_TABLE_NAME='profile_field_grants' THEN
    relevant:=CASE WHEN TG_OP='DELETE' THEN OLD.field ELSE NEW.field END IN ('display_name','avatar_ref');
  END IF;
  IF relevant THEN PERFORM pg_catalog.pg_notify('photobook_presence_access_changed','refresh'); END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.notify_photobook_presence_access_changed() FROM PUBLIC;

CREATE TRIGGER photobook_presence_resource_grants_changed
AFTER INSERT OR UPDATE OR DELETE ON m10.resource_grants
FOR EACH ROW EXECUTE FUNCTION app_internal.notify_photobook_presence_access_changed();

CREATE TRIGGER photobook_presence_profile_grants_changed
AFTER INSERT OR UPDATE OR DELETE ON m10.profile_field_grants
FOR EACH ROW EXECUTE FUNCTION app_internal.notify_photobook_presence_access_changed();

CREATE TRIGGER photobook_presence_sessions_changed
AFTER UPDATE OF revoked_at,expires_at ON m10.sessions
FOR EACH ROW WHEN (OLD.revoked_at IS DISTINCT FROM NEW.revoked_at OR OLD.expires_at IS DISTINCT FROM NEW.expires_at)
EXECUTE FUNCTION app_internal.notify_photobook_presence_access_changed();

CREATE TRIGGER photobook_presence_accounts_changed
AFTER UPDATE OF state ON m10.accounts
FOR EACH ROW WHEN (OLD.state IS DISTINCT FROM NEW.state)
EXECUTE FUNCTION app_internal.notify_photobook_presence_access_changed();

CREATE TRIGGER photobook_presence_spaces_changed
AFTER UPDATE OF state ON m10.couple_spaces
FOR EACH ROW WHEN (OLD.state IS DISTINCT FROM NEW.state)
EXECUTE FUNCTION app_internal.notify_photobook_presence_access_changed();

CREATE TRIGGER photobook_presence_page_access_changed
AFTER UPDATE OF access_mode ON m01.pages
FOR EACH ROW WHEN (OLD.access_mode IS DISTINCT FROM NEW.access_mode)
EXECUTE FUNCTION app_internal.notify_photobook_presence_access_changed();
