-- M01 PB-06. Bind slots to the IDs actually allocated by each template
-- constructor. Never infer a slot from an Advanced element's position or shape.
CREATE FUNCTION app_internal.with_photobook_template_slots(p_content jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog,pg_temp AS $fn$
  SELECT p_content || jsonb_build_object('templateSlotIds',
    coalesce(jsonb_agg(item->'id' ORDER BY ordinal),'[]'::jsonb))
  FROM jsonb_array_elements(p_content->'elements') WITH ORDINALITY AS items(item,ordinal)
$fn$;
REVOKE ALL ON FUNCTION app_internal.with_photobook_template_slots(jsonb) FROM PUBLIC,ourspace_runtime;

DO $migration$
DECLARE
  constructor regprocedure;
  original text;
  expression text;
BEGIN
  FOREACH constructor IN ARRAY ARRAY[
    'app_internal.register_photobook_with_presentation(text,uuid,text,text,text,text,text,jsonb)'::regprocedure,
    'app_internal.register_photobook_presentation_base(text,uuid,text,text,text,text,text,text,jsonb)'::regprocedure,
    'app_internal.create_photobook_page_from_template(text,uuid,uuid,bigint,text,jsonb)'::regprocedure,
    'app_internal.apply_photobook_template_to_page(text,uuid,uuid,uuid,bigint,bigint,text,jsonb,boolean)'::regprocedure
  ] LOOP
    original:=pg_get_functiondef(constructor);
    expression:=substring(original FROM
      $pattern$jsonb_build_object\(\s*'templateId',\s*p_template_id,\s*'elements',\s*coalesce\([^;]+'\[\]'::jsonb\)\s*\)$pattern$);
    IF expression IS NULL OR strpos(expression,'gen_random_uuid()')=0 THEN
      RAISE EXCEPTION 'Template constructor changed: %',constructor;
    END IF;
    EXECUTE replace(original,expression,'app_internal.with_photobook_template_slots('||expression||')');
  END LOOP;
END;
$migration$;

-- Only a server-generated receipt can restore a placeholder or prior picture.
-- Reverse operations create their own receipt so that Redo follows the same path.
CREATE TABLE app_internal.photobook_slot_changes (
  actor_id uuid NOT NULL,
  session_id uuid NOT NULL,
  command_id uuid NOT NULL,
  page_id uuid NOT NULL REFERENCES photobooks.pages(id) ON DELETE CASCADE,
  element_id uuid NOT NULL,
  before_value jsonb NOT NULL,
  after_value jsonb NOT NULL,
  expires_at timestamptz NOT NULL,
  PRIMARY KEY(actor_id, command_id)
);
CREATE INDEX photobook_slot_changes_expiry ON app_internal.photobook_slot_changes(expires_at);
ALTER TABLE app_internal.photobook_slot_changes ENABLE ROW LEVEL SECURITY;
ALTER TABLE app_internal.photobook_slot_changes FORCE ROW LEVEL SECURITY;
REVOKE ALL ON app_internal.photobook_slot_changes FROM PUBLIC,ourspace_runtime;

CREATE FUNCTION app_internal.replace_photobook_slot_photo(
  p_session_hash text, p_command uuid, p_book uuid, p_page uuid, p_version bigint,
  p_element uuid, p_media uuid, p_variant uuid, p_reverse uuid,
  p_confirmed boolean, p_lease_hash text
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $fn$
DECLARE
  actor uuid := app_internal.session_actor(p_session_hash);
  current_session uuid;
  session_expiry timestamptz;
  lease_expiry timestamptz;
  owner_id_value uuid;
  source_owner uuid;
  audience uuid;
  target photobooks.pages%ROWTYPE;
  earlier app_internal.photobook_slot_changes%ROWTYPE;
  receipt app_internal.command_receipts%ROWTYPE;
  replay boolean;
  fingerprint text;
  old_item jsonb;
  new_item jsonb;
  position_no integer;
  source_media uuid;
  source_variant uuid;
  old_usage uuid;
  book_revision bigint;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'Session denied' USING ERRCODE='42501'; END IF;
  IF p_command IS NULL OR p_book IS NULL OR p_page IS NULL OR p_element IS NULL
    OR p_version IS NULL OR p_version<1 OR p_confirmed IS DISTINCT FROM true
    OR p_lease_hash IS NULL OR p_lease_hash !~ '^[0-9a-f]{64}$'
    OR (p_reverse IS NULL AND (p_media IS NULL OR p_variant IS NULL))
    OR (p_reverse IS NOT NULL AND (p_media IS NOT NULL OR p_variant IS NOT NULL)) THEN
    RAISE EXCEPTION 'Invalid slot command' USING ERRCODE='22023';
  END IF;
  SELECT id,expires_at INTO current_session,session_expiry FROM account_platform.sessions
    WHERE token_hash=p_session_hash AND account_id=actor AND revoked_at IS NULL
      AND expires_at>clock_timestamp() FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Expired session' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(current_session,p_book,p_page,p_version,
    p_element,p_media,p_variant,p_reverse,p_confirmed)::text,'UTF8')),'hex');
  SELECT * INTO receipt FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  replay:=FOUND;
  IF replay AND (receipt.module<>'M01' OR receipt.action<>'photobook.slot.photo'
      OR receipt.request_hash<>fingerprint) THEN
    RAISE EXCEPTION 'Slot command conflict' USING ERRCODE='22023';
  END IF;
  IF NOT replay THEN
    SELECT expires_at INTO lease_expiry FROM photobooks.photobook_element_edit_leases
      WHERE page_id=p_page AND element_id=p_element AND actor_id=actor
        AND session_id=current_session AND lease_token_hash=p_lease_hash
        AND expires_at>clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Slot lease denied' USING ERRCODE='42501'; END IF;
  END IF;
  SELECT r.owner_id INTO owner_id_value FROM account_platform.resources r
    WHERE id=p_book AND module='M01' AND kind='photobook' AND deleted_at IS NULL
      AND access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Book denied' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM photobooks.photobooks WHERE id=p_book AND status='draft' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Draft denied' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM account_platform.resources WHERE id=p_page AND module='M01'
    AND kind='page' AND deleted_at IS NULL AND access_mode='standard' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Page denied' USING ERRCODE='42501'; END IF;
  SELECT * INTO target FROM photobooks.pages WHERE id=p_page AND book_id=p_book FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Page denied' USING ERRCODE='42501'; END IF;
  IF actor<>owner_id_value THEN
    PERFORM 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id=g.space_id
      WHERE g.resource_id=p_book AND g.grantee_id=actor AND g.role='editor'
        AND g.revoked_at IS NULL AND s.state='active' FOR SHARE OF g,s;
    IF NOT FOUND THEN RAISE EXCEPTION 'Book editor denied' USING ERRCODE='42501'; END IF;
    IF target.access_mode='private' THEN
      PERFORM 1 FROM account_platform.resource_grants g JOIN account_platform.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=p_page AND g.grantee_id=actor AND g.role='editor'
          AND g.revoked_at IS NULL AND s.state='active' FOR SHARE OF g,s;
      IF NOT FOUND THEN RAISE EXCEPTION 'Page editor denied' USING ERRCODE='42501'; END IF;
    END IF;
  END IF;
  IF replay THEN RETURN receipt.result_ref; END IF;
  IF target.version<>p_version THEN RAISE EXCEPTION 'Stale page' USING ERRCODE='40001'; END IF;
  IF jsonb_typeof(target.content->'templateSlotIds') IS DISTINCT FROM 'array'
    OR NOT ((target.content->'templateSlotIds') ? p_element::text)
    OR (SELECT count(*) FROM jsonb_array_elements(target.content->'elements') item
      WHERE item->>'id'=p_element::text)<>1 THEN
    RAISE EXCEPTION 'Not a template slot' USING ERRCODE='42501';
  END IF;
  SELECT item,ord-1 INTO old_item,position_no
    FROM jsonb_array_elements(target.content->'elements') WITH ORDINALITY entries(item,ord)
    WHERE item->>'id'=p_element::text;
  IF old_item->>'role' IS DISTINCT FROM 'canvas' OR old_item->>'type' NOT IN ('shape','image')
    OR (old_item->>'type'='shape' AND old_item->>'shape' IS DISTINCT FROM 'rectangle')
    OR old_item->>'locked'='true' OR old_item->>'hidden'='true' THEN
    RAISE EXCEPTION 'Photo slot denied' USING ERRCODE='42501';
  END IF;
  IF p_reverse IS NULL THEN
    new_item:=(old_item-'shape'-'fillColor') || jsonb_build_object(
      'type','image','mediaId',p_media,'variantId',p_variant);
  ELSE
    SELECT * INTO earlier FROM app_internal.photobook_slot_changes
      WHERE command_id=p_reverse AND actor_id=actor AND session_id=current_session
        AND page_id=p_page AND element_id=p_element AND expires_at>clock_timestamp() FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Slot change denied' USING ERRCODE='42501'; END IF;
    IF earlier.after_value IS DISTINCT FROM old_item THEN
      RAISE EXCEPTION 'Slot has changed' USING ERRCODE='40001';
    END IF;
    new_item:=earlier.before_value;
  END IF;
  IF new_item=old_item THEN RAISE EXCEPTION 'Unchanged image' USING ERRCODE='22023'; END IF;
  IF new_item->>'type'='image' THEN
    source_media:=(new_item->>'mediaId')::uuid;
    source_variant:=(new_item->>'variantId')::uuid;
    SELECT r.owner_id INTO source_owner FROM account_platform.resources r
      JOIN media_library.media m ON m.id=r.id
      WHERE r.id=source_media AND r.kind='media' AND r.module='M02'
        AND r.deleted_at IS NULL AND r.access_mode='standard'
        AND app_internal.can_read_resource(p_session_hash,r.id) FOR SHARE OF r,m;
    IF NOT FOUND THEN RAISE EXCEPTION 'Media denied' USING ERRCODE='42501'; END IF;
    PERFORM 1 FROM media_library.media_variants WHERE media_id=source_media
      AND id=source_variant AND state='ready' AND mime_type LIKE 'image/%' FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Image variant denied' USING ERRCODE='42501'; END IF;
    FOR audience IN SELECT owner_id_value UNION
      SELECT g.grantee_id FROM account_platform.resource_grants g
        JOIN account_platform.couple_spaces s ON s.id=g.space_id
        WHERE g.resource_id=CASE WHEN target.access_mode='private' THEN p_page ELSE p_book END
          AND g.role IN ('viewer','commenter','editor') AND g.revoked_at IS NULL AND s.state='active'
    LOOP
      IF audience<>source_owner THEN
        PERFORM 1 FROM account_platform.resource_grants g
          JOIN account_platform.couple_spaces s ON s.id=g.space_id
          WHERE g.resource_id=source_media AND g.grantee_id=audience
            AND g.role IN ('viewer','commenter','editor') AND g.revoked_at IS NULL AND s.state='active'
          FOR SHARE OF g,s;
        IF NOT FOUND THEN RAISE EXCEPTION 'Media audience denied' USING ERRCODE='42501'; END IF;
      END IF;
    END LOOP;
  END IF;
  IF old_item->>'type'='image' THEN
    SELECT id INTO old_usage FROM media_library.media_usage_links
      WHERE consumer_module='M01' AND consumer_resource_id=p_page AND placement_id=p_element
        AND usage_type='photobook_page' AND revoked_at IS NULL
        AND media_id=(old_item->>'mediaId')::uuid
        AND variant_id IS NOT DISTINCT FROM (old_item->>'variantId')::uuid FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Missing previous image usage' USING ERRCODE='40001'; END IF;
    PERFORM app_internal.revoke_media_usage_link_by_consumer(
      p_session_hash,md5(p_command::text||':slot-old')::uuid,old_usage,'M01',p_page,p_element,true);
  END IF;
  IF source_media IS NOT NULL THEN
    PERFORM app_internal.register_media_usage_link(
      p_session_hash,md5(p_command::text||':slot-new')::uuid,source_media,source_variant,
      'M01',p_page,p_element,'photobook_page',true);
  END IF;
  UPDATE photobooks.pages SET content=jsonb_set(content,ARRAY['elements',position_no::text],new_item,false),
    version=version+1,updated_at=clock_timestamp() WHERE id=p_page;
  UPDATE photobooks.photobooks SET version=version+1,updated_at=clock_timestamp()
    WHERE id=p_book RETURNING version INTO book_revision;
  UPDATE account_platform.resources SET version=version+1 WHERE id IN (p_book,p_page);
  DELETE FROM app_internal.photobook_slot_changes WHERE expires_at<=clock_timestamp()
    OR (actor_id=actor AND command_id=p_reverse);
  INSERT INTO app_internal.photobook_slot_changes(actor_id,session_id,command_id,page_id,element_id,
    before_value,after_value,expires_at)
    VALUES(actor,current_session,p_command,p_page,p_element,old_item,new_item,clock_timestamp()+interval '30 minutes');
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M01','photobook.slot.photo',fingerprint,p_page);
  INSERT INTO app_internal.audit_events(event_id,actor_id,command_id,module,action,resource_id)
    VALUES(gen_random_uuid(),actor,p_command,'M01','photobook.slot.photo',p_page);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),actor,p_command,'M01',p_book,book_revision,'photobook.slot.photo_changed');
  IF session_expiry<=clock_timestamp() OR lease_expiry<=clock_timestamp() THEN
    RAISE EXCEPTION 'Lease expired during slot update' USING ERRCODE='42501';
  END IF;
  RETURN p_page;
END;
$fn$;
REVOKE ALL ON FUNCTION app_internal.replace_photobook_slot_photo(
  text,uuid,uuid,uuid,bigint,uuid,uuid,uuid,uuid,boolean,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_internal.replace_photobook_slot_photo(
  text,uuid,uuid,uuid,bigint,uuid,uuid,uuid,uuid,boolean,text) TO ourspace_runtime;
