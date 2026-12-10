CREATE TABLE m01.photobook_collaboration_archives (
  page_id uuid NOT NULL REFERENCES m01.pages(id) ON DELETE RESTRICT,
  generation bigint NOT NULL,
  document jsonb,
  updates jsonb NOT NULL,
  archived_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(page_id,generation)
);
ALTER TABLE m01.photobook_collaboration_archives ENABLE ROW LEVEL SECURITY;
ALTER TABLE m01.photobook_collaboration_archives FORCE ROW LEVEL SECURITY;
REVOKE ALL ON m01.photobook_collaboration_archives FROM PUBLIC;
CREATE TRIGGER photobook_collaboration_archives_immutable
  BEFORE UPDATE OR DELETE ON m01.photobook_collaboration_archives
  FOR EACH ROW EXECUTE FUNCTION app_internal.reject_photobook_publication_mutation();

CREATE FUNCTION app_internal.archive_photobook_collaboration_generation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  IF NEW.collaboration_generation <> OLD.collaboration_generation+1 THEN
    RAISE EXCEPTION 'invalid collaboration generation transition' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(NEW.book_id::text||':'||NEW.id::text,0));
  INSERT INTO m01.photobook_collaboration_archives(page_id,generation,document,updates)
    SELECT OLD.id,OLD.collaboration_generation,
      (SELECT to_jsonb(d) FROM m01.photobook_collaboration_documents d WHERE d.page_id=OLD.id),
      coalesce((SELECT jsonb_agg(to_jsonb(u) ORDER BY u.id)
        FROM m01.photobook_collaboration_updates u WHERE u.page_id=OLD.id),'[]'::jsonb);
  DELETE FROM m01.photobook_collaboration_updates WHERE page_id=OLD.id;
  DELETE FROM m01.photobook_collaboration_documents WHERE page_id=OLD.id;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER photobook_collaboration_generation_archive
  BEFORE UPDATE OF collaboration_generation ON m01.pages
  FOR EACH ROW WHEN (OLD.collaboration_generation IS DISTINCT FROM NEW.collaboration_generation)
  EXECUTE FUNCTION app_internal.archive_photobook_collaboration_generation();
REVOKE ALL ON FUNCTION app_internal.archive_photobook_collaboration_generation() FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.apply_photobook_collaboration_generation(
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
    p_session_hash,p_book_id,p_page_id,
    CASE WHEN p_generation=1 THEN p_update_hash ELSE
      encode(sha256(convert_to(p_page_id::text||':'||p_generation::text||':'||p_update_hash,'UTF8')),'hex') END,
    p_update_bytes,p_title,p_text);
END;
$function$;

CREATE FUNCTION app_internal.issue_photobook_generation_ticket(text,uuid,uuid,text)
RETURNS TABLE(expires_at timestamptz,generation bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE expiry timestamptz;
BEGIN
  expiry:=app_internal.issue_photobook_collaboration_ticket($1,$2,$3,$4);
  RETURN QUERY SELECT expiry,t.generation FROM m01.photobook_collaboration_tickets t WHERE t.token_hash=$4;
END;
$function$;
REVOKE ALL ON FUNCTION app_internal.issue_photobook_generation_ticket(text,uuid,uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.issue_photobook_generation_ticket(text,uuid,uuid,text) TO ourspace_runtime;
