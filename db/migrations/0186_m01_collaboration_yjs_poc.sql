CREATE TABLE m01.photobook_collaboration_updates (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  book_id uuid NOT NULL REFERENCES m01.photobooks(id) ON DELETE CASCADE,
  page_id uuid NOT NULL REFERENCES m01.pages(id) ON DELETE CASCADE,
  actor_id uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  update_hash text NOT NULL CHECK (update_hash ~ '^[0-9a-f]{64}$'),
  update_bytes bytea NOT NULL CHECK (octet_length(update_bytes) BETWEEN 1 AND 1048576),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (page_id, update_hash)
);

CREATE INDEX photobook_collaboration_updates_page_order_idx
  ON m01.photobook_collaboration_updates(page_id, id);

REVOKE ALL ON m01.photobook_collaboration_updates FROM PUBLIC;

CREATE FUNCTION app_internal.photobook_collaboration_access(
  p_session_hash text,p_book_id uuid,p_page_id uuid
)
RETURNS TABLE(actor_id uuid,can_read boolean,can_write boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT caller.actor,
    app_internal.can_read_resource(p_session_hash,b.id)
      AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id),
    app_internal.can_read_resource(p_session_hash,b.id)
      AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)
      AND b.status='draft'
      AND (br.owner_id=caller.actor
        OR (p.access_mode='inherited' AND EXISTS (
          SELECT 1 FROM m10.resource_grants g
          JOIN m10.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=b.id AND g.grantee_id=caller.actor AND g.role='editor'
            AND g.revoked_at IS NULL AND s.state='active'
        ))
        OR EXISTS (
          SELECT 1 FROM m10.resource_grants g
          JOIN m10.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=p.id AND g.grantee_id=caller.actor AND g.role='editor'
            AND g.revoked_at IS NULL AND s.state='active'
        ))
  FROM m01.photobooks b
  JOIN m10.resources br ON br.id=b.id AND br.deleted_at IS NULL
  JOIN m01.pages p ON p.id=p_page_id AND p.book_id=b.id
  JOIN m10.resources pr ON pr.id=p.id AND pr.deleted_at IS NULL
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
  WHERE b.id=p_book_id AND caller.actor IS NOT NULL AND b.status NOT IN ('archived','trashed');
$function$;

CREATE FUNCTION app_internal.read_photobook_collaboration_updates(
  p_session_hash text,p_book_id uuid,p_page_id uuid
)
RETURNS TABLE(revision bigint,update_bytes bytea)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE access_row record;
BEGIN
  SELECT * INTO access_row FROM app_internal.photobook_collaboration_access(p_session_hash,p_book_id,p_page_id);
  IF NOT FOUND OR NOT access_row.can_write THEN
    RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE='42501';
  END IF;
  RETURN QUERY SELECT u.id,u.update_bytes FROM m01.photobook_collaboration_updates u
    WHERE u.book_id=p_book_id AND u.page_id=p_page_id ORDER BY u.id;
END;
$function$;

CREATE FUNCTION app_internal.store_photobook_collaboration_update(
  p_session_hash text,p_book_id uuid,p_page_id uuid,p_update_hash text,p_update_bytes bytea
)
RETURNS TABLE(revision bigint,inserted boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE access_row record; stored_id bigint; was_inserted boolean;
  v_command_id uuid; fingerprint text; prior app_internal.command_receipts%ROWTYPE;
BEGIN
  IF p_session_hash IS NULL OR p_update_hash !~ '^[0-9a-f]{64}$'
      OR p_update_bytes IS NULL OR octet_length(p_update_bytes) NOT BETWEEN 1 AND 1048576 THEN
    RAISE EXCEPTION 'invalid collaboration update' USING ERRCODE='22023';
  END IF;
  SELECT * INTO access_row FROM app_internal.photobook_collaboration_access(p_session_hash,p_book_id,p_page_id);
  IF NOT FOUND OR NOT access_row.can_write THEN
    RAISE EXCEPTION 'photobook collaboration denied' USING ERRCODE='42501';
  END IF;
  v_command_id:=(
    substr(p_update_hash,1,8)||'-'||substr(p_update_hash,9,4)||'-4'||substr(p_update_hash,14,3)||
    '-8'||substr(p_update_hash,18,3)||'-'||substr(p_update_hash,21,12)
  )::uuid;
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_page_id,p_update_hash)::text,'UTF8')),'hex');
  PERFORM pg_advisory_xact_lock(hashtextextended(access_row.actor_id::text||':'||v_command_id::text,0));
  SELECT * INTO prior FROM app_internal.command_receipts r
    WHERE r.actor_id=access_row.actor_id AND r.command_id=v_command_id;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.collaboration.update' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook collaboration update conflict' USING ERRCODE='22023';
    END IF;
    RETURN QUERY SELECT u.id,false FROM m01.photobook_collaboration_updates u
      WHERE u.page_id=p_page_id AND u.update_hash=p_update_hash;
    RETURN;
  END IF;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(access_row.actor_id,v_command_id,'M01','photobook.collaboration.update',fingerprint,p_page_id);
  INSERT INTO m01.photobook_collaboration_updates(book_id,page_id,actor_id,update_hash,update_bytes)
    VALUES(p_book_id,p_page_id,access_row.actor_id,p_update_hash,p_update_bytes)
    ON CONFLICT(page_id,update_hash) DO NOTHING RETURNING id INTO stored_id;
  was_inserted:=FOUND;
  IF stored_id IS NULL THEN
    SELECT u.id INTO stored_id FROM m01.photobook_collaboration_updates u
      WHERE u.page_id=p_page_id AND u.update_hash=p_update_hash;
  ELSE
    INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
      VALUES(gen_random_uuid(),access_row.actor_id,v_command_id,'M01','photobook.collaboration.update',p_page_id);
    INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
      VALUES(gen_random_uuid(),access_row.actor_id,v_command_id,'M01',p_page_id,stored_id,'photobook.collaboration.updated');
  END IF;
  RETURN QUERY SELECT stored_id,was_inserted;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.photobook_collaboration_access(text,uuid,uuid),
  app_internal.read_photobook_collaboration_updates(text,uuid,uuid),
  app_internal.store_photobook_collaboration_update(text,uuid,uuid,text,bytea) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.photobook_collaboration_access(text,uuid,uuid),
  app_internal.read_photobook_collaboration_updates(text,uuid,uuid),
  app_internal.store_photobook_collaboration_update(text,uuid,uuid,text,bytea)
  TO ourspace_owner;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.photobook_collaboration_access(text,uuid,uuid),
      app_internal.read_photobook_collaboration_updates(text,uuid,uuid),
      app_internal.store_photobook_collaboration_update(text,uuid,uuid,text,bytea)
      TO ourspace_runtime;
  END IF;
END $$;
