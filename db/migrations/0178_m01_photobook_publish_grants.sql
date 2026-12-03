ALTER TABLE m10.resource_grants
  ADD COLUMN can_publish boolean NOT NULL DEFAULT false;

ALTER TABLE m10.resource_grants
  ADD CONSTRAINT resource_grants_publish_only_editor
  CHECK (NOT can_publish OR role='editor');

CREATE FUNCTION app_internal.set_photobook_publish_grant(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_grantee_id uuid,
  p_can_publish boolean,
  p_expected_version bigint,
  p_confirmed boolean
)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_resource m10.resources%ROWTYPE;
  current_book m01.photobooks%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_grantee_id IS NULL
    OR p_can_publish IS NULL OR p_expected_version IS NULL OR p_expected_version<1
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'explicit photobook publish permission required' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_grantee_id,p_can_publish,p_expected_version,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.publish_grant' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook permission command conflict' USING ERRCODE='22023';
    END IF;
    RETURN true;
  END IF;

  SELECT r.* INTO book_resource FROM m10.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.owner_id=actor AND r.deleted_at IS NULL AND r.access_mode='standard'
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook permission denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM m01.photobooks b WHERE b.id=p_book_id FOR UPDATE;
  IF NOT FOUND OR current_book.status IN ('archived','trashed') THEN
    RAISE EXCEPTION 'photobook permission denied' USING ERRCODE='42501';
  END IF;
  IF current_book.version<>p_expected_version THEN RAISE EXCEPTION 'stale photobook version' USING ERRCODE='40001'; END IF;

  UPDATE m10.resource_grants g SET can_publish=p_can_publish
    WHERE g.resource_id=p_book_id AND g.grantee_id=p_grantee_id AND g.role='editor'
      AND g.revoked_at IS NULL
      AND EXISTS (SELECT 1 FROM m10.couple_memberships m JOIN m10.accounts a ON a.id=m.account_id
        WHERE m.space_id=g.space_id AND m.account_id=p_grantee_id AND a.state='active');
  IF NOT FOUND THEN RAISE EXCEPTION 'active editor grant required' USING ERRCODE='42501'; END IF;

  UPDATE m01.photobooks SET version=version+1,updated_at=clock_timestamp()
    WHERE id=p_book_id RETURNING version INTO revision;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.publish_grant',fingerprint,p_book_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01',CASE WHEN p_can_publish THEN 'photobook.publish_grant' ELSE 'photobook.publish_revoke' END,p_book_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,revision,CASE WHEN p_can_publish THEN 'photobook.publish_granted' ELSE 'photobook.publish_revoked' END);
  RETURN true;
END;
$function$;

CREATE OR REPLACE FUNCTION app_internal.publish_photobook(
  p_session_hash text,p_command uuid,p_book_id uuid,p_expected_version bigint,p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  current_book m01.photobooks%ROWTYPE;
  book_resource m10.resources%ROWTYPE;
  publication_id uuid;
  publication_version bigint;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_expected_version IS NULL OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook publication request' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_expected_version,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.publish' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook publication command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT r.* INTO book_resource FROM m10.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook publication denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM m01.photobooks b
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed')
      AND (book_resource.owner_id=actor OR EXISTS (SELECT 1 FROM m10.resource_grants g
        JOIN m10.couple_memberships m ON m.space_id=g.space_id AND m.account_id=g.grantee_id
        JOIN m10.accounts a ON a.id=m.account_id
        WHERE g.resource_id=b.id AND g.grantee_id=actor AND g.role='editor'
          AND g.can_publish AND g.revoked_at IS NULL AND a.state='active'))
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook publication denied' USING ERRCODE='42501'; END IF;
  IF current_book.version<>p_expected_version THEN RAISE EXCEPTION 'stale photobook version' USING ERRCODE='40001'; END IF;

  SELECT coalesce(max(p.publication_version),0)+1 INTO publication_version
    FROM m01.photobook_publications p WHERE p.book_id=p_book_id;
  publication_id:=gen_random_uuid();
  INSERT INTO m01.photobook_publications(id,book_id,publication_version,title,description,orientation,pages,published_by)
    SELECT publication_id,b.id,publication_version,b.title,b.description,b.orientation,
      coalesce((SELECT jsonb_agg(jsonb_build_object('id',pg.id,'pageOrder',pg.page_order,'title',pg.title,
        'content',pg.content,'version',pg.version) ORDER BY pg.page_order,pg.id)
        FROM m01.pages pg WHERE pg.book_id=b.id),'[]'::jsonb),actor
      FROM m01.photobooks b WHERE b.id=p_book_id;
  UPDATE m01.photobooks SET status='published',published_publication_id=publication_id,
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_book_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.publish',fingerprint,publication_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.publish',p_book_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,current_book.version+1,'photobook.published');
  RETURN publication_id;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.set_photobook_publish_grant(text,uuid,uuid,uuid,boolean,bigint,boolean),
  app_internal.publish_photobook(text,uuid,uuid,bigint,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.set_photobook_publish_grant(text,uuid,uuid,uuid,boolean,bigint,boolean),
  app_internal.publish_photobook(text,uuid,uuid,bigint,boolean) TO ourspace_runtime;
