CREATE FUNCTION app_internal.notify_photobook_page_list_changed()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  IF TG_OP='UPDATE' AND NEW.page_order IS NOT DISTINCT FROM OLD.page_order THEN
    RETURN NEW;
  END IF;
  PERFORM pg_catalog.pg_notify('photobook_page_list_changed', NEW.book_id::text);
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.notify_photobook_page_list_changed() FROM PUBLIC;

CREATE TRIGGER photobook_page_list_notify_insert
AFTER INSERT ON m01.pages
FOR EACH ROW EXECUTE FUNCTION app_internal.notify_photobook_page_list_changed();

CREATE TRIGGER photobook_page_list_notify_order
AFTER UPDATE OF page_order ON m01.pages
FOR EACH ROW EXECUTE FUNCTION app_internal.notify_photobook_page_list_changed();
