CREATE FUNCTION app_internal.m08_enqueue_surprise()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,
    source_revision,event_type,available_at)
  SELECT gen_random_uuid(),NEW.actor_id,NEW.command_id,'M08',l.id,l.version,'surprise.due',l.reveal_at
  FROM special_moments.secret_surprises l
  WHERE l.id=NEW.result_ref AND l.owner_id=NEW.actor_id AND l.state='scheduled'
  ON CONFLICT (source_module,source_id,source_revision,event_type) DO NOTHING;
  RETURN NEW;
END $$;
CREATE TRIGGER m08_enqueue_surprise AFTER INSERT ON app_internal.command_receipts
  FOR EACH ROW WHEN (NEW.module='M08' AND NEW.action IN ('surprise.schedule','surprise.plan','item.resume'))
  EXECUTE FUNCTION app_internal.m08_enqueue_surprise();

-- Backfill schedules on upgrades. Never replay a cancellation or delivery.
INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,
    source_revision,event_type,available_at)
SELECT gen_random_uuid(),l.owner_id,q.command_id,'M08',l.id,l.version,'surprise.due',l.reveal_at
FROM special_moments.secret_surprises l CROSS JOIN LATERAL (
  SELECT command_id FROM app_internal.command_receipts
  WHERE actor_id=l.owner_id AND result_ref=l.id AND module='M08'
    AND action IN ('surprise.schedule','surprise.plan','item.resume') ORDER BY committed_at DESC LIMIT 1
) q WHERE l.state='scheduled'
ON CONFLICT (source_module,source_id,source_revision,event_type) DO NOTHING;

-- One authority for worker delivery and the request-time fallback.
CREATE FUNCTION app_internal.m08_reveal_due(p_id uuid,v bigint)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE item special_moments.secret_surprises; cmd uuid;
BEGIN
  SELECT * INTO item FROM special_moments.secret_surprises WHERE id=p_id FOR UPDATE;
  IF NOT FOUND OR item.state<>'scheduled' OR item.version<>v OR item.cancelled_at IS NOT NULL
    OR item.reveal_at>app_internal.m08_now() THEN RETURN false; END IF;
  IF NOT app_internal.m08_lock_pair(item.space_id)
    OR app_internal.m08_member_space(item.owner_id,item.recipient_id) IS DISTINCT FROM item.space_id
    THEN RETURN false; END IF;
  PERFORM FROM account_platform.resources WHERE id=p_id AND owner_id=item.owner_id
    AND deleted_at IS NULL AND module='M08' AND kind='surprise' FOR UPDATE;
  IF NOT FOUND OR EXISTS (SELECT FROM account_platform.resource_grants
    WHERE resource_id=p_id AND revoked_at IS NOT NULL) THEN RETURN false; END IF;
  SELECT event_id INTO cmd FROM app_internal.outbox WHERE source_module='M08' AND source_id=p_id
    AND source_revision=v AND event_type='surprise.due' AND completed_at IS NULL;
  IF NOT FOUND THEN RETURN false; END IF;
  UPDATE special_moments.secret_surprises SET state='revealed',revealed_at=app_internal.m08_now(),
    updated_at=clock_timestamp(),version=version+1 WHERE id=p_id;
  INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
    VALUES(gen_random_uuid(),p_id,item.owner_id,item.recipient_id,item.space_id,'viewer');
  UPDATE account_platform.resources SET version=version+1 WHERE id=p_id;
  INSERT INTO app_internal.command_receipts(actor_id,command_id,module,action,request_hash,result_ref)
    VALUES(item.owner_id,cmd,'M08','surprise.reveal',
      encode(sha256(convert_to(jsonb_build_array(p_id,v)::text,'UTF8')),'hex'),p_id);
  PERFORM app_internal.m08_audit(item.owner_id,cmd,'surprise.reveal',p_id);
  INSERT INTO app_internal.outbox(event_id,actor_id,command_id,source_module,source_id,source_revision,event_type)
    VALUES(gen_random_uuid(),item.owner_id,cmd,'M08',p_id,v+1,'surprise.revealed');
  RETURN true;
END $$;

