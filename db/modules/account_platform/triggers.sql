-- Account Platform / Triggers

CREATE TRIGGER account_photobook_purge_contributions BEFORE UPDATE OF state ON account_platform.trashed_items
    FOR EACH ROW WHEN (((old.source_module = 'M01'::TEXT) AND (old.source_type = 'photobook'::TEXT)
    AND (new.state = 'purged'::TEXT))) EXECUTE FUNCTION app_internal.guard_photobook_purge_contributions
    ();

CREATE TRIGGER account_session_invalidation AFTER UPDATE OF state ON account_platform.accounts FOR
    EACH ROW WHEN (((new.state <> 'active'::TEXT) AND (old.state IS DISTINCT
    FROM new.state))) EXECUTE FUNCTION app_internal.invalidate_inactive_account_sessions();

CREATE TRIGGER account_trash_retention BEFORE UPDATE OF state ON account_platform.trashed_items FOR
    EACH ROW WHEN ((new.state IS DISTINCT FROM old.state)) EXECUTE FUNCTION app_internal.guard_trash_transition
    ();

CREATE TRIGGER anniversary_grant_fence AFTER UPDATE OF revoked_at ON account_platform.resource_grants
    FOR EACH ROW WHEN ((new.revoked_at IS NOT NULL)) EXECUTE FUNCTION app_internal.fence_anniversary_reminders
    ();

CREATE TRIGGER anniversary_source_fence AFTER UPDATE OF deleted_at, access_mode ON account_platform.resources
    FOR EACH ROW WHEN (((new.kind = 'anniversary'::TEXT) AND ((new.deleted_at IS NOT NULL)
    OR (new.access_mode <> 'standard'::TEXT)))) EXECUTE FUNCTION app_internal.fence_anniversary_reminders
    ();

CREATE TRIGGER anniversary_space_fence AFTER UPDATE OF state ON account_platform.couple_spaces FOR
    EACH ROW WHEN ((new.state <> 'active'::TEXT)) EXECUTE FUNCTION app_internal.fence_anniversary_reminders
    ();

CREATE TRIGGER apply_album_trash_transition BEFORE UPDATE OF state ON account_platform.trashed_items
    FOR EACH ROW EXECUTE FUNCTION app_internal.apply_album_trash_transition();

CREATE TRIGGER apply_photobook_trash_transition BEFORE UPDATE OF state ON account_platform.trashed_items
    FOR EACH ROW EXECUTE FUNCTION app_internal.apply_photobook_trash_transition();

CREATE TRIGGER bucket_assignment_revoke AFTER UPDATE OF revoked_at ON account_platform.resource_grants
    FOR EACH ROW WHEN (((old.revoked_at IS NULL) AND (new.revoked_at IS NOT NULL))) EXECUTE FUNCTION
    bucket_list.hide_revoked_assignments();

CREATE CONSTRAINT TRIGGER couple_members_complete AFTER INSERT OR DELETE
    OR UPDATE ON account_platform.couple_memberships DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
    EXECUTE FUNCTION app_internal.check_couple_membership();

CREATE CONSTRAINT TRIGGER couple_space_members_complete AFTER INSERT
    OR UPDATE ON account_platform.couple_spaces DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE
    FUNCTION app_internal.check_couple_membership();

CREATE TRIGGER couple_spaces_notify_frozen AFTER UPDATE OF state ON account_platform.couple_spaces
    FOR EACH ROW WHEN (((old.state IS DISTINCT FROM 'frozen'::TEXT)
    AND (new.state = 'frozen'::TEXT))) EXECUTE FUNCTION app_internal.notify_space_frozen();

CREATE CONSTRAINT TRIGGER disconnect_requires_inactive_space AFTER INSERT ON account_platform.space_disconnects
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app_internal.check_disconnect_state();

CREATE TRIGGER enforce_active_photobook_publish_space BEFORE UPDATE OF can_publish ON
    account_platform.resource_grants FOR EACH ROW EXECUTE FUNCTION app_internal.enforce_active_photobook_publish_space
    ();

CREATE TRIGGER fence_reminder_grant AFTER UPDATE OF revoked_at ON account_platform.resource_grants
    FOR EACH ROW WHEN ((new.revoked_at IS NOT NULL)) EXECUTE FUNCTION app_internal.invalidate_calendar_reminders
    ();

CREATE TRIGGER fence_reminder_resource AFTER UPDATE OF deleted_at, access_mode ON account_platform.resources
    FOR EACH ROW WHEN (((new.module = 'M05'::TEXT) AND ((new.deleted_at IS NOT NULL)
    OR (new.access_mode <> 'standard'::TEXT)))) EXECUTE FUNCTION app_internal.invalidate_calendar_reminders
    ();

