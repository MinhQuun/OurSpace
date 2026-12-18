CREATE TABLE photobooks.orientation_recoveries (
  id uuid PRIMARY KEY,
  book_id uuid NOT NULL REFERENCES photobooks.photobooks(id) ON DELETE RESTRICT,
  actor_id uuid NOT NULL REFERENCES account_platform.accounts(id) ON DELETE RESTRICT,
  previous_orientation text NOT NULL CHECK (previous_orientation IN ('portrait','landscape')),
  applied_orientation text NOT NULL CHECK (applied_orientation IN ('portrait','landscape')),
  applied_version bigint NOT NULL CHECK (applied_version > 0),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  restored_at timestamptz,
  restored_version bigint CHECK (restored_version > 0),
  CHECK (previous_orientation <> applied_orientation),
  CHECK ((restored_at IS NULL) = (restored_version IS NULL))
);

ALTER TABLE photobooks.orientation_recoveries ENABLE ROW LEVEL SECURITY;
ALTER TABLE photobooks.orientation_recoveries FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE photobooks.orientation_recoveries FROM PUBLIC, ourspace_runtime;

CREATE FUNCTION app_internal.set_photobook_orientation(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_expected_version bigint,
  p_orientation text,
  p_confirmed boolean
)
RETURNS TABLE(orientation text, book_version bigint, recovery_id uuid)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_resource account_platform.resources%ROWTYPE;
  current_book photobooks.photobooks%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  recovery photobooks.orientation_recoveries%ROWTYPE;
  fingerprint text;
  next_version bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL
    OR p_expected_version IS NULL OR p_expected_version<1
    OR p_orientation IS NULL OR p_orientation NOT IN ('portrait','landscape')
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook orientation change' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_book_id,p_expected_version,p_orientation,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.orientation'
      OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook orientation command conflict' USING ERRCODE='22023';
    END IF;
    SELECT * INTO recovery FROM photobooks.orientation_recoveries r
      WHERE r.id=prior.result_ref AND r.book_id=p_book_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'photobook orientation recovery unavailable' USING ERRCODE='23505'; END IF;
    RETURN QUERY SELECT recovery.applied_orientation,recovery.applied_version,recovery.id;
    RETURN;
  END IF;

  SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook orientation denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') FOR UPDATE;
  IF NOT FOUND OR NOT (
    book_resource.owner_id=actor OR EXISTS (
      SELECT 1 FROM account_platform.resource_grants g
      JOIN account_platform.couple_memberships m
        ON m.space_id=g.space_id AND m.account_id=g.grantee_id
      JOIN account_platform.accounts a ON a.id=m.account_id
      WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND a.state='active'
    )
  ) THEN RAISE EXCEPTION 'photobook orientation denied' USING ERRCODE='42501'; END IF;
  IF current_book.version<>p_expected_version THEN
    RAISE EXCEPTION 'stale photobook version' USING ERRCODE='40001';
  END IF;
  IF current_book.orientation=p_orientation THEN
    RAISE EXCEPTION 'photobook orientation is unchanged' USING ERRCODE='22023';
  END IF;

  INSERT INTO photobooks.orientation_recoveries(
    id,book_id,actor_id,previous_orientation,applied_orientation,applied_version
  ) VALUES (
    gen_random_uuid(),p_book_id,actor,current_book.orientation,p_orientation,current_book.version+1
  ) RETURNING * INTO recovery;
  UPDATE photobooks.photobooks SET orientation=p_orientation,
    status=CASE WHEN status='published' THEN 'draft' ELSE status END,
    updated_at=clock_timestamp(),version=version+1
    WHERE id=p_book_id RETURNING version INTO next_version;
  UPDATE account_platform.resources SET version=version+1 WHERE id=p_book_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.orientation',fingerprint,recovery.id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.orientation',p_book_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,next_version,'photobook.orientation_changed');
  RETURN QUERY SELECT p_orientation,next_version,recovery.id;
END;
$function$;