CREATE FUNCTION app_internal.m08_run_surprises()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE job record; sent integer:=0;
BEGIN
  FOR job IN SELECT o.* FROM app_internal.outbox o
    JOIN special_moments.secret_surprises s ON s.id=o.source_id
    WHERE o.source_module='M08' AND o.event_type='surprise.due' AND o.completed_at IS NULL
      AND ((o.available_at<=app_internal.m08_now() AND s.reveal_at<=app_internal.m08_now())
        OR s.state<>'scheduled' OR s.version<>o.source_revision)
    ORDER BY o.available_at,o.event_id LIMIT 50 FOR UPDATE OF o SKIP LOCKED
  LOOP
    BEGIN
      IF app_internal.m08_reveal_due(job.source_id,job.source_revision) THEN sent:=sent+1; END IF;
      UPDATE app_internal.outbox SET completed_at=clock_timestamp(),attempts=attempts+1
        WHERE event_id=job.event_id;
    EXCEPTION WHEN OTHERS THEN
      UPDATE app_internal.outbox SET attempts=attempts+1,available_at=app_internal.m08_now()+interval '1 minute'
        WHERE event_id=job.event_id;
    END;
  END LOOP;
  RETURN sent;
END $$;

CREATE FUNCTION app_internal.m08_surprise_notices()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE job record; sent integer:=0;
BEGIN
  FOR job IN SELECT o.event_id,o.source_id,l.space_id,l.recipient_id,l.version,o.source_revision
    FROM app_internal.outbox o JOIN special_moments.secret_surprises l ON l.id=o.source_id
    WHERE o.source_module='M08' AND o.event_type='surprise.revealed' AND o.completed_at IS NULL
      AND o.available_at<=app_internal.m08_now() AND l.state='revealed'
    ORDER BY o.available_at,o.event_id LIMIT 50 FOR UPDATE OF o SKIP LOCKED
  LOOP
    BEGIN
      IF job.source_revision=job.version AND app_internal.m08_lock_pair(job.space_id)
         AND EXISTS (SELECT FROM account_platform.resource_grants g
           JOIN account_platform.resources r ON r.id=g.resource_id AND r.deleted_at IS NULL
           WHERE g.resource_id=job.source_id AND g.grantee_id=job.recipient_id
             AND g.space_id=job.space_id AND g.revoked_at IS NULL FOR SHARE OF g,r) THEN
        INSERT INTO account_platform.notifications(recipient_id,space_id,notification_type,
          source_module,source_id,title_key,link_href,dedup_key)
        VALUES(job.recipient_id,job.space_id,'m08_surprise_revealed','M08',job.source_id,
          'Một bất ngờ đã sẵn sàng','/special-moments/surprises/'||job.source_id,'m08:surprise:'||job.source_id)
        ON CONFLICT DO NOTHING;
        IF FOUND THEN sent:=sent+1; END IF;
      END IF;
      UPDATE app_internal.outbox SET completed_at=clock_timestamp(),attempts=attempts+1
        WHERE event_id=job.event_id;
    EXCEPTION WHEN OTHERS THEN
      UPDATE app_internal.outbox SET attempts=attempts+1,available_at=clock_timestamp()+interval '1 minute'
        WHERE event_id=job.event_id;
    END;
  END LOOP;
  RETURN sent;
END $$;

CREATE OR REPLACE FUNCTION app_internal.read_secret_surprise(p_session_hash text,p_id uuid)
RETURNS TABLE(id uuid,title text,content text,state text,reveal_mode text,teaser_text text,
  revealed_at timestamptz,opened boolean,anniversary_date date)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(p_session_hash); item special_moments.secret_surprises;
