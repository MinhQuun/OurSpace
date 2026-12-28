-- PostgreSQL rejects a repetition bound of 500. Bound the suffix separately.
ALTER TABLE special_moments.time_capsule_items
  DROP CONSTRAINT time_capsule_items_link_url_check,
  ADD CONSTRAINT time_capsule_items_link_url_check CHECK (link_url IS NULL OR (
    link_url ~ '^https?://[^[:space:]/?#]+[^[:space:]]*$'
    AND length(regexp_replace(link_url,'^https?://','')) BETWEEN 1 AND 500
  ));

CREATE OR REPLACE FUNCTION app_internal.set_capsule_item(p_session text,p_command uuid,p_capsule uuid,p_position integer,
  p_kind text,p_text text,p_media uuid,p_link text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid; prior app_internal.command_receipts%ROWTYPE; fingerprint text; item_id uuid;
BEGIN
  actor:=app_internal.session_actor(p_session);
  IF actor IS NULL OR p_command IS NULL OR p_capsule IS NULL OR p_position IS NULL
    OR p_position<0 OR p_position>99 OR p_kind NOT IN ('text','photo','video','link')
    OR (p_kind='text' AND (p_text IS NULL OR length(btrim(p_text))=0 OR length(p_text)>20000
      OR p_media IS NOT NULL OR p_link IS NOT NULL))
    OR (p_kind IN ('photo','video') AND (p_media IS NULL OR p_text IS NOT NULL OR p_link IS NOT NULL
      OR NOT app_internal.can_read_resource(p_session,p_media)))
    OR (p_kind='link' AND (p_link IS NULL OR p_link !~ '^https?://[^[:space:]/?#]+[^[:space:]]*$'
      OR length(regexp_replace(p_link,'^https?://',''))>500
      OR p_text IS NOT NULL OR p_media IS NOT NULL))
    OR NOT app_internal.m08_capsule_writable(p_session,p_capsule) THEN
    RAISE EXCEPTION 'invalid capsule item' USING ERRCODE='22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_command::text,0));
  fingerprint:=encode(sha256(convert_to(jsonb_build_array(p_capsule,p_position,p_kind,
    p_text,p_media,p_link)::text,'UTF8')),'hex');
  SELECT * INTO prior FROM app_internal.command_receipts WHERE actor_id=actor AND command_id=p_command;
  IF FOUND THEN
    IF prior.module<>'M08' OR prior.action<>'capsule.item.set' OR prior.request_hash<>fingerprint THEN
      RAISE EXCEPTION 'capsule command conflict' USING ERRCODE='40001';
    END IF;
    RETURN prior.result_ref;
  END IF;
  INSERT INTO special_moments.time_capsule_items(id,capsule_id,position,kind,text_content,media_resource_id,link_url)
    VALUES(gen_random_uuid(),p_capsule,p_position,p_kind,p_text,p_media,p_link)
    ON CONFLICT (capsule_id,position) DO UPDATE
      SET kind=EXCLUDED.kind,text_content=EXCLUDED.text_content,
          media_resource_id=EXCLUDED.media_resource_id,link_url=EXCLUDED.link_url
    RETURNING id INTO item_id;
  UPDATE special_moments.time_capsules SET updated_at=clock_timestamp() WHERE id=p_capsule;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(actor,p_command,'M08','capsule.item.set',fingerprint,p_capsule);
  PERFORM app_internal.m08_audit(actor,p_command,'capsule.item.set',p_capsule);
  RETURN p_capsule;
END $$;
