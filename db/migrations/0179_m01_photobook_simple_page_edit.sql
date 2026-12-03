CREATE FUNCTION app_internal.edit_photobook_page_text(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_page_id uuid,
  p_expected_page_version bigint,
  p_element_id uuid,
  p_title text,
  p_text text,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  book_resource m10.resources%ROWTYPE;
  page_resource m10.resources%ROWTYPE;
  current_book m01.photobooks%ROWTYPE;
  current_page m01.pages%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  elements jsonb;
  updated_elements jsonb;
  book_revision bigint;
BEGIN
  actor:=app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_page_id IS NULL
    OR p_expected_page_version IS NULL OR p_expected_page_version<1 OR p_element_id IS NULL
    OR p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 120
    OR p_title ~ '^[[:space:]]*$' OR p_text IS NULL OR length(p_text)>10000
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook page edit' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_book_id,p_page_id,p_expected_page_version,
    p_element_id,p_title,p_text,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.page.edit' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook page edit command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT r.* INTO book_resource FROM m10.resources r
    WHERE r.id=p_book_id AND r.module='M01' AND r.kind='photobook'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook edit denied' USING ERRCODE='42501'; END IF;
  SELECT b.* INTO current_book FROM m01.photobooks b
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed') FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook edit denied' USING ERRCODE='42501'; END IF;

  IF book_resource.owner_id<>actor AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_book_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
  ) THEN
    RAISE EXCEPTION 'photobook edit denied' USING ERRCODE='42501';
  END IF;

  SELECT r.* INTO page_resource FROM m10.resources r
    WHERE r.id=p_page_id AND r.module='M01' AND r.kind='page'
      AND r.deleted_at IS NULL AND r.access_mode='standard'
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE='42501'; END IF;
  SELECT p.* INTO current_page FROM m01.pages p
    WHERE p.id=p_page_id AND p.book_id=p_book_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE='42501'; END IF;

  IF book_resource.owner_id<>actor AND current_page.access_mode='private' AND NOT EXISTS (
    SELECT 1 FROM m10.resource_grants g JOIN m10.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_page_id AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active'
  ) THEN
    RAISE EXCEPTION 'photobook page edit denied' USING ERRCODE='42501';
  END IF;
  IF current_page.version<>p_expected_page_version THEN
    RAISE EXCEPTION 'stale photobook page version' USING ERRCODE='40001';
  END IF;

  elements:=coalesce(current_page.content->'elements','[]'::jsonb);
  IF jsonb_typeof(elements)<>'array' THEN
    RAISE EXCEPTION 'invalid photobook page content' USING ERRCODE='22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(elements) e
    WHERE e->>'id'=p_element_id::text AND e->>'type'<>'text') THEN
    RAISE EXCEPTION 'element is not editable text' USING ERRCODE='22023';
  END IF;
  SELECT coalesce(jsonb_agg(CASE WHEN e->>'id'=p_element_id::text
      THEN jsonb_set(e,'{text}',to_jsonb(p_text),true) ELSE e END ORDER BY ord),'[]'::jsonb)
    INTO updated_elements
    FROM jsonb_array_elements(elements) WITH ORDINALITY AS item(e,ord);
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(elements) e WHERE e->>'id'=p_element_id::text) THEN
    updated_elements:=updated_elements||jsonb_build_array(jsonb_build_object(
      'id',p_element_id,'type','text','text',p_text));
  END IF;

  UPDATE m01.pages SET title=p_title,
    content=jsonb_set(current_page.content,'{elements}',updated_elements,true),
    updated_at=clock_timestamp(),version=version+1
    WHERE id=p_page_id;
  UPDATE m01.photobooks SET updated_at=clock_timestamp(),version=version+1,
    status=CASE WHEN published_publication_id IS NOT NULL THEN 'draft' ELSE status END
    WHERE id=p_book_id RETURNING version INTO book_revision;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.page.edit',fingerprint,p_page_id);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.page.edit',p_page_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,book_revision,'photobook.page.updated');
  RETURN p_page_id;
