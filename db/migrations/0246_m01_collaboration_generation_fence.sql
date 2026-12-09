-- PB-11 prerequisite: pending collaboration writes belong to a document generation.
ALTER TABLE m01.pages ADD COLUMN collaboration_generation bigint NOT NULL DEFAULT 1
  CHECK (collaboration_generation > 0);
ALTER TABLE m01.photobook_collaboration_tickets ADD COLUMN generation bigint NOT NULL DEFAULT 1;

CREATE FUNCTION app_internal.bind_photobook_ticket_generation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended(NEW.book_id::text||':'||NEW.page_id::text,0));
  SELECT p.collaboration_generation INTO NEW.generation FROM m01.pages p
    WHERE p.id=NEW.page_id AND p.book_id=NEW.book_id;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER photobook_ticket_generation BEFORE INSERT ON m01.photobook_collaboration_tickets
  FOR EACH ROW EXECUTE FUNCTION app_internal.bind_photobook_ticket_generation();
REVOKE ALL ON FUNCTION app_internal.bind_photobook_ticket_generation() FROM PUBLIC;

CREATE FUNCTION app_internal.resolve_photobook_ticket_generation(text,uuid,uuid)
RETURNS TABLE(session_hash text,actor_id uuid,can_read boolean,can_write boolean,generation bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT a.session_hash,a.actor_id,a.can_read,a.can_write,p.collaboration_generation
  FROM app_internal.resolve_photobook_collaboration_ticket($1,$2,$3) a
  JOIN m01.photobook_collaboration_tickets t ON t.token_hash=$1 AND t.book_id=$2 AND t.page_id=$3
  JOIN m01.pages p ON p.id=t.page_id AND p.book_id=t.book_id
  WHERE t.generation=p.collaboration_generation
$function$;

CREATE FUNCTION app_internal.read_photobook_collaboration_generation(text,uuid,uuid)
RETURNS bigint LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT p.collaboration_generation FROM m01.pages p
  CROSS JOIN LATERAL app_internal.photobook_collaboration_access($1,$2,$3) a
  WHERE p.id=$3 AND p.book_id=$2 AND a.can_write
$function$;

CREATE FUNCTION app_internal.apply_photobook_collaboration_generation(
  p_session_hash text,p_book_id uuid,p_page_id uuid,p_update_hash text,
  p_update_bytes bytea,p_title text,p_text text,p_generation bigint
)
RETURNS TABLE(revision bigint,inserted boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended(p_book_id::text||':'||p_page_id::text,0));
  IF p_generation IS NULL OR p_generation IS DISTINCT FROM
    app_internal.read_photobook_collaboration_generation(p_session_hash,p_book_id,p_page_id) THEN
    RAISE EXCEPTION 'stale collaboration generation' USING ERRCODE='40001';
  END IF;
  RETURN QUERY SELECT * FROM app_internal.apply_photobook_collaboration_update(
    p_session_hash,p_book_id,p_page_id,p_update_hash,p_update_bytes,p_title,p_text);
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.resolve_photobook_ticket_generation(text,uuid,uuid),
  app_internal.read_photobook_collaboration_generation(text,uuid,uuid),
  app_internal.apply_photobook_collaboration_generation(text,uuid,uuid,text,bytea,text,text,bigint) FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.apply_photobook_collaboration_update(text,uuid,uuid,text,bytea,text,text),
      app_internal.store_photobook_collaboration_update(text,uuid,uuid,text,bytea) FROM ourspace_runtime;
    GRANT EXECUTE ON FUNCTION app_internal.resolve_photobook_ticket_generation(text,uuid,uuid),
      app_internal.read_photobook_collaboration_generation(text,uuid,uuid),
      app_internal.apply_photobook_collaboration_generation(text,uuid,uuid,text,bytea,text,text,bigint) TO ourspace_runtime;
  END IF;
END;
$grant$;