CREATE TRIGGER fence_reminder_space AFTER UPDATE OF state ON account_platform.couple_spaces FOR EACH
    ROW WHEN ((new.state <> 'active'::TEXT)) EXECUTE FUNCTION app_internal.invalidate_calendar_reminders
    ();

CREATE TRIGGER guard_couple_identity BEFORE UPDATE ON account_platform.couple_memberships FOR EACH
    ROW EXECUTE FUNCTION app_internal.guard_couple_identity();

CREATE TRIGGER guard_couple_identity BEFORE UPDATE ON account_platform.couple_spaces FOR EACH ROW
    EXECUTE FUNCTION app_internal.guard_couple_identity();

CREATE TRIGGER guard_couple_profile BEFORE INSERT OR DELETE OR UPDATE ON account_platform.couple_profiles
    FOR EACH ROW EXECUTE FUNCTION app_internal.guard_couple_profile();

CREATE TRIGGER guard_couple_profile_revision BEFORE DELETE OR UPDATE ON account_platform.couple_profile_revisions
    FOR EACH ROW EXECUTE FUNCTION app_internal.guard_couple_profile_revision();

CREATE TRIGGER guard_pairing_invitation BEFORE INSERT OR UPDATE ON account_platform.pairing_invitations
    FOR EACH ROW EXECUTE FUNCTION app_internal.guard_pairing_invitation();

CREATE TRIGGER guard_personal_preferences BEFORE INSERT OR UPDATE ON account_platform.personal_preferences
    FOR EACH ROW EXECUTE FUNCTION app_internal.guard_personal_preferences();

CREATE TRIGGER guard_profile_field_grant BEFORE DELETE OR UPDATE ON account_platform.profile_field_grants
    FOR EACH ROW EXECUTE FUNCTION app_internal.guard_profile_field_grant();

CREATE TRIGGER guard_resource_grant BEFORE DELETE OR UPDATE ON account_platform.resource_grants FOR
    EACH ROW EXECUTE FUNCTION app_internal.guard_resource_grant();

CREATE TRIGGER guard_resource_identity BEFORE UPDATE ON account_platform.resources FOR EACH ROW
    EXECUTE FUNCTION app_internal.guard_resource_identity();

CREATE TRIGGER immutable_account_export_artifact BEFORE UPDATE ON account_platform.account_export_artifacts
    FOR EACH ROW EXECUTE FUNCTION app_internal.guard_account_export_artifact();

CREATE TRIGGER immutable_disconnect_origin BEFORE DELETE OR UPDATE ON account_platform.space_disconnects
    FOR EACH ROW EXECUTE FUNCTION app_internal.guard_disconnect_record();

CREATE TRIGGER m08_validate_delivery_grant BEFORE INSERT OR UPDATE ON account_platform.resource_grants
    FOR EACH ROW WHEN ((new.revoked_at IS NULL)) EXECUTE FUNCTION app_internal.m08_validate_delivery_grant
    ();

CREATE TRIGGER mfa_account_serialization BEFORE UPDATE OF state ON account_platform.mfa_enrollments
    FOR EACH ROW WHEN ((new.state IS DISTINCT FROM old.state)) EXECUTE FUNCTION app_internal.lock_mfa_account
    ();

CREATE TRIGGER mfa_enrollment_transition BEFORE INSERT OR UPDATE ON account_platform.mfa_enrollments
    FOR EACH ROW EXECUTE FUNCTION app_internal.guard_mfa_enrollment();

CREATE TRIGGER mfa_session_invalidation AFTER UPDATE OF state ON account_platform.mfa_enrollments
    FOR EACH ROW WHEN ((new.state IS DISTINCT FROM old.state)) EXECUTE FUNCTION app_internal.invalidate_mfa_sessions
    ();

CREATE TRIGGER photobook_presence_accounts_changed AFTER UPDATE OF state ON account_platform.accounts
    FOR EACH ROW WHEN ((old.state IS DISTINCT FROM new.state)) EXECUTE FUNCTION app_internal.notify_photobook_presence_access_changed
    ();

CREATE TRIGGER photobook_presence_profile_grants_changed AFTER INSERT
    OR DELETE OR UPDATE ON account_platform.profile_field_grants FOR EACH ROW EXECUTE FUNCTION
    app_internal.notify_photobook_presence_access_changed();