END;
$function$;

CREATE OR REPLACE FUNCTION app_internal.list_photobooks(p_session_hash text)
RETURNS TABLE(
  id uuid,title text,description text,orientation text,status text,created_at timestamptz,
  updated_at timestamptz,version bigint,opening_page_id uuid
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT b.id,
    CASE WHEN owner_or_editor.allowed THEN b.title ELSE publication.title END,
    CASE WHEN owner_or_editor.allowed THEN b.description ELSE publication.description END,
    CASE WHEN owner_or_editor.allowed THEN b.orientation ELSE publication.orientation END,
    CASE WHEN owner_or_editor.allowed THEN b.status ELSE 'published' END,
    CASE WHEN owner_or_editor.allowed THEN b.created_at ELSE publication.published_at END,
    CASE WHEN owner_or_editor.allowed THEN b.updated_at ELSE publication.published_at END,
    CASE WHEN owner_or_editor.allowed THEN b.version ELSE publication.publication_version END,
    (SELECT (item.page->>'id')::uuid
       FROM jsonb_array_elements(CASE WHEN owner_or_editor.allowed THEN
         coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'pageOrder',p.page_order)
           ORDER BY p.page_order,p.id) FROM m01.pages p WHERE p.book_id=b.id
             AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)),'[]'::jsonb)
         ELSE publication.pages END) WITH ORDINALITY AS item(page,ordinal)
       WHERE EXISTS (SELECT 1 FROM m01.pages p WHERE p.id=(item.page->>'id')::uuid
         AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id))
       ORDER BY item.ordinal LIMIT 1)
  FROM m01.photobooks b JOIN m10.resources r ON r.id=b.id
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
  LEFT JOIN LATERAL (
    SELECT true AS allowed WHERE r.owner_id=caller.actor OR EXISTS (
      SELECT 1 FROM m10.resource_grants g WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
        AND g.role='editor' AND g.revoked_at IS NULL)
  ) owner_or_editor ON true
  LEFT JOIN m01.photobook_publications publication
    ON publication.id=b.published_publication_id AND publication.book_id=b.id
  WHERE caller.actor IS NOT NULL AND r.deleted_at IS NULL
    AND app_internal.can_read_resource(p_session_hash,b.id)
    AND ((owner_or_editor.allowed AND b.status NOT IN ('archived','trashed')) OR
      (b.status<>'trashed' AND publication.id IS NOT NULL AND EXISTS (SELECT 1 FROM m10.resource_grants g
        WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
          AND g.role IN ('viewer','commenter') AND g.revoked_at IS NULL)))
  ORDER BY b.updated_at DESC,b.id DESC;
$function$;

