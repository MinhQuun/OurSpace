-- Only return completed, currently readable originals to a draft editor.
CREATE FUNCTION app_internal.m08_capsule_choices(h text,target uuid,term text)
RETURNS TABLE(id uuid,label text,kind text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  SELECT s.id,s.label,CASE WHEN s.preview THEN 'photo' ELSE 'video' END
    FROM app_internal.m08_source_rows(h,'media',NULL) s
    WHERE (app_internal.read_my_capsule(h,target)->>'state') IN ('draft','ready')
      AND strpos(lower(s.label),lower(term))>0
      AND app_internal.m08_media_source(h,s.id,CASE WHEN s.preview THEN 'photo' ELSE 'video' END) IS NOT NULL
    ORDER BY lower(s.label),s.id LIMIT 50
$$;
REVOKE ALL ON FUNCTION app_internal.m08_capsule_choices(text,uuid,text) FROM PUBLIC;

-- A membership alone does not guarantee that the account is still active.
CREATE FUNCTION app_internal.m08_check_seal_members()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE member uuid;
BEGIN
  FOR member IN
    SELECT recipient_id FROM special_moments.time_capsule_recipients WHERE capsule_id=NEW.id
    UNION SELECT collaborator_id FROM special_moments.time_capsule_collaborators WHERE capsule_id=NEW.id
    ORDER BY 1
  LOOP
    PERFORM FROM account_platform.accounts a JOIN account_platform.couple_memberships m ON m.account_id=a.id
      WHERE m.space_id=NEW.space_id AND a.id=member AND a.state='active' FOR SHARE OF a,m;
    IF NOT FOUND THEN RAISE EXCEPTION 'draft unavailable' USING ERRCODE='42501'; END IF;
  END LOOP;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION app_internal.m08_check_seal_members() FROM PUBLIC;
CREATE TRIGGER check_seal_members BEFORE UPDATE OF state ON special_moments.time_capsules
  FOR EACH ROW WHEN (OLD.state IN ('draft','ready') AND NEW.state='sealed')
  EXECUTE FUNCTION app_internal.m08_check_seal_members();
