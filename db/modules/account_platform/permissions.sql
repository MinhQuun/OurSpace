-- Account Platform / Permissions

ALTER TABLE ONLY account_platform.export_jobs FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.export_manifests FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.notifications FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.resources FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.account_export_artifacts FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.account_lifecycle_requests FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.accounts FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.backup_jobs FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.backup_manifests FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.couple_memberships FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.couple_profile_revisions FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.couple_profiles FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.couple_spaces FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.credential_changes FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.credential_security_events FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.home_widget_preferences FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.mfa_enrollments FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.notification_audit FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.notification_preferences FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.pairing_invitations FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.personal_preferences FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.profile_field_grants FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.profiles FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.resource_grants FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.resource_links FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.restore_jobs FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.security_events FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.session_revocations FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.sessions FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.space_disconnects FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY account_platform.trashed_items FORCE ROW LEVEL SECURITY;

ALTER TABLE account_platform.account_export_artifacts ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.account_lifecycle_requests ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.accounts ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.backup_jobs ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.backup_manifests ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.couple_memberships ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.couple_profile_revisions ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.couple_profiles ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.couple_spaces ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.credential_changes ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.credential_security_events ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.export_jobs ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.export_manifests ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.home_widget_preferences ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.mfa_enrollments ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.notification_audit ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.notification_preferences ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.notifications ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.pairing_invitations ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.personal_preferences ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.profile_field_grants ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.profiles ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.resource_grants ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.resource_links ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.resources ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.restore_jobs ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.security_events ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.session_revocations ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.sessions ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.space_disconnects ENABLE ROW LEVEL SECURITY;

