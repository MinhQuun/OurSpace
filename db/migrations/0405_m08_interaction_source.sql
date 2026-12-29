-- DEC-02.A4. Necessary source visibility only. Not permission to comment,
-- react or mention. Consumers must also enforce their action-specific ACL.
-- Apply per viewer before projections/counts and again at handoff. No
-- notification, delivery, grant, read receipt or lazy reveal side effects.
CREATE FUNCTION app_internal.m08_interaction_source_visible(h text,target uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE actor uuid:=app_internal.session_actor(h); resource account_platform.resources%ROWTYPE;
BEGIN
  IF actor IS NULL OR target IS NULL THEN RETURN false; END IF;
  SELECT * INTO resource FROM account_platform.resources
    WHERE id=target AND module='M08' AND deleted_at IS NULL;
  IF NOT FOUND THEN RETURN false; END IF;
  IF resource.kind='time_capsule' THEN
    -- Includes the live space/consents, sealed revision, trusted time,
    -- cancellation, current recipient and that recipient's opening only.
    IF NOT EXISTS (SELECT FROM app_internal.available_time_capsules(h,target) t
        WHERE t.id=target AND t.opened) THEN RETURN false; END IF;
    -- A thread can discuss any item. Suppress it when even one pinned
    -- source is no longer readable, including after M02 Trash or revoke.
    RETURN EXISTS (
      SELECT FROM special_moments.time_capsules c
      LEFT JOIN special_moments.time_capsule_snapshots s ON s.capsule_id=c.id
      WHERE c.id=target AND (c.content IS NOT NULL OR (
        jsonb_typeof(s.snapshot->'media')='array'
        AND s.snapshot->'media'=app_internal.m08_open_plan(h,target)
      ))
    );
  END IF;
  IF NOT app_internal.can_read_resource(h,target) THEN RETURN false; END IF;
  IF resource.kind='letter' THEN
    RETURN EXISTS (SELECT FROM special_moments.love_letters l
      JOIN special_moments.letter_recipient_state rs ON rs.letter_id=l.id AND rs.recipient_id=actor
      WHERE l.id=target AND l.state='delivered' AND l.recipient_id=actor
        AND l.space_id=app_internal.m08_member_space(l.author_id,actor));
  END IF;
  IF resource.kind='surprise' THEN
    RETURN EXISTS (SELECT FROM special_moments.secret_surprises s
      WHERE s.id=target AND s.state='revealed' AND s.recipient_id=actor
        AND s.space_id=app_internal.m08_member_space(s.owner_id,actor));
  END IF;
  IF NOT EXISTS (SELECT FROM account_platform.resource_grants g
      WHERE g.resource_id=target AND g.revoked_at IS NULL
        AND actor IN (resource.owner_id,g.grantee_id)
        AND g.space_id=app_internal.m08_member_space(resource.owner_id,g.grantee_id)) THEN
    RETURN false;
  END IF;
  RETURN (resource.kind='moment' AND EXISTS (SELECT FROM special_moments.moments
      WHERE id=target AND state='published'))
    OR (resource.kind='milestone' AND EXISTS (SELECT FROM special_moments.milestones
      WHERE id=target AND state='published'));
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_interaction_source_visible(text,uuid) FROM PUBLIC;
