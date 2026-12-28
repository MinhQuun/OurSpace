-- Server-only plan, never a client capability. Re-evaluate eligibility before
-- storage I/O, then again while holding the state and grant locks.
CREATE FUNCTION app_internal.m08_open_plan(h text,target uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE doc jsonb; pins jsonb; already boolean;
BEGIN
  IF target IS NULL THEN RETURN NULL; END IF;
  SELECT a.opened,s.snapshot INTO already,doc
    FROM app_internal.available_time_capsules(h,target) a
    LEFT JOIN special_moments.time_capsule_snapshots s ON s.capsule_id=a.id;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF doc IS NULL THEN RETURN '[]'::jsonb; END IF;
  SELECT coalesce(jsonb_agg(pin ORDER BY (pin->>'position')::int),'[]'::jsonb) INTO pins
    FROM jsonb_array_elements(doc->'media') pin
    WHERE pin-'position'=app_internal.m08_media_source(h,(pin->>'media')::uuid,pin->>'kind');
  IF NOT already AND pins='[]'::jsonb AND NOT EXISTS (
    SELECT FROM jsonb_array_elements(doc->'items') i WHERE i->>'kind' IN ('text','link')
  ) THEN RETURN NULL; END IF;
  RETURN pins;
END $$;

CREATE FUNCTION app_internal.m08_checked_capsule(h text,target uuid,op text,verified jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE c special_moments.time_capsules%ROWTYPE; doc jsonb; visible jsonb; live uuid; actor uuid;
BEGIN
  IF op IN ('cancel','revoke') THEN RETURN app_internal.act_on_time_capsule(h,target,op); END IF;
  actor:=app_internal.session_actor(h);
  IF actor IS NULL OR op IS NULL OR op NOT IN ('prepare','open') OR target IS NULL OR verified IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT * INTO c FROM special_moments.time_capsules WHERE id=target FOR UPDATE;
  IF NOT FOUND OR c.state<>'sealed' OR c.unlock_at>app_internal.m08_now() THEN RETURN NULL; END IF;
  live:=app_internal.m08_capsule_space(target);
  IF live IS NULL OR app_internal.lock_active_space_write(h,live) IS DISTINCT FROM actor THEN RETURN NULL; END IF;
  PERFORM FROM account_platform.resources WHERE id=target AND deleted_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  PERFORM FROM account_platform.resources WHERE id IN (
    SELECT media_resource_id FROM special_moments.time_capsule_items WHERE capsule_id=target
  ) ORDER BY id FOR SHARE;
  PERFORM FROM account_platform.resource_grants WHERE resource_id IN (
    SELECT media_resource_id FROM special_moments.time_capsule_items WHERE capsule_id=target
  ) ORDER BY id FOR SHARE;
  IF verified IS DISTINCT FROM app_internal.m08_open_plan(h,target) THEN RETURN NULL; END IF;
  IF op='open' THEN RETURN app_internal.act_on_time_capsule(h,target,'open'); END IF;

  -- The browser must receive the payload before it can acknowledge this open.
  -- No item IDs, source IDs, digests or file locations cross that boundary.
  SELECT snapshot INTO doc FROM special_moments.time_capsule_snapshots WHERE capsule_id=target;
  SELECT coalesce(jsonb_agg(CASE WHEN i->>'kind' IN ('photo','video') THEN
      jsonb_build_object('position',i->'position','kind',CASE WHEN EXISTS (
        SELECT FROM jsonb_array_elements(verified) pin WHERE pin->'position'=i->'position'
      ) THEN i->>'kind' ELSE 'unavailable' END)
      ELSE i-'media_resource_id' END ORDER BY (i->>'position')::int),'[]'::jsonb)
    INTO visible FROM jsonb_array_elements(doc->'items') i;
  RETURN jsonb_build_object('title',c.title,'content',c.content,'items',visible,
    'unlock_at',c.unlock_at,'timezone',c.timezone,'cover',c.cover);
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_open_plan(text,uuid),
  app_internal.m08_checked_capsule(text,uuid,text,jsonb) FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS(SELECT FROM pg_roles WHERE rolname='ourspace_runtime') THEN
    REVOKE EXECUTE ON FUNCTION app_internal.act_on_time_capsule(text,uuid,text) FROM ourspace_runtime;
  END IF;
END $$;