ALTER TABLE account_platform.trashed_items ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON FUNCTION app_internal.approve_restore_job(p_session_hash TEXT, p_command UUID,
    p_restore_job UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.approve_restore_job(p_session_hash TEXT, p_command UUID,
    p_restore_job UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.authenticate_session(p_token_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.authenticate_session(p_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.authorize_mfa_removal(p_token_hash TEXT, p_provider_token TEXT,
    p_enrollment_id UUID, p_expected_version BIGINT, p_receipt_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.authorize_mfa_removal(p_token_hash TEXT, p_provider_token TEXT,
    p_enrollment_id UUID, p_expected_version BIGINT, p_receipt_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.begin_credential_change(p_token TEXT, p_id UUID, p_receipt TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.begin_mfa_enrollment(p_token_hash TEXT, p_provider_token TEXT,
    p_enrollment_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.begin_mfa_enrollment(p_token_hash TEXT, p_provider_token TEXT,
    p_enrollment_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.bound_mfa_factor(p_token_hash TEXT, p_enrollment_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.can_read_couple_profile(p_session_hash TEXT, p_space UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.can_read_resource(p_session_hash TEXT, p_resource UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.cancel_pending_mfa(p_token_hash TEXT, p_provider_token TEXT,
    p_enrollment_id UUID, p_expected_version BIGINT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.cancel_pending_mfa(p_token_hash TEXT, p_provider_token TEXT,
    p_enrollment_id UUID, p_expected_version BIGINT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.check_auth_rate_limit(p_action TEXT, p_subject_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.check_auth_rate_limit(p_action TEXT, p_subject_hash TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.check_couple_membership() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.check_disconnect_state() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.confirm_pairing(p_session_hash TEXT, p_command UUID, p_id UUID,
    p_recipient UUID, p_version BIGINT, p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.consume_auth_rate_limit(p_action TEXT, p_subject_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.consume_auth_rate_limit(p_action TEXT, p_subject_hash TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.consume_pairing_request(p_session_hash TEXT, p_action TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.consume_pairing_request(p_session_hash TEXT, p_action TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.consume_password_recovery(p_digest TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.create_account_export_artifact(p_session_hash TEXT, p_command
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.create_backup_job(p_session_hash TEXT, p_command UUID, p_scope
    TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.create_export_job(p_session_hash TEXT, p_command UUID, p_scope
    TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.create_pairing_invitation(p_session_hash TEXT, p_id UUID,
    p_invite_hash TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.create_restore_job(p_session_hash TEXT, p_command UUID, p_scope
    TEXT, p_source_job UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.current_mfa_enrollment(p_token_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.deactivate_my_account(p_session_hash TEXT, p_provider_token TEXT,
    p_command UUID, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.deactivate_my_account(p_session_hash TEXT, p_provider_token TEXT,
    p_command UUID, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.decide_pairing_invitation(p_session_hash TEXT, p_command UUID,
    p_id UUID, p_action TEXT, p_invite_hash TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.disconnect_actor(p_session_hash TEXT, p_provider_token TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.disconnect_space(p_session_hash TEXT, p_provider_token TEXT,
    p_command UUID, p_space UUID, p_version BIGINT, p_confirmed BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.download_export_job(p_session_hash TEXT, p_job_id UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.download_export_job(p_session_hash TEXT, p_job_id UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.enqueue_platform_notification(p_recipient_id UUID, p_space_id
    UUID, p_notification_type TEXT, p_source_module TEXT, p_source_id UUID, p_title_key TEXT,
    p_body_key TEXT, p_link_href TEXT, p_dedup_key TEXT, p_is_essential BOOLEAN, p_event_at
    TIMESTAMP WITH TIME ZONE) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.export_my_account_section(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.finalize_expired_space(p_session_hash TEXT, p_command UUID,
    p_space UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.finalize_expired_space(p_session_hash TEXT, p_command UUID,
    p_space UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.finish_credential_change(p_token TEXT, p_id UUID, p_receipt TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.finish_credential_change(p_token TEXT, p_id UUID, p_receipt TEXT)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.finish_mfa_removal(p_provider_token TEXT, p_enrollment_id UUID,
    p_receipt_hash TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.finish_mfa_removal(p_provider_token TEXT, p_enrollment_id UUID,
    p_receipt_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.guard_account_export_artifact()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_couple_identity() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_couple_profile() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_couple_profile_revision()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_disconnect_record() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_mfa_enrollment() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_pairing_invitation() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_personal_preferences() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_profile_field_grant() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_profile_identity() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_resource_grant() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_resource_identity() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_trash_transition() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_upload_intent() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.hide_notification(p_session_hash TEXT, p_notification UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.inspect_effective_resource_access(p_session_hash TEXT,
    p_resource UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.inspect_effective_resource_access(p_session_hash TEXT, p_resource
    UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.inspect_pairing_invitation(p_session_hash TEXT, p_id UUID,
    p_invite_hash TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.inspect_pairing_invitation(p_session_hash TEXT, p_id UUID,
    p_invite_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.inspect_resource_access(p_session_hash TEXT, p_resource UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.invalidate_credential_sessions(p_token TEXT, p_event UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.invalidate_inactive_account_sessions()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.invalidate_mfa_sessions() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.issue_profile_field_grant(p_session_hash TEXT, p_command UUID,
    p_profile UUID, p_space UUID, p_recipient UUID, p_field TEXT, p_version BIGINT, p_confirmed
    BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.issue_resource_grant(p_session_hash TEXT, p_command UUID,
    p_resource UUID, p_space UUID, p_recipient UUID, p_role TEXT, p_version BIGINT, p_confirmed
    BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.issue_verified_session(p_provider_token TEXT, p_display_name
    TEXT, p_session_id UUID, p_token_hash TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.issue_verified_session(p_provider_token TEXT, p_display_name TEXT,
    p_session_id UUID, p_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.keep_upload_separate(p_session_hash TEXT, p_upload UUID,
    p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_anniversaries(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_anniversaries(p_session_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_backup_jobs(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_export_jobs(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_my_privacy_overview(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_my_privacy_overview(p_session_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_my_profile_field_grants(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_my_security_activity(p_session_hash TEXT, p_limit INTEGER)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_my_security_activity(p_session_hash TEXT, p_limit INTEGER)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_my_spaces(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_my_spaces(p_session_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_owned_resource_grants(p_session_hash TEXT, p_resource UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_owned_resource_grants_detailed(p_session_hash TEXT,
    p_resource UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_owned_resource_grants_detailed(p_session_hash TEXT,
    p_resource UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_pairing_invitations(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_restore_jobs(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_restore_jobs_detailed(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_restore_jobs_detailed(p_session_hash TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_sessions(p_token_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_trashed_items(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_trashed_items_with_status(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_trashed_items_with_status(p_session_hash TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.lock_active_space_write(p_session_hash TEXT, p_space UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.lock_mfa_account() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.lock_shared_resource_edit(p_session_hash TEXT, p_space UUID,
    p_resource UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.mark_all_notifications_read(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.mark_notification_read(p_session_hash TEXT, p_notification UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.notification_row_visible(p_session_hash TEXT, p_notif
    account_platform.notifications) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.notify_essential_security_event()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.notify_space_frozen() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.open_notification_target(p_session_hash TEXT, p_notification_id
    UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.open_notification_target(p_session_hash TEXT, p_notification_id
    UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.pending_credential_change(p_token TEXT, p_id UUID, p_receipt
    TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.pending_mfa_removal(p_provider_token TEXT, p_enrollment_id UUID,
    p_receipt_hash TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.provider_claims(p_token TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.purge_expired_account_export_artifacts(p_limit INTEGER)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.purge_expired_trashed_items(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.purge_trashed_item(p_session_hash TEXT, p_command UUID, p_item
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_account_export_artifact(p_session_hash TEXT, p_artifact
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_account_lifecycle_status(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_account_lifecycle_status(p_session_hash TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_couple_profile(p_session_hash TEXT, p_space UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_couple_profile_extended(p_session_hash TEXT, p_space UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_couple_profile_extended(p_session_hash TEXT, p_space UUID)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_couple_profile_history(p_session_hash TEXT, p_space UUID,
    p_before BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_home_dashboard(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_home_dashboard(p_session_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_my_avatar_status(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_my_avatar_status(p_session_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_my_profile(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_notification_preferences(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_notifications(p_session_hash TEXT, p_limit INTEGER,
    p_include_read BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_partner_profile(p_session_hash TEXT, p_space UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_personal_preferences(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_storage_overview(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_storage_overview(p_session_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.record_couple_profile_revision()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.record_mfa_factor(p_token_hash TEXT, p_provider_token TEXT,
    p_enrollment_id UUID, p_expected_version BIGINT, p_factor_id UUID, p_verified BOOLEAN)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.record_mfa_factor(p_token_hash TEXT, p_provider_token TEXT,
    p_enrollment_id UUID, p_expected_version BIGINT, p_factor_id UUID, p_verified BOOLEAN) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.record_mfa_recovery(p_token_hash TEXT, p_provider_token TEXT,
    p_enrollment_id UUID, p_expected_version BIGINT, p_receipt_hash TEXT, p_acknowledge BOOLEAN)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.record_mfa_recovery(p_token_hash TEXT, p_provider_token TEXT,
    p_enrollment_id UUID, p_expected_version BIGINT, p_receipt_hash TEXT, p_acknowledge BOOLEAN) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.record_my_security_event(p_session_hash TEXT, p_event_type TEXT,
    p_outcome TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.record_my_security_event(p_session_hash TEXT, p_event_type TEXT,
    p_outcome TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.replace_mfa_recovery_receipt(p_token_hash TEXT, p_provider_token
    TEXT, p_enrollment_id UUID, p_expected_version BIGINT, p_receipt_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.replace_mfa_recovery_receipt(p_token_hash TEXT, p_provider_token
    TEXT, p_enrollment_id UUID, p_expected_version BIGINT, p_receipt_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.request_account_deletion(p_session_hash TEXT, p_provider_token
    TEXT, p_command UUID, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.request_account_deletion(p_session_hash TEXT, p_provider_token
    TEXT, p_command UUID, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.require_active_space_for_shared_resource(p_resource_id UUID,
    p_for_update BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.reset_auth_rate_limit(p_action TEXT, p_subject_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.reset_auth_rate_limit(p_action TEXT, p_subject_hash TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.resource_actor_can_read(p_actor UUID, p_resource UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.resource_sharing_options(p_session_hash TEXT, p_resource UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.restore_trashed_item(p_session_hash TEXT, p_command UUID, p_item
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.revoke_other_sessions(p_token_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.revoke_other_sessions(p_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.revoke_profile_field_grant(p_session_hash TEXT, p_command UUID,
    p_profile UUID, p_grant UUID, p_version BIGINT, p_confirmed BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.revoke_resource_grant(p_session_hash TEXT, p_command UUID,
    p_resource UUID, p_grant UUID, p_version BIGINT, p_confirmed BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.revoke_session(p_token_hash TEXT, p_session_id UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.revoke_session(p_token_hash TEXT, p_session_id UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.security_event_summary(p_event_type TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.session_actor(p_token_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.trash_item_purgeable(p_item_id UUID, p_source_module TEXT,
    p_source_type TEXT, p_source_id UUID, p_trashed_at TIMESTAMP WITH TIME ZONE, p_expires_at
    TIMESTAMP WITH TIME ZONE, p_checked_at TIMESTAMP WITH TIME ZONE)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.unread_notification_count(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_couple_profile(p_session_hash TEXT, p_command UUID,
    p_space UUID, p_version BIGINT, p_title TEXT, p_accent TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_couple_profile_links(p_session_hash TEXT, p_command UUID,
    p_space UUID, p_version BIGINT, p_cover_media_ref UUID, p_anniversary_id UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.update_couple_profile_links(p_session_hash TEXT, p_command UUID,
    p_space UUID, p_version BIGINT, p_cover_media_ref UUID, p_anniversary_id UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.update_home_widgets(p_session_hash TEXT, p_command UUID,
    p_version BIGINT, p_widgets JSONB) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.update_home_widgets(p_session_hash TEXT, p_command UUID,
    p_version BIGINT, p_widgets JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.update_my_profile(p_session_hash TEXT, p_command UUID, p_version
    BIGINT, p_display_name TEXT, p_nickname TEXT, p_birthday DATE, p_bio TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_my_profile(p_session_hash TEXT, p_command UUID, p_version
    BIGINT, p_display_name TEXT, p_nickname TEXT, p_birthday DATE, p_bio TEXT, p_avatar_ref UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.update_my_profile(p_session_hash TEXT, p_command UUID, p_version
    BIGINT, p_display_name TEXT, p_nickname TEXT, p_birthday DATE, p_bio TEXT, p_avatar_ref UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.update_my_profile_avatar(p_session_hash TEXT, p_command UUID,
    p_version BIGINT, p_avatar_ref UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.update_my_profile_avatar(p_session_hash TEXT, p_command UUID,
    p_version BIGINT, p_avatar_ref UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.update_notification_preferences(p_session_hash TEXT, p_command
    UUID, p_version BIGINT, p_enabled BOOLEAN, p_quiet_enabled BOOLEAN, p_quiet_start INTEGER,
    p_quiet_end INTEGER, p_type_preferences JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_personal_preferences(p_session_hash TEXT, p_command UUID,
    p_version BIGINT, p_theme TEXT, p_language TEXT, p_timezone TEXT, p_date_format TEXT,
    p_hour_cycle TEXT, p_reduced_motion TEXT, p_font_scale NUMERIC)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.valid_home_widgets(p_widgets JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.visible_resource_links(p_session_hash TEXT, p_source UUID)
    FROM PUBLIC;
