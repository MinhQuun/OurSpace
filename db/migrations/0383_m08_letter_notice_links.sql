-- Send only an opaque in-app route after delivery and live ACL checks.
CREATE OR REPLACE FUNCTION app_internal.m08_letter_notices()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE job record; sent integer:=0;
BEGIN
  FOR job IN SELECT o.event_id,o.source_id,l.space_id,l.recipient_id,l.delivered_revision,o.source_revision
    FROM app_internal.outbox o JOIN special_moments.love_letters l ON l.id=o.source_id
    WHERE o.source_module='M08' AND o.event_type='letter.delivered' AND o.completed_at IS NULL
      AND o.available_at<=app_internal.m08_now() AND l.state='delivered'
    ORDER BY o.available_at,o.event_id LIMIT 50 FOR UPDATE OF o SKIP LOCKED
  LOOP
    BEGIN
      IF job.source_revision=job.delivered_revision AND app_internal.m08_lock_pair(job.space_id)
         AND EXISTS (SELECT FROM account_platform.resource_grants g
           JOIN account_platform.resources r ON r.id=g.resource_id AND r.deleted_at IS NULL
           WHERE g.resource_id=job.source_id AND g.grantee_id=job.recipient_id
             AND g.space_id=job.space_id AND g.revoked_at IS NULL FOR SHARE OF g,r) THEN
        INSERT INTO account_platform.notifications(recipient_id,space_id,notification_type,
          source_module,source_id,title_key,link_href,dedup_key)
        VALUES(job.recipient_id,job.space_id,'m08_letter_delivered','M08',job.source_id,
          'Bạn có thư mới','/special-moments/letters/'||job.source_id,'m08:letter:'||job.source_id)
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
