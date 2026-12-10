CREATE TABLE m01.photobook_presence_tickets (
  token_hash text PRIMARY KEY CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  session_hash text NOT NULL CHECK (session_hash ~ '^[0-9a-f]{64}$'),
  book_id uuid NOT NULL REFERENCES m01.photobooks(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  expires_at timestamptz NOT NULL,
  revoked_at timestamptz,
  CHECK (expires_at > created_at)
);

CREATE INDEX photobook_presence_tickets_expiry_idx
  ON m01.photobook_presence_tickets (expires_at, token_hash)
  WHERE revoked_at IS NULL;

REVOKE ALL ON m01.photobook_presence_tickets FROM PUBLIC;

CREATE FUNCTION app_internal.issue_photobook_presence_ticket(
  p_session_hash text,p_book_id uuid,p_ticket_hash text
)
RETURNS timestamptz
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE ticket_expiry timestamptz;
BEGIN
  IF p_session_hash !~ '^[0-9a-f]{64}$' OR p_ticket_hash !~ '^[0-9a-f]{64}$'
      OR p_book_id IS NULL THEN
    RAISE EXCEPTION 'invalid Photobook presence ticket' USING ERRCODE='22023';
  END IF;
  IF app_internal.session_actor(p_session_hash) IS NULL
      OR NOT app_internal.can_read_resource(p_session_hash,p_book_id)
      OR NOT EXISTS (
        SELECT 1 FROM m01.photobooks b
        JOIN m10.resources r ON r.id=b.id AND r.deleted_at IS NULL
        WHERE b.id=p_book_id AND b.status NOT IN ('trashed','deleted')
      ) THEN
    RAISE EXCEPTION 'Photobook presence denied' USING ERRCODE='42501';
  END IF;

  WITH expired AS (
    SELECT token_hash FROM m01.photobook_presence_tickets
    WHERE expires_at <= statement_timestamp() OR revoked_at IS NOT NULL
    ORDER BY expires_at,token_hash LIMIT 100 FOR UPDATE SKIP LOCKED
  )
  DELETE FROM m01.photobook_presence_tickets t USING expired e
    WHERE t.token_hash=e.token_hash;

  ticket_expiry:=statement_timestamp()+interval '10 minutes';
  INSERT INTO m01.photobook_presence_tickets(token_hash,session_hash,book_id,expires_at)
    VALUES(p_ticket_hash,p_session_hash,p_book_id,ticket_expiry);
  RETURN ticket_expiry;
END;
$function$;

CREATE FUNCTION app_internal.resolve_photobook_presence_ticket(
  p_ticket_hash text,p_book_id uuid
)
RETURNS TABLE(session_hash text,actor_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT t.session_hash,app_internal.session_actor(t.session_hash)
  FROM m01.photobook_presence_tickets t
  WHERE t.token_hash=p_ticket_hash AND t.book_id=p_book_id
    AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp()
    AND app_internal.session_actor(t.session_hash) IS NOT NULL
    AND app_internal.can_read_resource(t.session_hash,t.book_id)
$function$;

CREATE FUNCTION app_internal.read_photobook_presence_projection(
  p_viewer_session_hash text,p_target_session_hash text,p_book_id uuid,p_page_id uuid
)
RETURNS TABLE(actor_id uuid,display_name text,page_order integer,page_title text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE viewer_id uuid; target_id uuid; shared_space uuid;
BEGIN
  IF p_viewer_session_hash !~ '^[0-9a-f]{64}$'
      OR p_target_session_hash !~ '^[0-9a-f]{64}$'
      OR p_book_id IS NULL OR p_page_id IS NULL THEN
    RAISE EXCEPTION 'invalid Photobook presence projection' USING ERRCODE='22023';
  END IF;
  viewer_id:=app_internal.session_actor(p_viewer_session_hash);
  target_id:=app_internal.session_actor(p_target_session_hash);
  IF viewer_id IS NULL OR target_id IS NULL
      OR NOT app_internal.can_read_resource(p_viewer_session_hash,p_book_id)
      OR NOT app_internal.can_read_resource(p_target_session_hash,p_book_id)
      OR NOT EXISTS (SELECT 1 FROM m01.pages p WHERE p.id=p_page_id AND p.book_id=p_book_id) THEN
    RETURN;
  END IF;

  IF viewer_id=target_id THEN
    SELECT p.display_name INTO display_name
    FROM m10.profiles p JOIN m10.accounts a ON a.id=p.user_id AND a.state='active'
    WHERE p.user_id=target_id;
  ELSE
    SELECT viewer_membership.space_id INTO shared_space
    FROM m10.couple_memberships viewer_membership
    JOIN m10.couple_memberships target_membership
      ON target_membership.space_id=viewer_membership.space_id
    JOIN m10.couple_spaces s ON s.id=viewer_membership.space_id AND s.state='active'
    WHERE viewer_membership.account_id=viewer_id
      AND target_membership.account_id=target_id
    LIMIT 1;
    IF shared_space IS NOT NULL THEN
      SELECT p.display_name INTO display_name
      FROM m10.profile_field_grants g
      JOIN m10.profiles p ON p.user_id=g.profile_id
      JOIN m10.accounts target_account ON target_account.id=p.user_id AND target_account.state='active'
      WHERE g.profile_id=target_id AND g.field='display_name'
        AND g.grantee_id=viewer_id AND g.space_id=shared_space AND g.revoked_at IS NULL;
    END IF;
  END IF;

  page_order:=NULL;
  page_title:=NULL;
  IF app_internal.can_read_photobook_page(p_viewer_session_hash,p_book_id,p_page_id) THEN
    SELECT p.page_order,p.title INTO page_order,page_title
    FROM m01.pages p WHERE p.id=p_page_id AND p.book_id=p_book_id;
  END IF;
  actor_id:=target_id;
  RETURN NEXT;
END;
$function$;

REVOKE ALL ON FUNCTION
  app_internal.issue_photobook_presence_ticket(text,uuid,text),
  app_internal.resolve_photobook_presence_ticket(text,uuid),
  app_internal.read_photobook_presence_projection(text,text,uuid,uuid)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION
  app_internal.issue_photobook_presence_ticket(text,uuid,text),
  app_internal.resolve_photobook_presence_ticket(text,uuid),
  app_internal.read_photobook_presence_projection(text,text,uuid,uuid)
  TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION
      app_internal.issue_photobook_presence_ticket(text,uuid,text),
      app_internal.resolve_photobook_presence_ticket(text,uuid),
      app_internal.read_photobook_presence_projection(text,text,uuid,uuid)
      TO ourspace_runtime;
  END IF;
END $$;
