-- Public in-app detail has a strict allowlist before reveal.
CREATE FUNCTION app_internal.m08_surprise_page(h text,p_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE shown record;
BEGIN
  SELECT * INTO shown FROM app_internal.read_secret_surprise(h,p_id);
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF app_internal.m08_standard_resource_owner(h,p_id) THEN
    RETURN to_jsonb(shown)||jsonb_build_object('owner',true);
  END IF;
  IF shown.state='scheduled' THEN
    RETURN jsonb_build_object('id',p_id,'state','scheduled','reveal_mode','teaser',
      'teaser_text',shown.teaser_text);
  END IF;
  RETURN to_jsonb(shown);
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_surprise_page(text,uuid) FROM PUBLIC;
