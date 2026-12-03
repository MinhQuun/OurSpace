-- M01: immutable publications are separate from the editable Book/Page rows.
ALTER TABLE m01.photobooks
  ADD COLUMN published_publication_id uuid;

ALTER TABLE m01.pages
  ADD COLUMN access_mode text NOT NULL DEFAULT 'inherited'
  CHECK (access_mode IN ('inherited','private'));

CREATE TABLE m01.photobook_publications (
  id uuid PRIMARY KEY,
  book_id uuid NOT NULL REFERENCES m01.photobooks(id) ON DELETE RESTRICT,
  publication_version bigint NOT NULL CHECK (publication_version > 0),
  title text NOT NULL,
  description text,
  orientation text NOT NULL CHECK (orientation IN ('portrait','landscape')),
  pages jsonb NOT NULL CHECK (jsonb_typeof(pages)='array'),
  published_by uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  published_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(book_id,publication_version),
  UNIQUE(id,book_id)
);

ALTER TABLE m01.photobooks
  ADD CONSTRAINT photobooks_current_publication_fk
  FOREIGN KEY (published_publication_id,id)
  REFERENCES m01.photobook_publications(id,book_id)
  ON DELETE RESTRICT;

ALTER TABLE m01.photobook_publications ENABLE ROW LEVEL SECURITY;
ALTER TABLE m01.photobook_publications FORCE ROW LEVEL SECURITY;
REVOKE ALL ON m01.photobook_publications FROM PUBLIC;

CREATE FUNCTION app_internal.reject_photobook_publication_mutation()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $function$
BEGIN
  RAISE EXCEPTION 'photobook publication is immutable' USING ERRCODE='23514';
END;
$function$;

CREATE TRIGGER photobook_publications_immutable
BEFORE UPDATE OR DELETE ON m01.photobook_publications
FOR EACH ROW EXECUTE FUNCTION app_internal.reject_photobook_publication_mutation();
REVOKE ALL ON FUNCTION app_internal.reject_photobook_publication_mutation() FROM PUBLIC;

CREATE FUNCTION app_internal.publish_photobook(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_expected_version bigint,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  current_book m01.photobooks%ROWTYPE;
  publication_id uuid;
  publication_version bigint;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_expected_version IS NULL OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook publication request' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text, 0));
  fingerprint := encode(sha256(convert_to(jsonb_build_array(p_book_id,p_expected_version,p_confirmed)::text, 'UTF8')), 'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module <> 'M01' OR prior.action <> 'photobook.publish' OR prior.request_hash <> fingerprint THEN
      RAISE EXCEPTION 'photobook publication command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT b.* INTO current_book
    FROM m01.photobooks b JOIN m10.resources r ON r.id=b.id
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed')
      AND r.owner_id=actor AND r.deleted_at IS NULL
      AND r.access_mode='standard' FOR UPDATE OF b;
  IF NOT FOUND THEN RAISE EXCEPTION 'photobook publication denied' USING ERRCODE='42501'; END IF;
  IF current_book.version <> p_expected_version THEN RAISE EXCEPTION 'stale photobook version' USING ERRCODE='40001'; END IF;

  SELECT coalesce(max(p.publication_version),0)+1 INTO publication_version
    FROM m01.photobook_publications p WHERE p.book_id=p_book_id;
  publication_id := gen_random_uuid();
  INSERT INTO m01.photobook_publications(id,book_id,publication_version,title,description,orientation,pages,published_by)
    SELECT publication_id,b.id,publication_version,b.title,b.description,b.orientation,
      coalesce((SELECT jsonb_agg(jsonb_build_object(
        'id',pg.id,'pageOrder',pg.page_order,'title',pg.title,'content',pg.content,'version',pg.version
      ) ORDER BY pg.page_order,pg.id) FROM m01.pages pg WHERE pg.book_id=b.id),'[]'::jsonb),actor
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

CREATE FUNCTION app_internal.can_read_photobook_page(p_session_hash text,p_book_id uuid,p_page_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
  SELECT EXISTS (
    SELECT 1 FROM m01.pages p
    JOIN m01.photobooks b ON b.id=p.book_id
    JOIN m10.resources book_resource ON book_resource.id=b.id
    CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
    WHERE p.id=p_page_id AND p.book_id=p_book_id AND caller.actor IS NOT NULL
      AND app_internal.can_read_resource(p_session_hash,p_book_id)
      AND (p.access_mode='inherited' OR app_internal.can_read_resource(p_session_hash,p.id))
  );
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
         coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'pageOrder',p.page_order) ORDER BY p.page_order,p.id)
           FROM m01.pages p WHERE p.book_id=b.id AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)),'[]'::jsonb)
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
  LEFT JOIN m01.photobook_publications publication ON publication.id=b.published_publication_id AND publication.book_id=b.id
  WHERE caller.actor IS NOT NULL AND r.deleted_at IS NULL AND app_internal.can_read_resource(p_session_hash,b.id)
    AND ((owner_or_editor.allowed AND b.status NOT IN ('archived','trashed')) OR
      (publication.id IS NOT NULL AND b.status='published' AND EXISTS (
        SELECT 1 FROM m10.resource_grants g WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
          AND g.role IN ('viewer','commenter') AND g.revoked_at IS NULL)))
  ORDER BY b.updated_at DESC,b.id DESC;