CREATE FUNCTION app_internal.restore_photobook_orientation(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_expected_version bigint,
  p_recovery_id uuid,
  p_confirmed boolean
)
RETURNS TABLE(orientation text, book_version bigint, recovery_id uuid)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_resource account_platform.resources%ROWTYPE;
  current_book photobooks.photobooks%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  recovery photobooks.orientation_recoveries%ROWTYPE;
  fingerprint text;
  next_version bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL
    OR p_expected_version IS NULL OR p_expected_version<1 OR p_recovery_id IS NULL
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook orientation restore' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(
    p_book_id,p_expected_version,p_recovery_id,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.orientation_restore'
      OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook orientation restore conflict' USING ERRCODE='22023';
    END IF;
    SELECT * INTO recovery FROM photobooks.orientation_recoveries r
      WHERE r.id=prior.result_ref AND r.book_id=p_book_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'photobook orientation recovery unavailable' USING ERRCODE='23505'; END IF;
    RETURN QUERY SELECT recovery.previous_orientation,recovery.restored_version,recovery.id;
    RETURN;
  END IF;

  SELECT r.* INTO book_resource FROM account_platform.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook orientation restore denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM photobooks.photobooks b
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') FOR UPDATE;
  IF NOT FOUND OR NOT (
    book_resource.owner_id=actor OR EXISTS (
      SELECT 1 FROM account_platform.resource_grants g
      JOIN account_platform.couple_memberships m
        ON m.space_id=g.space_id AND m.account_id=g.grantee_id
      JOIN account_platform.accounts a ON a.id=m.account_id
      WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND a.state='active'
    )
  ) THEN RAISE EXCEPTION 'photobook orientation restore denied' USING ERRCODE='42501'; END IF;
  IF current_book.version<>p_expected_version THEN
    RAISE EXCEPTION 'stale photobook version' USING ERRCODE='40001';
  END IF;
  SELECT * INTO recovery FROM photobooks.orientation_recoveries r
    WHERE r.id=p_recovery_id AND r.book_id=p_book_id
      AND r.restored_at IS NULL FOR UPDATE;
  IF NOT FOUND OR current_book.orientation<>recovery.applied_orientation THEN
    RAISE EXCEPTION 'photobook orientation recovery conflict' USING ERRCODE='40001';
  END IF;
  UPDATE photobooks.photobooks SET orientation=recovery.previous_orientation,
    updated_at=clock_timestamp(),version=version+1
    WHERE id=p_book_id RETURNING version INTO next_version;
  UPDATE account_platform.resources SET version=version+1 WHERE id=p_book_id;
  UPDATE photobooks.orientation_recoveries SET restored_at=clock_timestamp(),restored_version=next_version
    WHERE id=recovery.id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.orientation_restore',fingerprint,recovery.id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.orientation_restore',p_book_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,next_version,'photobook.orientation_restored');
  RETURN QUERY SELECT recovery.previous_orientation,next_version,recovery.id;
END;
$function$;

CREATE FUNCTION app_internal.list_photobook_orientation_recoveries(
  p_session_hash text,
  p_book_id uuid
)
RETURNS TABLE(id uuid, previous_orientation text, applied_orientation text, created_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_book_id IS NULL THEN
    RAISE EXCEPTION 'invalid photobook orientation recovery list' USING ERRCODE='22023';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM account_platform.resources r
    JOIN photobooks.photobooks b ON b.id=r.id
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND b.status NOT IN ('archived','trashed')
      AND (r.owner_id=actor OR EXISTS (
        SELECT 1 FROM account_platform.resource_grants g
        JOIN account_platform.couple_memberships m
          ON m.space_id=g.space_id AND m.account_id=g.grantee_id
        JOIN account_platform.accounts a ON a.id=m.account_id
        WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
          AND g.revoked_at IS NULL AND a.state='active'
      ))
  ) THEN RAISE EXCEPTION 'photobook orientation recovery list denied' USING ERRCODE='42501'; END IF;
  RETURN QUERY SELECT r.id,r.previous_orientation,r.applied_orientation,r.created_at
    FROM photobooks.orientation_recoveries r
    WHERE r.book_id=p_book_id AND r.restored_at IS NULL
    ORDER BY r.created_at DESC,r.id DESC LIMIT 10;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.set_photobook_orientation(text,uuid,uuid,bigint,text,boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.restore_photobook_orientation(text,uuid,uuid,bigint,uuid,boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_internal.list_photobook_orientation_recoveries(text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.set_photobook_orientation(text,uuid,uuid,bigint,text,boolean) TO ourspace_runtime;
GRANT EXECUTE ON FUNCTION app_internal.restore_photobook_orientation(text,uuid,uuid,bigint,uuid,boolean) TO ourspace_runtime;
GRANT EXECUTE ON FUNCTION app_internal.list_photobook_orientation_recoveries(text,uuid) TO ourspace_runtime;
