-- Page removal is reversible and does not delete Page identity or source media.
CREATE TABLE m01.page_recoveries (
  page_id uuid PRIMARY KEY REFERENCES m01.pages(id) ON DELETE RESTRICT,
  book_id uuid NOT NULL REFERENCES m01.photobooks(id) ON DELETE RESTRICT,
  original_page_order bigint NOT NULL CHECK (original_page_order > 0),
  deleted_by uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  deleted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  restored_at timestamptz,
  restored_by uuid REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  CHECK ((restored_at IS NULL) = (restored_by IS NULL))
);
ALTER TABLE m01.page_recoveries ENABLE ROW LEVEL SECURITY;
ALTER TABLE m01.page_recoveries FORCE ROW LEVEL SECURITY;
REVOKE ALL ON m01.page_recoveries FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_internal.can_read_photobook_page(p_session_hash text,p_book_id uuid,p_page_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT EXISTS (
    SELECT 1 FROM m01.pages p
    JOIN m01.photobooks b ON b.id=p.book_id
    JOIN m10.resources book_resource ON book_resource.id=b.id AND book_resource.deleted_at IS NULL
    JOIN m10.resources page_resource ON page_resource.id=p.id AND page_resource.deleted_at IS NULL
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
    WHERE p.id=p_page_id AND p.book_id=p_book_id AND caller.actor IS NOT NULL
      AND app_internal.can_read_resource(p_session_hash,p_book_id)
      AND (p.access_mode='inherited' OR app_internal.can_read_resource(p_session_hash,p.id))
  );
$function$;

DROP FUNCTION app_internal.photobook_page_manager_state(text,uuid);
CREATE FUNCTION app_internal.photobook_page_manager_state(p_session_hash text,p_book_id uuid)
RETURNS TABLE(can_manage_pages boolean,page_access_modes jsonb,deleted_pages jsonb)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; can_manage boolean := false; owner_access boolean := false;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_book_id IS NULL THEN
    RETURN QUERY SELECT false,'[]'::jsonb,'[]'::jsonb; RETURN;
  END IF;
  SELECT EXISTS (
    SELECT 1 FROM m01.photobooks b JOIN m10.resources r ON r.id=b.id
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') AND r.deleted_at IS NULL AND r.owner_id=actor
  ) INTO owner_access;
  SELECT EXISTS (
    SELECT 1 FROM m01.photobooks b JOIN m10.resources r ON r.id=b.id
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') AND r.deleted_at IS NULL
      AND (r.owner_id=actor OR EXISTS (
        SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=b.id AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
      ))
  ) INTO can_manage;
  RETURN QUERY SELECT owner_access,
    CASE WHEN owner_access THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id',p.id,'accessMode',p.access_mode) ORDER BY p.page_order,p.id)
      FROM m01.pages p JOIN m10.resources r ON r.id=p.id AND r.deleted_at IS NULL WHERE p.book_id=p_book_id
        AND (r.owner_id=actor OR p.access_mode='inherited' OR EXISTS (
          SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=p.id AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
        ))
    ),'[]'::jsonb) ELSE '[]'::jsonb END,
    CASE WHEN can_manage THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id',p.id,'pageOrder',rec.original_page_order,'title',p.title,'version',p.version,'accessMode',p.access_mode)
        ORDER BY rec.deleted_at DESC,p.id)
      FROM m01.pages p JOIN m10.resources r ON r.id=p.id AND r.deleted_at IS NOT NULL
      JOIN m01.page_recoveries rec ON rec.page_id=p.id AND rec.restored_at IS NULL
      WHERE p.book_id=p_book_id AND (r.owner_id=actor OR EXISTS (
        SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=p.id AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active'
      ))
    ),'[]'::jsonb) ELSE '[]'::jsonb END;
END;
$function$;