CREATE TRIGGER photobook_presence_resource_grants_changed AFTER INSERT
    OR DELETE OR UPDATE ON account_platform.resource_grants FOR EACH ROW EXECUTE FUNCTION
    app_internal.notify_photobook_presence_access_changed();

CREATE TRIGGER photobook_presence_sessions_changed AFTER UPDATE OF revoked_at, expires_at ON
    account_platform.sessions FOR EACH ROW WHEN (((old.revoked_at IS DISTINCT
    FROM new.revoked_at) OR (old.expires_at IS DISTINCT FROM new.expires_at))) EXECUTE FUNCTION
    app_internal.notify_photobook_presence_access_changed();

CREATE TRIGGER photobook_presence_spaces_changed AFTER UPDATE OF state ON account_platform.couple_spaces
    FOR EACH ROW WHEN ((old.state IS DISTINCT FROM new.state)) EXECUTE FUNCTION app_internal.notify_photobook_presence_access_changed
    ();

CREATE TRIGGER profile_identity BEFORE UPDATE ON account_platform.profiles FOR EACH ROW EXECUTE
    FUNCTION app_internal.guard_profile_identity();

CREATE TRIGGER record_couple_profile_revision AFTER INSERT OR UPDATE ON account_platform.couple_profiles
    FOR EACH ROW EXECUTE FUNCTION app_internal.record_couple_profile_revision();

CREATE TRIGGER security_events_notify_essential AFTER INSERT ON account_platform.security_events FOR
    EACH ROW EXECUTE FUNCTION app_internal.notify_essential_security_event();

CREATE TRIGGER trashed_items_apply_bucket_transition AFTER UPDATE OF state ON account_platform.trashed_items
    FOR EACH ROW WHEN ((old.source_module = 'M06'::TEXT)) EXECUTE FUNCTION app_internal.apply_bucket_trash_transition
    ();

CREATE TRIGGER trashed_items_apply_calendar_transition AFTER UPDATE OF state ON account_platform.trashed_items
    FOR EACH ROW WHEN (((old.source_module = 'M05'::TEXT) AND (old.source_type = 'event'::TEXT)))
    EXECUTE FUNCTION app_internal.apply_calendar_trash_transition();

CREATE TRIGGER trashed_items_apply_diary_transition AFTER UPDATE OF state ON account_platform.trashed_items
    FOR EACH ROW WHEN (((old.source_module = 'M01'::TEXT) AND (old.source_type = 'diary_entry'::TEXT)))
    EXECUTE FUNCTION app_internal.apply_diary_trash_transition();

CREATE TRIGGER trashed_items_apply_food_places_transition AFTER UPDATE OF state ON account_platform.trashed_items
    FOR EACH ROW WHEN (((old.source_module = 'M03'::TEXT) AND (old.source_type = ANY (ARRAY['place'::TEXT,
    'visit'::TEXT, 'collection'::TEXT])))) EXECUTE FUNCTION app_internal.apply_food_places_trash_transition
    ();

CREATE TRIGGER trashed_items_apply_m08_transition AFTER UPDATE OF state ON account_platform.trashed_items
    FOR EACH ROW WHEN ((old.source_module = 'M08'::TEXT)) EXECUTE FUNCTION app_internal.m08_apply_trash_transition
    ();

CREATE TRIGGER trashed_items_apply_m09_transition AFTER UPDATE OF state ON account_platform.trashed_items
    FOR EACH ROW WHEN (((old.source_module = 'M09'::TEXT) AND (old.source_type = 'comment'::TEXT)))
    EXECUTE FUNCTION app_internal.m09_apply_trash_transition();

CREATE TRIGGER trashed_items_apply_money_transition AFTER UPDATE OF state ON account_platform.trashed_items
    FOR EACH ROW WHEN (((old.source_module = 'M07'::TEXT) AND (old.source_type = 'expense'::TEXT)))
    EXECUTE FUNCTION app_internal.apply_money_trash_transition();

CREATE TRIGGER trashed_items_apply_trip_transition AFTER UPDATE OF state ON account_platform.trashed_items
    FOR EACH ROW WHEN (((old.source_module = 'M04'::TEXT) AND (old.source_type = 'trip'::TEXT)))
    EXECUTE FUNCTION app_internal.apply_trip_trash_transition();

CREATE TRIGGER trashed_items_release_calendar_links AFTER UPDATE OF state ON account_platform.trashed_items
    FOR EACH ROW WHEN (((old.source_module = 'M05'::TEXT) AND (old.source_type = 'event'::TEXT)
    AND (old.state = 'trashed'::TEXT) AND (new.state = 'purged'::TEXT))) EXECUTE FUNCTION
    app_internal.on_calendar_event_purged();
