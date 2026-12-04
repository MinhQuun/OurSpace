CREATE TABLE m01.photobook_collaboration_tickets (
  token_hash text PRIMARY KEY CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  session_hash text NOT NULL CHECK (session_hash ~ '^[0-9a-f]{64}$'),
  book_id uuid NOT NULL REFERENCES m01.photobooks(id) ON DELETE CASCADE,
  page_id uuid NOT NULL REFERENCES m01.pages(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  expires_at timestamptz NOT NULL,
  revoked_at timestamptz,
  CHECK (expires_at > created_at)
);

CREATE INDEX photobook_collaboration_tickets_expiry_idx
  ON m01.photobook_collaboration_tickets (expires_at, token_hash)
  WHERE revoked_at IS NULL;

REVOKE ALL ON m01.photobook_collaboration_tickets FROM PUBLIC;

CREATE FUNCTION app_internal.issue_photobook_collaboration_ticket(
  p_session_hash text,
  p_book_id uuid,
  p_page_id uuid,
  p_ticket_hash text
)
RETURNS timestamptz
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE access_row record; ticket_expiry timestamptz;
BEGIN
  IF p_session_hash !~ '^[0-9a-f]{64}$' OR p_ticket_hash !~ '^[0-9a-f]{64}$'
      OR p_book_id IS NULL OR p_page_id IS NULL THEN
    RAISE EXCEPTION 'invalid collaboration ticket' USING ERRCODE='22023';
  END IF;
  SELECT * INTO access_row FROM app_internal.photobook_collaboration_access(p_session_hash,p_book_id,p_page_id);
  IF NOT FOUND OR NOT access_row.can_write THEN
    RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE='42501';
  END IF;
  WITH expired AS (
    SELECT token_hash FROM m01.photobook_collaboration_tickets
    WHERE expires_at <= statement_timestamp() OR revoked_at IS NOT NULL
    ORDER BY expires_at,token_hash LIMIT 100 FOR UPDATE SKIP LOCKED
  )
  DELETE FROM m01.photobook_collaboration_tickets t USING expired e WHERE t.token_hash=e.token_hash;
  ticket_expiry:=statement_timestamp()+interval '10 minutes';
  INSERT INTO m01.photobook_collaboration_tickets(token_hash,session_hash,book_id,page_id,expires_at)
    VALUES(p_ticket_hash,p_session_hash,p_book_id,p_page_id,ticket_expiry);
  RETURN ticket_expiry;
END;
$function$;

CREATE FUNCTION app_internal.resolve_photobook_collaboration_ticket(
  p_ticket_hash text,
  p_book_id uuid,
  p_page_id uuid
)
RETURNS TABLE(session_hash text,actor_id uuid,can_read boolean,can_write boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT t.session_hash,a.actor_id,a.can_read,a.can_write
  FROM m01.photobook_collaboration_tickets t
  CROSS JOIN LATERAL app_internal.photobook_collaboration_access(t.session_hash,t.book_id,t.page_id) a
  WHERE t.token_hash=p_ticket_hash AND t.book_id=p_book_id AND t.page_id=p_page_id
    AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp() AND a.can_read;
$function$;

REVOKE ALL ON FUNCTION app_internal.issue_photobook_collaboration_ticket(text,uuid,uuid,text),
  app_internal.resolve_photobook_collaboration_ticket(text,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.issue_photobook_collaboration_ticket(text,uuid,uuid,text),
  app_internal.resolve_photobook_collaboration_ticket(text,uuid,uuid) TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.issue_photobook_collaboration_ticket(text,uuid,uuid,text),
      app_internal.resolve_photobook_collaboration_ticket(text,uuid,uuid) TO ourspace_runtime;
  END IF;
END $$;