CREATE FUNCTION app_internal.delete_photobook_page(
  p_session_hash text,p_command uuid,p_book_id uuid,p_page_id uuid,
  p_expected_book_version bigint,p_expected_page_version bigint,p_confirmed boolean
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; book_resource m10.resources%ROWTYPE; page_resource m10.resources%ROWTYPE;
  current_book m01.photobooks%ROWTYPE; current_page m01.pages%ROWTYPE; prior app_internal.command_receipts%ROWTYPE;
  fingerprint text; old_order bigint; last_order bigint; offset_order bigint; book_revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_book_version IS NULL OR p_expected_book_version<1 OR p_expected_page_version IS NULL OR p_expected_page_version<1
    OR p_confirmed IS DISTINCT FROM true THEN RAISE EXCEPTION 'invalid photobook page deletion' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_page_id,p_expected_book_version,p_expected_page_version,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.delete' OR prior.request_hash<>fingerprint THEN RAISE EXCEPTION 'photobook page delete command conflict' USING ERRCODE='22023'; END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT r.* INTO book_resource FROM m10.resources r WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook' AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  SELECT b.* INTO current_book FROM m01.photobooks b WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') FOR UPDATE;
  IF NOT FOUND OR book_resource.id IS NULL THEN RAISE EXCEPTION 'photobook page deletion denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND NOT EXISTS (SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
    WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active') THEN
    RAISE EXCEPTION 'photobook page deletion denied' USING ERRCODE='42501';
  END IF;
  SELECT r.* INTO page_resource FROM m10.resources r WHERE r.id=p_page_id AND r.module='M01' AND r.kind='page' AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  SELECT p.* INTO current_page FROM m01.pages p WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  IF NOT FOUND OR page_resource.id IS NULL THEN RAISE EXCEPTION 'photobook page deletion denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND current_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id WHERE g.resource_id=p_page_id AND g.grantee_id=actor
      AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active') THEN RAISE EXCEPTION 'photobook page deletion denied' USING ERRCODE='42501'; END IF;
  IF current_book.version<>p_expected_book_version OR current_page.version<>p_expected_page_version THEN RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001'; END IF;
  SELECT count(*) INTO last_order FROM m01.pages p JOIN m10.resources r ON r.id=p.id AND r.deleted_at IS NULL WHERE p.book_id=p_book_id;
  IF last_order<=1 THEN RAISE EXCEPTION 'photobook must retain one page' USING ERRCODE='22023'; END IF;
  SELECT coalesce(max(p.page_order),0) INTO last_order FROM m01.pages p WHERE p.book_id=p_book_id;
  old_order:=current_page.page_order;
  SELECT count(*) INTO offset_order FROM m01.pages p JOIN m10.resources r ON r.id=p.id AND r.deleted_at IS NULL WHERE p.book_id=p_book_id;
  offset_order:=last_order+offset_order+2;
  INSERT INTO m01.page_recoveries(page_id,book_id,original_page_order,deleted_by) VALUES(p_page_id,p_book_id,old_order,actor);
  UPDATE m01.pages SET page_order=last_order+1,updated_at=clock_timestamp(),version=version+1 WHERE id=p_page_id;
  UPDATE m10.resources SET deleted_at=clock_timestamp() WHERE id=p_page_id;
  UPDATE m01.pages SET page_order=page_order+offset_order WHERE book_id=p_book_id AND id<>p_page_id AND page_order>old_order
    AND EXISTS (SELECT 1 FROM m10.resources r WHERE r.id=m01.pages.id AND r.deleted_at IS NULL);
  UPDATE m01.pages SET page_order=page_order-offset_order-1,updated_at=clock_timestamp(),version=version+1
    WHERE book_id=p_book_id AND id<>p_page_id AND page_order>offset_order;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1,
    status=CASE WHEN published_publication_id IS NOT NULL THEN 'draft' ELSE status END WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref) VALUES(actor,p_command,'M01','photobook.page.delete',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id) VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.delete',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type) VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.deleted');
  RETURN p_page_id;
END;
$function$;

