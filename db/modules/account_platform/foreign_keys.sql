-- Account Platform / Foreign Keys

ALTER TABLE ONLY account_platform.account_export_artifacts
    ADD CONSTRAINT account_export_artifacts_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.account_lifecycle_requests
    ADD CONSTRAINT account_lifecycle_requests_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.account_lifecycle_requests
    ADD CONSTRAINT account_lifecycle_requests_disconnected_space_id_fkey FOREIGN KEY (
        disconnected_space_id) REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.backup_jobs
    ADD CONSTRAINT backup_jobs_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.backup_manifests
    ADD CONSTRAINT backup_manifests_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.backup_manifests
    ADD CONSTRAINT backup_manifests_job_id_fkey FOREIGN KEY (job_id)
        REFERENCES account_platform.backup_jobs(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.backup_manifests
    ADD CONSTRAINT backup_manifests_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.couple_memberships
    ADD CONSTRAINT couple_memberships_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.couple_memberships
    ADD CONSTRAINT couple_memberships_space_id_space_state_fkey FOREIGN KEY (space_id, space_state)
        REFERENCES account_platform.couple_spaces(id, state) ON UPDATE CASCADE ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.couple_profile_revisions
    ADD CONSTRAINT couple_profile_revisions_space_id_actor_id_fkey FOREIGN KEY (space_id, actor_id)
        REFERENCES account_platform.couple_memberships(space_id, account_id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.couple_profile_revisions
    ADD CONSTRAINT couple_profile_revisions_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_profiles(space_id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.couple_profiles
    ADD CONSTRAINT couple_profiles_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.couple_profiles
    ADD CONSTRAINT couple_profiles_space_id_updated_by_fkey FOREIGN KEY (space_id, updated_by)
        REFERENCES account_platform.couple_memberships(space_id, account_id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.couple_spaces
    ADD CONSTRAINT couple_spaces_invitation_id_fkey FOREIGN KEY (invitation_id)
        REFERENCES account_platform.pairing_invitations(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.credential_changes
    ADD CONSTRAINT credential_changes_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.credential_security_events
    ADD CONSTRAINT credential_security_events_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.export_jobs
    ADD CONSTRAINT export_jobs_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.export_manifests
    ADD CONSTRAINT export_manifests_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.export_manifests
    ADD CONSTRAINT export_manifests_job_id_fkey FOREIGN KEY (job_id)
        REFERENCES account_platform.export_jobs(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.export_manifests
    ADD CONSTRAINT export_manifests_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.home_widget_preferences
    ADD CONSTRAINT home_widget_preferences_user_id_fkey FOREIGN KEY (user_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.mfa_enrollments
    ADD CONSTRAINT mfa_enrollments_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.notification_preferences
    ADD CONSTRAINT notification_preferences_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.notifications
    ADD CONSTRAINT notifications_recipient_id_fkey FOREIGN KEY (recipient_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.notifications
    ADD CONSTRAINT notifications_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.pairing_invitations
    ADD CONSTRAINT pairing_invitations_accepted_by_fkey FOREIGN KEY (accepted_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.pairing_invitations
    ADD CONSTRAINT pairing_invitations_creator_id_fkey FOREIGN KEY (creator_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.personal_preferences
    ADD CONSTRAINT personal_preferences_user_id_fkey FOREIGN KEY (user_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.profile_field_grants
    ADD CONSTRAINT profile_field_grants_profile_id_fkey FOREIGN KEY (profile_id)
        REFERENCES account_platform.profiles(user_id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.profile_field_grants
    ADD CONSTRAINT profile_field_grants_space_id_grantee_id_fkey FOREIGN KEY (space_id, grantee_id)
        REFERENCES account_platform.couple_memberships(space_id, account_id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.profile_field_grants
    ADD CONSTRAINT profile_field_grants_space_id_profile_id_fkey FOREIGN KEY (space_id, profile_id)
        REFERENCES account_platform.couple_memberships(space_id, account_id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.profiles
    ADD CONSTRAINT profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES account_platform.accounts(
        id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.resource_grants
    ADD CONSTRAINT resource_grants_resource_id_granted_by_fkey FOREIGN KEY (resource_id, granted_by)
        REFERENCES account_platform.resources(id, owner_id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.resource_grants
    ADD CONSTRAINT resource_grants_space_id_granted_by_fkey FOREIGN KEY (space_id, granted_by)
        REFERENCES account_platform.couple_memberships(space_id, account_id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.resource_grants
    ADD CONSTRAINT resource_grants_space_id_grantee_id_fkey FOREIGN KEY (space_id, grantee_id)
        REFERENCES account_platform.couple_memberships(space_id, account_id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.resource_links
    ADD CONSTRAINT resource_links_source_id_fkey FOREIGN KEY (source_id)
        REFERENCES account_platform.resources(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.resource_links
    ADD CONSTRAINT resource_links_target_id_fkey FOREIGN KEY (target_id)
        REFERENCES account_platform.resources(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.resources
    ADD CONSTRAINT resources_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES account_platform.accounts
        (id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.restore_jobs
    ADD CONSTRAINT restore_jobs_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.restore_jobs
    ADD CONSTRAINT restore_jobs_approved_by_fkey FOREIGN KEY (approved_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.restore_jobs
    ADD CONSTRAINT restore_jobs_source_job_id_fkey FOREIGN KEY (source_job_id)
        REFERENCES account_platform.backup_jobs(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.restore_jobs
    ADD CONSTRAINT restore_jobs_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.security_events
    ADD CONSTRAINT security_events_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY account_platform.session_revocations
    ADD CONSTRAINT session_revocations_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.session_revocations
    ADD CONSTRAINT session_revocations_session_id_fkey FOREIGN KEY (session_id)
        REFERENCES account_platform.sessions(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.sessions
    ADD CONSTRAINT sessions_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.space_disconnects
    ADD CONSTRAINT space_disconnects_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.space_disconnects
    ADD CONSTRAINT space_disconnects_space_id_initiated_by_fkey FOREIGN KEY (space_id, initiated_by)
        REFERENCES account_platform.couple_memberships(space_id, account_id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.trashed_items
    ADD CONSTRAINT trashed_items_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY account_platform.trashed_items
    ADD CONSTRAINT trashed_items_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;