DROP FUNCTION app_internal.read_photobook(text,uuid);
CREATE FUNCTION app_internal.read_photobook(p_session_hash text,p_book_id uuid)
RETURNS TABLE(
  id uuid,title text,description text,orientation text,status text,created_at timestamptz,
  updated_at timestamptz,version bigint,pages jsonb,can_edit boolean
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT b.id,
    CASE WHEN owner_or_editor.allowed THEN b.title ELSE publication.title END,
    CASE WHEN owner_or_editor.allowed THEN b.description ELSE publication.description END,
    CASE WHEN owner_or_editor.allowed THEN b.orientation ELSE publication.orientation END,
    CASE WHEN owner_or_editor.allowed THEN b.status ELSE 'published' END,
    CASE WHEN owner_or_editor.allowed THEN b.created_at ELSE publication.published_at END,
    CASE WHEN owner_or_editor.allowed THEN b.updated_at ELSE publication.published_at END,
    CASE WHEN owner_or_editor.allowed THEN b.version ELSE publication.publication_version END,
    CASE WHEN owner_or_editor.allowed THEN
      coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'pageOrder',p.page_order,'title',p.title,
        'content',p.content,'version',p.version) ORDER BY p.page_order,p.id)
        FROM m01.pages p WHERE p.book_id=b.id
          AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)),'[]'::jsonb)
      ELSE coalesce((SELECT jsonb_agg(item.page ORDER BY item.ordinal)
        FROM jsonb_array_elements(publication.pages) WITH ORDINALITY AS item(page,ordinal)
        JOIN m01.pages p ON p.id=(item.page->>'id')::uuid
        WHERE p.book_id=b.id AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)),'[]'::jsonb)
    END,
    coalesce(owner_or_editor.allowed,false)
  FROM m01.photobooks b JOIN m10.resources r ON r.id=b.id
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
  LEFT JOIN LATERAL (
    SELECT true AS allowed WHERE r.owner_id=caller.actor OR EXISTS (
      SELECT 1 FROM m10.resource_grants g WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
        AND g.role='editor' AND g.revoked_at IS NULL)
  ) owner_or_editor ON true
  LEFT JOIN m01.photobook_publications publication
    ON publication.id=b.published_publication_id AND publication.book_id=b.id
  WHERE b.id=p_book_id AND caller.actor IS NOT NULL AND r.deleted_at IS NULL
    AND app_internal.can_read_resource(p_session_hash,b.id)
    AND ((owner_or_editor.allowed AND b.status NOT IN ('archived','trashed')) OR
      (publication.id IS NOT NULL AND b.status<>'trashed' AND EXISTS (
        SELECT 1 FROM m10.resource_grants g WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
          AND g.role IN ('viewer','commenter') AND g.revoked_at IS NULL)));
$function$;

REVOKE ALL ON FUNCTION app_internal.read_photobook(text,uuid),app_internal.list_photobooks(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.read_photobook(text,uuid),app_internal.list_photobooks(text)
  TO ourspace_runtime;

ALTER TABLE app_internal.pairing_request_policies
  DROP CONSTRAINT pairing_request_policies_action_check;
ALTER TABLE app_internal.pairing_request_policies
  ADD CONSTRAINT pairing_request_policies_action_check
  CHECK (action IN (
    'list','create','inspect','accept','reject','revoke','confirm','spaces_list','disconnect',
    'permission_inspect','permission_list','permission_grant','permission_revoke','binary_download',
    'profile_read','profile_update','profile_partner','profile_grants','profile_share','profile_revoke',
    'profile_couple','profile_couple_history','profile_couple_update','profile_preferences',
    'profile_preferences_update','notifications_list','notifications_count','notifications_read',
    'notifications_hide','notifications_read_all','notifications_preferences',
    'notifications_preferences_update','trash_list','trash_restore','trash_purge','trash_purge_expired',
    'export_jobs_create','export_jobs_list','backup_jobs_create','backup_jobs_list','restore_jobs_create',
    'restore_jobs_list','export_account_create','export_account_download','media_share',
    'media_upload_begin','media_upload_status','media_upload_bytes','media_upload_cancel',
    'media_upload_reuse','media_list','media_preview','media_album_create','media_album_list',
    'media_album_add','media_album_remove','media_album_update','media_variant_save',
    'media_variant_list','media_variant_read','media_variant_source_dimensions',
    'media_original_download','media_storage_dashboard','media_picker_list',
    'media_album_export_metadata','media_export_request','media_export_list',
    'photobook_create','photobook_read','photobook_publish','photobook_edit'
  ));
INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('photobook_edit',120,60) ON CONFLICT (action) DO NOTHING;

REVOKE ALL ON FUNCTION app_internal.edit_photobook_page_text(text,uuid,uuid,uuid,bigint,uuid,text,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.edit_photobook_page_text(text,uuid,uuid,uuid,bigint,uuid,text,text,boolean)
  TO ourspace_runtime;