CREATE FUNCTION app_internal.restore_photobook_page(
  p_session_hash text,p_command uuid,p_book_id uuid,p_page_id uuid,p_expected_book_version bigint,p_expected_page_version bigint,p_confirmed boolean
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE actor uuid; book_resource m10.resources%ROWTYPE; page_resource m10.resources%ROWTYPE;
  current_book m01.photobooks%ROWTYPE; current_page m01.pages%ROWTYPE; recovery m01.page_recoveries%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE; fingerprint text; position bigint; active_count bigint; offset_order bigint; maximum_order bigint; book_revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL OR p_expected_book_version IS NULL OR p_expected_book_version<1
    OR p_expected_page_version IS NULL OR p_expected_page_version<1 OR p_confirmed IS DISTINCT FROM true THEN RAISE EXCEPTION 'invalid photobook page restore' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_page_id,p_expected_book_version,p_expected_page_version,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.restore' OR prior.request_hash<>fingerprint THEN RAISE EXCEPTION 'photobook page restore command conflict' USING ERRCODE='22023'; END IF;
    RETURN prior.result_ref;
  END IF;
  SELECT r.* INTO book_resource FROM m10.resources r WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook' AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  SELECT b.* INTO current_book FROM m01.photobooks b WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') FOR UPDATE;
  IF NOT FOUND OR book_resource.id IS NULL THEN RAISE EXCEPTION 'photobook page restore denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND NOT EXISTS (SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id WHERE g.resource_id=p_book_id
    AND g.grantee_id=actor AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active') THEN RAISE EXCEPTION 'photobook page restore denied' USING ERRCODE='42501'; END IF;
  SELECT p.* INTO current_page FROM m01.pages p WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  SELECT r.* INTO page_resource FROM m10.resources r WHERE r.id=p_page_id AND r.module='M01' AND r.kind='page' AND r.deleted_at IS NOT NULL AND r.access_mode='standard' FOR UPDATE;
  SELECT rec.* INTO recovery FROM m01.page_recoveries rec WHERE rec.page_id=p_page_id AND rec.book_id=p_book_id AND rec.restored_at IS NULL FOR UPDATE;
  IF NOT FOUND OR current_page.id IS NULL OR page_resource.id IS NULL THEN RAISE EXCEPTION 'photobook page restore denied' USING ERRCODE='42501'; END IF;
  IF book_resource.owner_id<>actor AND current_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id WHERE g.resource_id=p_page_id AND g.grantee_id=actor
      AND g.role='editor' AND g.revoked_at IS NULL AND s.state='active') THEN RAISE EXCEPTION 'photobook page restore denied' USING ERRCODE='42501'; END IF;
  IF current_book.version<>p_expected_book_version OR current_page.version<>p_expected_page_version THEN RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001'; END IF;
  SELECT count(*) INTO active_count FROM m01.pages p JOIN m10.resources r ON r.id=p.id AND r.deleted_at IS NULL WHERE p.book_id=p_book_id;
  SELECT least(recovery.original_page_order,active_count+1) INTO position;
  SELECT coalesce(max(p.page_order),0) INTO maximum_order FROM m01.pages p WHERE p.book_id=p_book_id;
  offset_order:=maximum_order+active_count+2;
  UPDATE m01.pages SET page_order=offset_order+maximum_order+1 WHERE id=p_page_id;
  UPDATE m01.pages SET page_order=page_order+offset_order WHERE book_id=p_book_id AND id<>p_page_id AND page_order>=position
    AND EXISTS (SELECT 1 FROM m10.resources r WHERE r.id=m01.pages.id AND r.deleted_at IS NULL);
  UPDATE m01.pages SET page_order=page_order-offset_order+1,updated_at=clock_timestamp(),version=version+1
    WHERE book_id=p_book_id AND id<>p_page_id AND page_order>=offset_order+position;
  UPDATE m01.pages SET page_order=position,updated_at=clock_timestamp(),version=version+1 WHERE id=p_page_id;
  UPDATE m10.resources SET deleted_at=NULL WHERE id=p_page_id;
  UPDATE m01.page_recoveries SET restored_at=clock_timestamp(),restored_by=actor WHERE page_id=p_page_id;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1,
    status=CASE WHEN published_publication_id IS NOT NULL THEN 'draft' ELSE status END WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref) VALUES(actor,p_command,'M01','photobook.page.restore',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id) VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.restore',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type) VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.restored');
  RETURN p_page_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.photobook_page_manager_state(text,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.delete_photobook_page(text,uuid,uuid,uuid,bigint,bigint,boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.restore_photobook_page(text,uuid,uuid,uuid,bigint,bigint,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.photobook_page_manager_state(text,uuid) TO ourspace_runtime;
GRANT EXECUTE ON FUNCTION app_internal.delete_photobook_page(text,uuid,uuid,uuid,bigint,bigint,boolean) TO ourspace_runtime;
GRANT EXECUTE ON FUNCTION app_internal.restore_photobook_page(text,uuid,uuid,uuid,bigint,bigint,boolean) TO ourspace_runtime;
