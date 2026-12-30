-- Special Moments / Triggers

CREATE TRIGGER capture_capsule_cover BEFORE INSERT ON special_moments.time_capsule_snapshots FOR
    EACH ROW EXECUTE FUNCTION app_internal.m08_capture_cover();

CREATE TRIGGER check_capsule_cover BEFORE UPDATE OF cover ON special_moments.time_capsules FOR EACH
    ROW WHEN ((new.cover IS DISTINCT FROM old.cover)) EXECUTE FUNCTION app_internal.m08_guard_capsule_cover
    ();

CREATE TRIGGER check_seal_members BEFORE UPDATE OF state ON special_moments.time_capsules FOR EACH
    ROW WHEN (((old.state = ANY (ARRAY['draft'::TEXT, 'ready'::TEXT]))
    AND (new.state = 'sealed'::TEXT))) EXECUTE FUNCTION app_internal.m08_check_seal_members();

CREATE TRIGGER fill_capsule_snapshot_hash BEFORE INSERT ON special_moments.time_capsule_snapshots
    FOR EACH ROW EXECUTE FUNCTION app_internal.fill_capsule_snapshot_hash();

CREATE TRIGGER guard_m08_deletion BEFORE INSERT OR UPDATE ON special_moments.deletion_requests FOR
    EACH ROW EXECUTE FUNCTION app_internal.m08_deletion_transition();

CREATE TRIGGER guard_sealed_collaborators BEFORE INSERT OR DELETE OR UPDATE ON special_moments.time_capsule_collaborators
    FOR EACH ROW EXECUTE FUNCTION app_internal.m08_guard_capsule_child();

CREATE TRIGGER guard_sealed_confirmations BEFORE INSERT OR DELETE OR UPDATE ON special_moments.time_capsule_confirmations
    FOR EACH ROW EXECUTE FUNCTION app_internal.m08_guard_capsule_child();

CREATE TRIGGER guard_sealed_items BEFORE INSERT OR DELETE OR UPDATE ON special_moments.time_capsule_items
    FOR EACH ROW EXECUTE FUNCTION app_internal.m08_guard_capsule_child();

CREATE TRIGGER guard_sealed_recipients BEFORE INSERT OR DELETE OR UPDATE ON special_moments.time_capsule_recipients
    FOR EACH ROW EXECUTE FUNCTION app_internal.m08_guard_capsule_child();

CREATE TRIGGER immutable_capsule BEFORE UPDATE ON special_moments.time_capsules FOR EACH ROW EXECUTE
    FUNCTION app_internal.guard_time_capsule_snapshot();

CREATE TRIGGER immutable_capsule_snapshot_row BEFORE DELETE OR UPDATE ON special_moments.time_capsule_snapshots
    FOR EACH ROW EXECUTE FUNCTION app_internal.guard_capsule_snapshot_row();

CREATE TRIGGER immutable_delivered_letter BEFORE DELETE OR UPDATE ON special_moments.love_letters
    FOR EACH ROW EXECUTE FUNCTION app_internal.guard_delivered_letter();

CREATE TRIGGER immutable_letter_revision BEFORE INSERT OR DELETE OR UPDATE ON special_moments.letter_revisions
    FOR EACH ROW EXECUTE FUNCTION app_internal.guard_letter_revision();

CREATE TRIGGER m08_followup_guard BEFORE UPDATE OF recipient_id, state ON special_moments.love_letters
    FOR EACH ROW EXECUTE FUNCTION app_internal.m08_followup_guard();

CREATE TRIGGER m08_live_letter BEFORE UPDATE OF state ON special_moments.love_letters FOR EACH ROW
    EXECUTE FUNCTION app_internal.m08_check_live_transition();

CREATE TRIGGER m08_live_seal BEFORE UPDATE OF state ON special_moments.time_capsules FOR EACH ROW
    WHEN (((new.state = 'sealed'::TEXT) AND (old.state <> 'sealed'::TEXT))) EXECUTE FUNCTION
    app_internal.m08_check_live_transition();

CREATE TRIGGER m08_live_surprise BEFORE UPDATE OF state ON special_moments.secret_surprises FOR EACH
    ROW EXECUTE FUNCTION app_internal.m08_check_live_transition();

CREATE TRIGGER require_letter_body BEFORE UPDATE OF state ON special_moments.love_letters FOR EACH
    ROW EXECUTE FUNCTION app_internal.m08_letter_body_guard();