BEGIN
  IF actor IS NULL OR p_id IS NULL THEN RETURN; END IF;
  SELECT s.* INTO item FROM special_moments.secret_surprises s
    JOIN account_platform.resources r ON r.id=s.id AND r.deleted_at IS NULL
    WHERE s.id=p_id AND (s.owner_id=actor OR s.recipient_id=actor) FOR UPDATE OF s;
  IF NOT FOUND THEN RETURN; END IF;
  IF item.state='scheduled' AND item.reveal_at<=app_internal.m08_now() AND
     app_internal.m08_reveal_due(p_id,item.version) THEN
    SELECT s.* INTO item FROM special_moments.secret_surprises s WHERE s.id=p_id;
  END IF;
  IF actor<>item.owner_id THEN
    IF item.state NOT IN ('scheduled','revealed') OR NOT app_internal.m08_lock_pair(item.space_id)
      OR app_internal.m08_member_space(item.owner_id,actor) IS DISTINCT FROM item.space_id THEN RETURN; END IF;
    IF item.state='scheduled' THEN
      IF item.reveal_mode='teaser' THEN
        RETURN QUERY SELECT item.id,NULL::text,NULL::text,item.state,item.reveal_mode,item.teaser_text,
          NULL::timestamptz,false,NULL::date;
      END IF;
      RETURN;
    END IF;
    PERFORM FROM account_platform.resource_grants g WHERE g.resource_id=p_id
      AND g.grantee_id=actor AND g.space_id=item.space_id AND g.revoked_at IS NULL FOR SHARE;
    IF NOT FOUND OR NOT app_internal.can_read_resource(p_session_hash,p_id) THEN RETURN; END IF;
  END IF;
  RETURN QUERY SELECT item.id,item.title,item.content,item.state,item.reveal_mode,item.teaser_text,
    item.revealed_at,actor=item.recipient_id AND item.opened_at IS NOT NULL,
    (SELECT a.original_date FROM couple_calendar.anniversaries a
      WHERE a.id=item.anniversary_id AND app_internal.can_read_resource(p_session_hash,a.id));
END $$;

CREATE FUNCTION app_internal.m08_surprise_inbox(h text)
RETURNS SETOF jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); obj uuid; item special_moments.secret_surprises; shown record;
BEGIN
  IF actor IS NULL THEN RETURN; END IF;
  FOR obj IN SELECT s.id FROM special_moments.secret_surprises s
    WHERE s.owner_id=actor OR (s.recipient_id=actor AND (s.state='revealed'
      OR (s.state='scheduled' AND (s.reveal_mode='teaser' OR s.reveal_at<=app_internal.m08_now()))))
    ORDER BY s.id
  LOOP
    SELECT * INTO shown FROM app_internal.read_secret_surprise(h,obj);
    IF NOT FOUND THEN CONTINUE; END IF;
    SELECT * INTO item FROM special_moments.secret_surprises WHERE id=obj;
    IF actor=item.owner_id THEN
      RETURN NEXT jsonb_build_object('id',obj,'owner',true,'title',item.title,'state',item.state,
        'version',item.version,'content',item.content,'notes',item.private_notes,
        'mode',item.reveal_mode,'teaser_text',item.teaser_text,'reveal_at',item.reveal_at,
        'timezone',item.reveal_timezone,'archived',item.archived_at IS NOT NULL,
        'anniversary_id',CASE WHEN shown.anniversary_date IS NOT NULL THEN item.anniversary_id END,
        'sources',app_internal.m08_story_links(h,obj));
    ELSIF shown.state='scheduled' THEN
      RETURN NEXT jsonb_build_object('id',obj,'state','scheduled','mode','teaser','teaser_text',shown.teaser_text);
    ELSE
      RETURN NEXT jsonb_build_object('id',obj,'title',shown.title,'state',shown.state,
        'revealed_at',shown.revealed_at,'opened',shown.opened,'sources',NULL,
        'archived',item.recipient_archived_at IS NOT NULL);
    END IF;
  END LOOP;
END $$;

CREATE OR REPLACE FUNCTION app_internal.list_secret_surprises(p_session_hash text)
RETURNS TABLE(id uuid,title text,state text,reveal_mode text,reveal_at timestamptz,revealed_at timestamptz)
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT s.id,s.title,s.state,s.reveal_mode,s.reveal_at,s.revealed_at FROM (
    SELECT (j->>'id')::uuid id,j->>'title' title,j->>'state' state,
      j->>'mode' reveal_mode,(j->>'reveal_at')::timestamptz reveal_at,(j->>'revealed_at')::timestamptz revealed_at
      FROM app_internal.m08_surprise_inbox(p_session_hash) j
  ) s ORDER BY s.reveal_at,s.id
$$;

REVOKE ALL ON FUNCTION app_internal.m08_enqueue_surprise(),app_internal.m08_reveal_due(uuid,bigint),
  app_internal.m08_run_surprises(),app_internal.m08_surprise_notices(),
  app_internal.m08_surprise_inbox(text) FROM PUBLIC;
