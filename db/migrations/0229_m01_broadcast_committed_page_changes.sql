CREATE FUNCTION app_internal.notify_photobook_page_changed()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  IF NEW.title IS NOT DISTINCT FROM OLD.title
    AND NEW.content IS NOT DISTINCT FROM OLD.content
    AND NEW.page_order IS NOT DISTINCT FROM OLD.page_order
    AND NEW.version IS NOT DISTINCT FROM OLD.version THEN
    RETURN NEW;
  END IF;

  PERFORM pg_catalog.pg_notify(
    'photobook_page_changed',
    jsonb_build_object('bookId',NEW.book_id,'pageId',NEW.id)::text
  );
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.notify_photobook_page_changed() FROM PUBLIC;

CREATE TRIGGER photobook_pages_notify_committed_change
AFTER UPDATE OF title,content,page_order,version ON m01.pages
FOR EACH ROW EXECUTE FUNCTION app_internal.notify_photobook_page_changed();
