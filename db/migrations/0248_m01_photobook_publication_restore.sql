CREATE TABLE m01.photobook_draft_revisions (
  id uuid PRIMARY KEY,
  book_id uuid NOT NULL REFERENCES m01.photobooks(id) ON DELETE RESTRICT,
  revision_number bigint NOT NULL CHECK (revision_number > 0),
  reason text NOT NULL CHECK (reason IN ('before_restore','restore')),
  source_publication_id uuid NOT NULL,
  snapshot jsonb NOT NULL CHECK (jsonb_typeof(snapshot) = 'object'),
  created_by uuid NOT NULL REFERENCES m10.accounts(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (book_id, revision_number),
  FOREIGN KEY (source_publication_id, book_id)
    REFERENCES m01.photobook_publications(id, book_id) ON DELETE RESTRICT
);
ALTER TABLE m01.photobook_draft_revisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE m01.photobook_draft_revisions FORCE ROW LEVEL SECURITY;
REVOKE ALL ON m01.photobook_draft_revisions FROM PUBLIC;
CREATE TRIGGER photobook_draft_revisions_immutable
  BEFORE UPDATE OR DELETE ON m01.photobook_draft_revisions
  FOR EACH ROW EXECUTE FUNCTION app_internal.reject_photobook_publication_mutation();

CREATE FUNCTION app_internal.restore_photobook_publication(
  p_session_hash text,
  p_command uuid,
  p_book_id uuid,
  p_publication_id uuid,
  p_expected_book_version bigint,
  p_confirmed boolean
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $function$
DECLARE
  actor uuid;
  current_book m01.photobooks%ROWTYPE;
  target m01.photobook_publications%ROWTYPE;
  prior app_internal.command_receipts%ROWTYPE;
  fingerprint text;
  result_revision uuid;
  base_revision bigint;
  order_offset bigint;
  page_record record;
  media_record record;
  page_count bigint;
BEGIN
  actor := app_internal.session_actor(p_session_hash);
  IF actor IS NULL OR p_command IS NULL OR p_book_id IS NULL OR p_publication_id IS NULL
    OR p_expected_book_version IS NULL OR p_expected_book_version < 1
    OR p_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'invalid photobook publication restore' USING ERRCODE='22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text || ':' || p_command::text, 0));
  fingerprint := encode(sha256(convert_to(jsonb_build_array(
    p_book_id,p_publication_id,p_expected_book_version,p_confirmed
  )::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts
    WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M01' OR prior.action<>'photobook.publication.restore'
      OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'photobook publication restore command conflict' USING ERRCODE='22023';
    END IF;
    RETURN prior.result_ref;
  END IF;

  SELECT b.* INTO current_book
    FROM m01.photobooks b JOIN m10.resources r ON r.id=b.id
    WHERE b.id=p_book_id AND b.status NOT IN ('archived','trashed')
      AND r.module='M01' AND r.kind='photobook' AND r.owner_id=actor
      AND r.deleted_at IS NULL AND r.access_mode='standard'
    FOR UPDATE OF b,r;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'photobook publication restore denied' USING ERRCODE='42501';
  END IF;
  IF current_book.version<>p_expected_book_version THEN
    RAISE EXCEPTION 'stale photobook version' USING ERRCODE='40001';
  END IF;

  SELECT * INTO target FROM m01.photobook_publications
    WHERE id=p_publication_id AND book_id=p_book_id FOR SHARE;
  IF NOT FOUND OR jsonb_array_length(target.pages)=0 THEN
    RAISE EXCEPTION 'photobook publication unavailable' USING ERRCODE='42501';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(target.pages) item
    WHERE jsonb_typeof(item) <> 'object'
      OR NOT pg_input_is_valid(item->>'id','uuid')
      OR NOT pg_input_is_valid(item->>'pageOrder','bigint')
      OR (item->>'pageOrder')::bigint < 1
      OR jsonb_typeof(item->'content') <> 'object'
      OR jsonb_typeof(item->'title') <> 'string'
  ) OR (SELECT count(DISTINCT (item->>'id')::uuid) FROM jsonb_array_elements(target.pages) item)
        <> jsonb_array_length(target.pages)
    OR (SELECT count(DISTINCT (item->>'pageOrder')::bigint) FROM jsonb_array_elements(target.pages) item)
        <> jsonb_array_length(target.pages) THEN
    RAISE EXCEPTION 'invalid photobook publication snapshot' USING ERRCODE='22023';
  END IF;

  FOR page_record IN
    SELECT DISTINCT parsed.id
    FROM (
      SELECT (item->>'id')::uuid AS id FROM jsonb_array_elements(target.pages) item
      UNION
      SELECT p.id FROM m01.pages p WHERE p.book_id=p_book_id
    ) parsed ORDER BY parsed.id
  LOOP
    PERFORM pg_advisory_xact_lock(hashtextextended(p_book_id::text||':'||page_record.id::text,0));
  END LOOP;

  PERFORM 1 FROM m01.pages p JOIN m10.resources r ON r.id=p.id
    WHERE p.book_id=p_book_id ORDER BY p.id FOR UPDATE OF p,r;

  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(target.pages) item
    LEFT JOIN m01.pages p ON p.id=(item->>'id')::uuid AND p.book_id=p_book_id
    LEFT JOIN m10.resources r ON r.id=p.id AND r.module='M01' AND r.kind='page'
      AND r.owner_id=current_book.owner_id
    WHERE p.id IS NULL OR r.id IS NULL
      OR (r.deleted_at IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM m01.page_recoveries recovery
        WHERE recovery.page_id=p.id AND recovery.book_id=p_book_id AND recovery.restored_at IS NULL
      ))
  ) THEN
    RAISE EXCEPTION 'photobook publication pages are no longer recoverable' USING ERRCODE='40001';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements(target.pages) page
    CROSS JOIN LATERAL jsonb_array_elements(CASE
      WHEN jsonb_typeof(page#>'{content,elements}')='array' THEN page#>'{content,elements}'
      ELSE '[]'::jsonb END) element
    WHERE element->>'type'='image' AND (
      NOT pg_input_is_valid(element->>'id','uuid')
      OR
      NOT pg_input_is_valid(element->>'mediaId','uuid')
      OR NOT EXISTS (
        SELECT 1 FROM m02.media media JOIN m10.resources resource ON resource.id=media.id
        WHERE media.id=CASE WHEN pg_input_is_valid(element->>'mediaId','uuid')
          THEN (element->>'mediaId')::uuid END
          AND resource.module='M02' AND resource.kind='media'
          AND resource.deleted_at IS NULL AND resource.access_mode='standard'
          AND app_internal.can_read_resource(p_session_hash,media.id)
      )
      OR (element->>'variantId' IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM m02.media_variants variant
        WHERE variant.id=CASE WHEN pg_input_is_valid(element->>'variantId','uuid')
          THEN (element->>'variantId')::uuid END
          AND variant.media_id=CASE WHEN pg_input_is_valid(element->>'mediaId','uuid')
            THEN (element->>'mediaId')::uuid END AND variant.state='ready'
      ))
    )
  ) THEN
    RAISE EXCEPTION 'photobook publication media is no longer readable' USING ERRCODE='42501';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements(target.pages) page
    JOIN m01.pages p ON p.id=(page->>'id')::uuid AND p.book_id=p_book_id
    CROSS JOIN LATERAL jsonb_array_elements(CASE
      WHEN jsonb_typeof(page#>'{content,elements}')='array' THEN page#>'{content,elements}'
      ELSE '[]'::jsonb END) element
    JOIN m02.media media ON media.id=CASE WHEN pg_input_is_valid(element->>'mediaId','uuid')
      THEN (element->>'mediaId')::uuid END
    JOIN m10.resources media_resource ON media_resource.id=media.id
    WHERE element->>'type'='image'
      AND EXISTS (
        SELECT 1 FROM m10.resource_grants audience
        JOIN m10.couple_spaces audience_space ON audience_space.id=audience.space_id
        WHERE audience.resource_id=CASE WHEN p.access_mode='private' THEN p.id ELSE p_book_id END
          AND audience.role IN ('viewer','commenter','editor')
          AND audience.revoked_at IS NULL AND audience_space.state='active'
          AND audience.grantee_id<>media_resource.owner_id
          AND NOT EXISTS (
            SELECT 1 FROM m10.resource_grants source_grant
            JOIN m10.couple_spaces source_space ON source_space.id=source_grant.space_id
            WHERE source_grant.resource_id=media.id AND source_grant.grantee_id=audience.grantee_id
              AND source_grant.role IN ('viewer','commenter','editor')
              AND source_grant.revoked_at IS NULL AND source_space.state='active'
          )
      )
  ) THEN
    RAISE EXCEPTION 'publication media is not shared with current page readers' USING ERRCODE='42501';
  END IF;

  SELECT count(*) INTO page_count FROM m01.pages WHERE book_id=p_book_id;
  SELECT coalesce(max(page_order),0)+page_count+1000 INTO order_offset
    FROM m01.pages WHERE book_id=p_book_id;

  INSERT INTO m01.photobook_draft_revisions(
    id,book_id,revision_number,reason,source_publication_id,snapshot,created_by
  )
  SELECT gen_random_uuid(),p_book_id,coalesce(max(revision_number),0)+1,'before_restore',
    p_publication_id,jsonb_build_object(
      'title',current_book.title,'description',current_book.description,
      'orientation',current_book.orientation,'bookVersion',current_book.version,
      'pages',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'id',p.id,'pageOrder',p.page_order,'title',p.title,'content',p.content,
        'version',p.version,'accessMode',p.access_mode,'deleted',r.deleted_at IS NOT NULL,
        'recoveryOrder',recovery.original_page_order
      ) ORDER BY p.page_order,p.id)
      FROM m01.pages p JOIN m10.resources r ON r.id=p.id
      LEFT JOIN m01.page_recoveries recovery ON recovery.page_id=p.id AND recovery.restored_at IS NULL
      WHERE p.book_id=p_book_id),'[]'::jsonb)
    ),actor
  FROM m01.photobook_draft_revisions WHERE book_id=p_book_id
  RETURNING revision_number INTO base_revision;

  INSERT INTO m01.photobook_draft_revisions(
    id,book_id,revision_number,reason,source_publication_id,snapshot,created_by
  ) VALUES (
    gen_random_uuid(),p_book_id,base_revision+1,'restore',p_publication_id,
    jsonb_build_object('title',target.title,'description',target.description,
      'orientation',target.orientation,'pages',target.pages),actor
  ) RETURNING id INTO result_revision;

  FOR page_record IN
    SELECT p.id,p.page_order FROM m01.pages p
    JOIN m10.resources r ON r.id=p.id AND r.deleted_at IS NULL
    WHERE p.book_id=p_book_id AND NOT EXISTS (
      SELECT 1 FROM jsonb_array_elements(target.pages) item WHERE (item->>'id')::uuid=p.id
    ) ORDER BY p.id
  LOOP
    UPDATE m01.page_recoveries SET original_page_order=page_record.page_order,
      deleted_by=actor,deleted_at=clock_timestamp(),restored_at=NULL,restored_by=NULL
      WHERE page_id=page_record.id AND restored_at IS NULL;
    IF NOT FOUND THEN
      INSERT INTO m01.page_recoveries(page_id,book_id,original_page_order,deleted_by)
        VALUES(page_record.id,p_book_id,page_record.page_order,actor);
    END IF;
  END LOOP;

  UPDATE m01.pages p SET page_order=order_offset+ordered.ordinal
    FROM (SELECT id,row_number() OVER (ORDER BY id) AS ordinal
      FROM m01.pages WHERE book_id=p_book_id) ordered
    WHERE p.id=ordered.id;

  UPDATE m10.resource_grants g SET revoked_at=clock_timestamp()
    WHERE g.resource_id IN (
      SELECT p.id FROM m01.pages p JOIN m10.resources r ON r.id=p.id AND r.deleted_at IS NULL
      WHERE p.book_id=p_book_id AND NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(target.pages) item WHERE (item->>'id')::uuid=p.id
      )
    ) AND g.revoked_at IS NULL;
  UPDATE m10.resources r SET deleted_at=clock_timestamp(),version=version+1
    WHERE r.id IN (
      SELECT p.id FROM m01.pages p WHERE p.book_id=p_book_id AND NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(target.pages) item WHERE (item->>'id')::uuid=p.id
      )
    ) AND r.deleted_at IS NULL;
  UPDATE m02.media_usage_links usage SET revoked_at=clock_timestamp(),revoked_by=actor
    WHERE usage.consumer_module='M01' AND usage.consumer_resource_id IN (
      SELECT p.id FROM m01.pages p WHERE p.book_id=p_book_id AND NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(target.pages) item WHERE (item->>'id')::uuid=p.id
      )
    ) AND usage.revoked_at IS NULL;

  UPDATE m10.resource_grants g SET revoked_at=clock_timestamp()
    WHERE g.resource_id IN (SELECT (item->>'id')::uuid FROM jsonb_array_elements(target.pages) item)
      AND g.revoked_at IS NULL
      AND EXISTS (SELECT 1 FROM m10.resources r WHERE r.id=g.resource_id AND r.deleted_at IS NOT NULL);
  UPDATE m10.resources r SET deleted_at=NULL,version=version+1
    WHERE r.id IN (SELECT (item->>'id')::uuid FROM jsonb_array_elements(target.pages) item)
      AND r.deleted_at IS NOT NULL;
  UPDATE m01.page_recoveries recovery SET restored_at=clock_timestamp(),restored_by=actor
    WHERE recovery.book_id=p_book_id AND recovery.restored_at IS NULL
      AND recovery.page_id IN (SELECT (item->>'id')::uuid FROM jsonb_array_elements(target.pages) item);

  UPDATE m01.pages p SET
      page_order=(item->>'pageOrder')::bigint,
      title=item->>'title',content=item->'content',updated_at=clock_timestamp(),
      version=p.version+1,collaboration_generation=p.collaboration_generation+1
    FROM jsonb_array_elements(target.pages) item
    WHERE p.id=(item->>'id')::uuid AND p.book_id=p_book_id;

  UPDATE m02.media_usage_links usage SET revoked_at=clock_timestamp(),revoked_by=actor
    WHERE usage.consumer_module='M01' AND usage.usage_type='photobook_page'
      AND usage.consumer_resource_id IN (SELECT p.id FROM m01.pages p WHERE p.book_id=p_book_id)
      AND usage.revoked_at IS NULL AND NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(target.pages) page
        CROSS JOIN LATERAL jsonb_array_elements(CASE
          WHEN jsonb_typeof(page#>'{content,elements}')='array' THEN page#>'{content,elements}'
          ELSE '[]'::jsonb END) element
        WHERE (page->>'id')::uuid=usage.consumer_resource_id
          AND element->>'type'='image' AND (element->>'id')::uuid=usage.placement_id
          AND (element->>'mediaId')::uuid=usage.media_id
          AND (element->>'variantId')::uuid IS NOT DISTINCT FROM usage.variant_id
      );

  FOR media_record IN
    SELECT (page->>'id')::uuid AS page_id,
      (element->>'id')::uuid AS element_id,
      (element->>'mediaId')::uuid AS media_id,
      CASE WHEN pg_input_is_valid(element->>'variantId','uuid')
        THEN (element->>'variantId')::uuid END AS variant_id
    FROM jsonb_array_elements(target.pages) page
    CROSS JOIN LATERAL jsonb_array_elements(CASE
      WHEN jsonb_typeof(page#>'{content,elements}')='array' THEN page#>'{content,elements}'
      ELSE '[]'::jsonb END) element
    WHERE element->>'type'='image'
      AND NOT EXISTS (
        SELECT 1 FROM m02.media_usage_links usage
        WHERE usage.media_id=(element->>'mediaId')::uuid
          AND usage.variant_id IS NOT DISTINCT FROM CASE WHEN pg_input_is_valid(element->>'variantId','uuid')
            THEN (element->>'variantId')::uuid END
          AND usage.consumer_module='M01' AND usage.consumer_resource_id=(page->>'id')::uuid
          AND usage.placement_id=(element->>'id')::uuid AND usage.usage_type='photobook_page'
          AND usage.revoked_at IS NULL
      )
  LOOP
    PERFORM app_internal.register_media_usage_link(
      p_session_hash,
      md5(p_command::text||':restore-media:'||media_record.page_id::text||':'||media_record.element_id::text)::uuid,
      media_record.media_id,media_record.variant_id,'M01',media_record.page_id,
      media_record.element_id,'photobook_page',true
    );
  END LOOP;

  UPDATE m01.photobooks SET title=target.title,description=target.description,
    orientation=target.orientation,status='draft',updated_at=clock_timestamp(),version=version+1
    WHERE id=p_book_id;
  UPDATE m10.resources SET version=version+1 WHERE id=p_book_id;

  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.publication.restore',fingerprint,result_revision);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.publication.restore',p_book_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book_id,current_book.version+1,'photobook.publication.restored');
  PERFORM pg_catalog.pg_notify('photobook_page_list_changed',p_book_id::text);
  RETURN result_revision;
END;
$function$;

REVOKE ALL ON FUNCTION app_internal.restore_photobook_publication(text,uuid,uuid,uuid,bigint,boolean) FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    GRANT EXECUTE ON FUNCTION app_internal.restore_photobook_publication(text,uuid,uuid,uuid,bigint,boolean)
      TO ourspace_runtime;
  END IF;
END;
$grant$;