$function$;

CREATE OR REPLACE FUNCTION app_internal.read_photobook(p_session_hash text,p_book_id uuid)
RETURNS TABLE(
  id uuid,title text,description text,orientation text,status text,created_at timestamptz,
  updated_at timestamptz,version bigint,pages jsonb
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
      coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'pageOrder',p.page_order,'title',p.title,'content',p.content,'version',p.version)
        ORDER BY p.page_order,p.id) FROM m01.pages p WHERE p.book_id=b.id
        AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)),'[]'::jsonb)
      ELSE coalesce((SELECT jsonb_agg(item.page ORDER BY item.ordinal)
        FROM jsonb_array_elements(publication.pages) WITH ORDINALITY AS item(page,ordinal)
        JOIN m01.pages p ON p.id=(item.page->>'id')::uuid
        WHERE p.book_id=b.id AND app_internal.can_read_photobook_page(p_session_hash,b.id,p.id)),'[]'::jsonb)
    END
  FROM m01.photobooks b JOIN m10.resources r ON r.id=b.id
  CROSS JOIN LATERAL (SELECT app_internal.session_actor(p_session_hash) AS actor) caller
  LEFT JOIN LATERAL (
    SELECT true AS allowed WHERE r.owner_id=caller.actor OR EXISTS (
      SELECT 1 FROM m10.resource_grants g WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
        AND g.role='editor' AND g.revoked_at IS NULL)
  ) owner_or_editor ON true
  LEFT JOIN m01.photobook_publications publication ON publication.id=b.published_publication_id AND publication.book_id=b.id
  WHERE b.id=p_book_id AND caller.actor IS NOT NULL AND r.deleted_at IS NULL
    AND app_internal.can_read_resource(p_session_hash,b.id)
    AND ((owner_or_editor.allowed AND b.status NOT IN ('archived','trashed')) OR
      (publication.id IS NOT NULL AND b.status='published' AND EXISTS (
        SELECT 1 FROM m10.resource_grants g WHERE g.resource_id=b.id AND g.grantee_id=caller.actor
          AND g.role IN ('viewer','commenter') AND g.revoked_at IS NULL)));
$function$;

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
    'photobook_create','photobook_read','photobook_publish'
  ));
INSERT INTO app_internal.pairing_request_policies(action,max_requests,window_seconds)
VALUES ('photobook_publish',10,60) ON CONFLICT (action) DO NOTHING;

REVOKE ALL ON FUNCTION app_internal.publish_photobook(text,uuid,uuid,bigint,boolean),
  app_internal.can_read_photobook_page(text,uuid,uuid),
  app_internal.list_photobooks(text),app_internal.read_photobook(text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.publish_photobook(text,uuid,uuid,bigint,boolean),
  app_internal.can_read_photobook_page(text,uuid,uuid),
  app_internal.list_photobooks(text),app_internal.read_photobook(text,uuid)
  TO ourspace_runtime;
