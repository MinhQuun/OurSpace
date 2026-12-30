-- Account Platform / Indexes

CREATE INDEX account_export_artifacts_expiry ON account_platform.account_export_artifacts
    USING btree (expires_at, id);

CREATE INDEX account_lifecycle_requests_by_account ON account_platform.account_lifecycle_requests
    USING btree (account_id, requested_at DESC, id DESC);

CREATE INDEX backup_jobs_account_created ON account_platform.backup_jobs
    USING btree (account_id, created_at DESC);

CREATE UNIQUE INDEX credential_change_pending ON account_platform.credential_changes
    USING btree (account_id) WHERE (completed_at IS NULL);

CREATE INDEX export_jobs_account_created ON account_platform.export_jobs
    USING btree (account_id, created_at DESC);

CREATE UNIQUE INDEX mfa_one_live_enrollment ON account_platform.mfa_enrollments
    USING btree (account_id) WHERE (state <> ALL (ARRAY['cancelled'::TEXT, 'disabled'::TEXT]));

CREATE UNIQUE INDEX notifications_dedup ON account_platform.notifications
    USING btree (recipient_id, dedup_key) WHERE (dedup_key IS NOT NULL);

CREATE INDEX notifications_recipient_created ON account_platform.notifications
    USING btree (recipient_id, created_at DESC) WHERE (hidden_at IS NULL);

CREATE INDEX notifications_unread ON account_platform.notifications
    USING btree (recipient_id, created_at DESC) WHERE ((read_at IS NULL)
    AND (hidden_at IS NULL));

CREATE UNIQUE INDEX one_active_couple_space_per_account ON account_platform.couple_memberships
    USING btree (account_id) WHERE (space_state = 'active'::TEXT);

CREATE UNIQUE INDEX one_live_profile_field_grant ON account_platform.profile_field_grants
    USING btree (profile_id, field, grantee_id, space_id) WHERE (revoked_at IS NULL);

CREATE UNIQUE INDEX one_live_resource_grant ON account_platform.resource_grants
    USING btree (resource_id, grantee_id, space_id) WHERE (revoked_at IS NULL);

CREATE INDEX pairing_invitations_creator ON account_platform.pairing_invitations
    USING btree (creator_id, created_at DESC);

CREATE INDEX pairing_invitations_recipient ON account_platform.pairing_invitations
    USING btree (accepted_by) WHERE (accepted_by IS NOT NULL);

CREATE INDEX restore_jobs_account_created ON account_platform.restore_jobs
    USING btree (account_id, created_at DESC);

CREATE INDEX security_events_by_account ON account_platform.security_events
    USING btree (account_id, created_at DESC, id DESC);

CREATE INDEX sessions_account_active ON account_platform.sessions USING btree (account_id,
    expires_at) WHERE (revoked_at IS NULL);

CREATE INDEX trashed_items_expires ON account_platform.trashed_items
    USING btree (expires_at) WHERE (state = 'trashed'::TEXT);

CREATE INDEX trashed_items_owner_state ON account_platform.trashed_items
    USING btree (owner_id, state, trashed_at DESC);
