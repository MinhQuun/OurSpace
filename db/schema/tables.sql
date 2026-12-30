-- Application tables by schema
-- 01. account_platform
-- 02. app_internal
-- 03. bucket_list
-- 04. budget_savings
-- 05. couple_calendar
-- 06. couple_interaction
-- 07. food_places
-- 08. media_library
-- 09. photobooks
-- 10. special_moments
-- 11. travel_planner

-- ============================================================================
-- 01. account_platform
-- ============================================================================

CREATE TABLE account_platform.account_export_artifacts (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    account_id UUID NOT NULL,
    section TEXT NOT NULL,
    payload BYTEA NOT NULL,
    sha256 TEXT GENERATED ALWAYS AS (encode(sha256(payload), 'hex'::TEXT)) STORED,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE DEFAULT (clock_timestamp() + '01:00:00'::INTERVAL) NOT NULL,
    CONSTRAINT account_export_artifacts_check CHECK ((expires_at > created_at)),
    CONSTRAINT account_export_artifacts_payload_check CHECK (((octet_length(payload) >= 1)
        AND (octet_length(payload) <= 1048576))),
    CONSTRAINT account_export_artifacts_section_check CHECK ((section =
        'm10.account_profile_preferences'::TEXT)),
    CONSTRAINT account_export_artifacts_pkey PRIMARY KEY (id)
);

CREATE TABLE account_platform.account_lifecycle_requests (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    account_id UUID NOT NULL,
    request_type TEXT NOT NULL,
    status TEXT NOT NULL,
    policy_lock_reason TEXT,
    disconnected_space_id UUID,
    command_id UUID NOT NULL,
    requested_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT account_lifecycle_requests_policy_lock_reason_check CHECK (((policy_lock_reason IS
        NULL) OR ((length(btrim(policy_lock_reason)) >= 1) AND (length(btrim(policy_lock_reason)) <=
        120)))),
    CONSTRAINT account_lifecycle_requests_request_type_check CHECK ((request_type = ANY (ARRAY[
        'deactivate'::TEXT, 'delete_request'::TEXT]))),
    CONSTRAINT account_lifecycle_requests_status_check CHECK ((status = ANY (ARRAY[
        'active_deactivated'::TEXT, 'pending_policy_lock'::TEXT, 'processing'::TEXT]))),
    CONSTRAINT account_lifecycle_requests_pkey PRIMARY KEY (id),
    CONSTRAINT account_lifecycle_requests_account_id_command_id_key UNIQUE (account_id, command_id)
);

CREATE TABLE account_platform.accounts (
    id UUID NOT NULL,
    state TEXT DEFAULT 'pending_verification'::TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    security_version BIGINT DEFAULT 1 NOT NULL,
    credentials_invalid_before BIGINT,
    CONSTRAINT accounts_security_version_check CHECK ((security_version > 0)),
    CONSTRAINT accounts_state_check CHECK ((state = ANY (ARRAY['pending_verification'::TEXT,
        'active'::TEXT, 'deactivated'::TEXT, 'deletion_requested'::TEXT, 'deletion_processing'::TEXT,
        'deleted'::TEXT]))),
    CONSTRAINT accounts_pkey PRIMARY KEY (id)
);

CREATE TABLE account_platform.backup_jobs (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    account_id UUID NOT NULL,
    scope TEXT NOT NULL,
    status TEXT DEFAULT 'pending'::TEXT NOT NULL,
    result_ref TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    completed_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT backup_jobs_scope_check CHECK ((scope = ANY (ARRAY['personal'::TEXT, 'shared'::TEXT,
        'full_system'::TEXT]))),
    CONSTRAINT backup_jobs_status_check CHECK ((status = ANY (ARRAY['pending'::TEXT, 'completed'::TEXT,
        'failed'::TEXT]))),
    CONSTRAINT backup_jobs_pkey PRIMARY KEY (id)
);

CREATE TABLE account_platform.backup_manifests (
    job_id UUID NOT NULL,
    account_id UUID NOT NULL,
    scope TEXT NOT NULL,
    space_id UUID,
    manifest JSONB NOT NULL,
    manifest_sha256 TEXT NOT NULL,
    dependency_count INTEGER DEFAULT 0 NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT backup_manifests_dependency_count_check CHECK ((dependency_count >= 0)),
    CONSTRAINT backup_manifests_manifest_check CHECK ((jsonb_typeof(manifest) = 'object'::TEXT)),
    CONSTRAINT backup_manifests_scope_check CHECK ((scope = ANY (ARRAY['personal'::TEXT, 'shared'::TEXT,
        'full_system'::TEXT]))),
    CONSTRAINT backup_manifests_pkey PRIMARY KEY (job_id)
);

CREATE TABLE account_platform.couple_memberships (
    space_id UUID NOT NULL,
    account_id UUID NOT NULL,
    slot SMALLINT NOT NULL,
    space_state TEXT DEFAULT 'active'::TEXT NOT NULL,
    joined_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT couple_memberships_slot_check CHECK ((slot = ANY (ARRAY[1, 2]))),
    CONSTRAINT couple_memberships_pkey PRIMARY KEY (space_id, account_id),
    CONSTRAINT couple_memberships_space_id_slot_key UNIQUE (space_id, slot)
);

CREATE TABLE account_platform.couple_profile_revisions (
    space_id UUID NOT NULL,
    version BIGINT NOT NULL,
    title TEXT,
    actor_id UUID NOT NULL,
    recorded_at TIMESTAMP WITH TIME ZONE NOT NULL,
    accent TEXT,
    cover_media_ref UUID,
    anniversary_id UUID,
    CONSTRAINT couple_profile_revisions_version_check CHECK ((version > 0)),
    CONSTRAINT couple_profile_revisions_pkey PRIMARY KEY (space_id, version)
);

CREATE TABLE account_platform.couple_profiles (
    space_id UUID NOT NULL,
    title TEXT,
    version BIGINT DEFAULT 1 NOT NULL,
    updated_by UUID NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    accent TEXT,
    cover_media_ref UUID,
    anniversary_id UUID,
    CONSTRAINT couple_profiles_accent_check CHECK (((accent IS NULL)
        OR (accent ~ '^#[0-9a-f]{6}$'::TEXT))),
    CONSTRAINT couple_profiles_title_check CHECK (((title IS NULL)
        OR (((length(btrim(title)) >= 1) AND (length(btrim(title)) <= 120))
        AND (title !~ '^[[:space:]]*$'::TEXT)))),
    CONSTRAINT couple_profiles_version_check CHECK ((version > 0)),
    CONSTRAINT couple_profiles_pkey PRIMARY KEY (space_id)
);

CREATE TABLE account_platform.couple_spaces (
    id UUID NOT NULL,
    invitation_id UUID NOT NULL,
    state TEXT DEFAULT 'active'::TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT couple_spaces_state_check CHECK ((state = ANY (ARRAY['active'::TEXT, 'disconnecting'::TEXT,
        'frozen'::TEXT, 'archived'::TEXT, 'closed'::TEXT]))),
    CONSTRAINT couple_spaces_version_check CHECK ((version > 0)),
    CONSTRAINT couple_spaces_pkey PRIMARY KEY (id),
    CONSTRAINT couple_spaces_id_state_key UNIQUE (id, state),
    CONSTRAINT couple_spaces_invitation_id_key UNIQUE (invitation_id)
);

CREATE TABLE account_platform.credential_changes (
    id UUID NOT NULL,
    account_id UUID NOT NULL,
    receipt_hash TEXT NOT NULL,
    started_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    completed_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT credential_changes_check CHECK (((completed_at IS NULL)
        OR (completed_at >= started_at))),
    CONSTRAINT credential_changes_receipt_hash_check CHECK ((receipt_hash ~ '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT credential_changes_pkey PRIMARY KEY (id)
);

CREATE TABLE account_platform.credential_security_events (
    id UUID NOT NULL,
    account_id UUID NOT NULL,
    occurred_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    invalid_before BIGINT NOT NULL,
    CONSTRAINT credential_security_events_pkey PRIMARY KEY (id)
);

CREATE TABLE account_platform.export_jobs (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    account_id UUID NOT NULL,
    scope TEXT NOT NULL,
    status TEXT DEFAULT 'pending'::TEXT NOT NULL,
    result_ref TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    completed_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT export_jobs_scope_check CHECK ((scope = ANY (ARRAY['personal'::TEXT, 'shared'::TEXT]))),
    CONSTRAINT export_jobs_status_check CHECK ((status = ANY (ARRAY['pending'::TEXT, 'completed'::TEXT,
        'failed'::TEXT]))),
    CONSTRAINT export_jobs_pkey PRIMARY KEY (id)
);

CREATE TABLE account_platform.export_manifests (
    job_id UUID NOT NULL,
    account_id UUID NOT NULL,
    scope TEXT NOT NULL,
    space_id UUID,
    resource_ids UUID[] DEFAULT ARRAY[]::UUID[] NOT NULL,
    manifest_sha256 TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE DEFAULT (clock_timestamp() + '01:00:00'::INTERVAL) NOT NULL,
    CONSTRAINT export_manifests_check CHECK ((expires_at > created_at)),
    CONSTRAINT export_manifests_scope_check CHECK ((scope = ANY (ARRAY['personal'::TEXT, 'shared'::TEXT]))),
    CONSTRAINT export_manifests_pkey PRIMARY KEY (job_id)
);

CREATE TABLE account_platform.home_widget_preferences (
    user_id UUID NOT NULL,
    widgets JSONB NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT home_widget_preferences_version_check CHECK ((version > 0)),
    CONSTRAINT home_widget_preferences_widgets_check CHECK (app_internal.valid_home_widgets(widgets)),
    CONSTRAINT home_widget_preferences_pkey PRIMARY KEY (user_id)
);

CREATE TABLE account_platform.mfa_enrollments (
    id UUID NOT NULL,
    account_id UUID NOT NULL,
    factor_type TEXT DEFAULT 'totp'::TEXT NOT NULL,
    provider_factor_id UUID,
    state TEXT DEFAULT 'pending'::TEXT NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    verified_at TIMESTAMP WITH TIME ZONE,
    recovery_issued_at TIMESTAMP WITH TIME ZONE,
    recovery_acknowledged_at TIMESTAMP WITH TIME ZONE,
    enabled_at TIMESTAMP WITH TIME ZONE,
    recovery_receipt_hash TEXT,
    removal_receipt_hash TEXT,
    CONSTRAINT mfa_enrollments_check CHECK ((updated_at >= created_at)),
    CONSTRAINT mfa_enrollments_check1 CHECK (((verified_at IS NULL)
        OR ((provider_factor_id IS NOT NULL) AND (verified_at >= created_at)))),
    CONSTRAINT mfa_enrollments_check2 CHECK (((recovery_issued_at IS NULL)
        OR ((verified_at IS NOT NULL) AND (recovery_issued_at >= verified_at)))),
    CONSTRAINT mfa_enrollments_check3 CHECK (((recovery_acknowledged_at IS NULL)
        OR ((recovery_issued_at IS NOT NULL) AND (recovery_acknowledged_at >= recovery_issued_at)))),
    CONSTRAINT mfa_enrollments_check4 CHECK (((enabled_at IS NULL)
        OR ((recovery_acknowledged_at IS NOT NULL) AND (enabled_at >= recovery_acknowledged_at)))),
    CONSTRAINT mfa_enrollments_check5 CHECK (((state <> 'pending'::TEXT)
        OR (verified_at IS NULL))),
    CONSTRAINT mfa_enrollments_check6 CHECK (((state <> 'verified'::TEXT)
        OR ((verified_at IS NOT NULL) AND (enabled_at IS NULL)))),
    CONSTRAINT mfa_enrollments_check7 CHECK (((state <> ALL (ARRAY['enabled'::TEXT, 'disabling'::TEXT,
        'disabled'::TEXT])) OR (enabled_at IS NOT NULL))),
    CONSTRAINT mfa_enrollments_check8 CHECK (((state <> ALL (ARRAY['pending'::TEXT, 'verified'::TEXT,
        'cancelling'::TEXT, 'cancelled'::TEXT])) OR (enabled_at IS NULL))),
    CONSTRAINT mfa_enrollments_factor_type_check CHECK ((factor_type = 'totp'::TEXT)),
    CONSTRAINT mfa_enrollments_recovery_receipt_hash_check CHECK ((recovery_receipt_hash ~
        '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT mfa_enrollments_removal_receipt_hash_check CHECK ((removal_receipt_hash ~
        '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT mfa_enrollments_state_check CHECK ((state = ANY (ARRAY['pending'::TEXT, 'verified'::TEXT,
        'enabled'::TEXT, 'cancelling'::TEXT, 'cancelled'::TEXT, 'disabling'::TEXT, 'disabled'::TEXT]))),
    CONSTRAINT mfa_enrollments_version_check CHECK ((version > 0)),
    CONSTRAINT mfa_enrollments_pkey PRIMARY KEY (id),
    CONSTRAINT mfa_enrollments_provider_factor_id_key UNIQUE (provider_factor_id)
);

CREATE TABLE account_platform.notification_audit (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    actor_id UUID NOT NULL,
    notification_id UUID,
    action TEXT NOT NULL,
    space_id UUID,
    occurred_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    CONSTRAINT notification_audit_pkey PRIMARY KEY (id)
);

CREATE TABLE account_platform.notification_preferences (
    account_id UUID NOT NULL,
    version BIGINT DEFAULT 0 NOT NULL,
    enabled BOOLEAN DEFAULT TRUE NOT NULL,
    quiet_hours_enabled BOOLEAN DEFAULT FALSE NOT NULL,
    quiet_start_minutes INTEGER DEFAULT 1320 NOT NULL,
    quiet_end_minutes INTEGER DEFAULT 360 NOT NULL,
    type_preferences JSONB DEFAULT '{}'::JSONB NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    CONSTRAINT notification_preferences_quiet_end_minutes_check CHECK (((quiet_end_minutes >= 0)
        AND (quiet_end_minutes <= 1439))),
    CONSTRAINT notification_preferences_quiet_start_minutes_check CHECK (((quiet_start_minutes >= 0)
        AND (quiet_start_minutes <= 1439))),
    CONSTRAINT notification_preferences_pkey PRIMARY KEY (account_id)
);

CREATE TABLE account_platform.notifications (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    recipient_id UUID NOT NULL,
    space_id UUID,
    notification_type TEXT NOT NULL,
    source_module TEXT,
    source_id UUID,
    title_key TEXT,
    body_key TEXT,
    link_href TEXT,
    priority TEXT DEFAULT 'normal'::TEXT NOT NULL,
    is_essential BOOLEAN DEFAULT FALSE NOT NULL,
    read_at TIMESTAMP WITH TIME ZONE,
    hidden_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE,
    dedup_key TEXT,
    CONSTRAINT notifications_link_href_safe CHECK (((link_href IS NULL)
        OR (link_href ~ '^/[a-zA-Z0-9/_-]+$'::TEXT))),
    CONSTRAINT notifications_priority_check CHECK ((priority = ANY (ARRAY['low'::TEXT, 'normal'::TEXT,
        'high'::TEXT]))),
    CONSTRAINT notifications_pkey PRIMARY KEY (id)
);

CREATE TABLE account_platform.pairing_invitations (
    id UUID NOT NULL,
    creator_id UUID NOT NULL,
    token_hash TEXT NOT NULL,
    state TEXT DEFAULT 'pending'::TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT transaction_timestamp() NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE DEFAULT (transaction_timestamp() + '48:00:00'::INTERVAL) NOT
        NULL,
    accepted_by UUID,
    accepted_at TIMESTAMP WITH TIME ZONE,
    confirmed_at TIMESTAMP WITH TIME ZONE,
    ended_at TIMESTAMP WITH TIME ZONE,
    version BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT pairing_invitations_check CHECK ((expires_at = (created_at + '48:00:00'::INTERVAL))),
    CONSTRAINT pairing_invitations_check1 CHECK (((accepted_by IS NULL)
        OR (accepted_by <> creator_id))),
    CONSTRAINT pairing_invitations_check2 CHECK (((accepted_by IS NULL) = (accepted_at IS NULL))),
    CONSTRAINT pairing_invitations_check3 CHECK (((accepted_at IS NULL)
        OR ((accepted_at >= created_at) AND (accepted_at < expires_at)))),
    CONSTRAINT pairing_invitations_check4 CHECK (((confirmed_at IS NULL)
        OR ((accepted_at IS NOT NULL) AND (confirmed_at >= accepted_at)
        AND (confirmed_at < expires_at)))),
    CONSTRAINT pairing_invitations_check5 CHECK (((state <> 'pending'::TEXT)
        OR (accepted_by IS NULL))),
    CONSTRAINT pairing_invitations_check6 CHECK (((state <> ALL (ARRAY['awaiting_confirmation'::TEXT,
        'consumed'::TEXT])) OR (accepted_by IS NOT NULL))),
    CONSTRAINT pairing_invitations_check7 CHECK (((state = 'consumed'::TEXT) = (confirmed_at IS NOT
        NULL))),
    CONSTRAINT pairing_invitations_check8 CHECK (((state = ANY (ARRAY['consumed'::TEXT, 'rejected'::TEXT,
        'revoked'::TEXT, 'expired'::TEXT])) = (ended_at IS NOT NULL))),
    CONSTRAINT pairing_invitations_check9 CHECK (((ended_at IS NULL)
        OR (ended_at >= created_at))),
    CONSTRAINT pairing_invitations_state_check CHECK ((state = ANY (ARRAY['pending'::TEXT,
        'awaiting_confirmation'::TEXT, 'consumed'::TEXT, 'rejected'::TEXT, 'revoked'::TEXT,
        'expired'::TEXT]))),
    CONSTRAINT pairing_invitations_token_hash_check CHECK ((token_hash ~ '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT pairing_invitations_version_check CHECK ((version > 0)),
    CONSTRAINT pairing_invitations_pkey PRIMARY KEY (id),
    CONSTRAINT pairing_invitations_token_hash_key UNIQUE (token_hash)
);

CREATE TABLE account_platform.personal_preferences (
    user_id UUID NOT NULL,
    theme TEXT DEFAULT 'system'::TEXT NOT NULL,
    LANGUAGE TEXT DEFAULT 'vi-VN'::TEXT NOT NULL,
    timezone TEXT DEFAULT 'Asia/Ho_Chi_Minh'::TEXT NOT NULL,
    date_format TEXT DEFAULT 'dd/MM/yyyy'::TEXT NOT NULL,
    hour_cycle TEXT DEFAULT 'h23'::TEXT NOT NULL,
    reduced_motion TEXT DEFAULT 'system'::TEXT NOT NULL,
    font_scale NUMERIC(3, 2) DEFAULT 1 NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    modified_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT personal_preferences_date_format_check CHECK ((date_format = ANY (ARRAY['dd/MM/yyyy'::TEXT,
        'MM/dd/yyyy'::TEXT, 'yyyy-MM-dd'::TEXT]))),
    CONSTRAINT personal_preferences_font_scale_check CHECK (((font_scale >= (1)::NUMERIC)
        AND (font_scale <= (2)::NUMERIC))),
    CONSTRAINT personal_preferences_hour_cycle_check CHECK ((hour_cycle = ANY (ARRAY['h12'::TEXT,
        'h23'::TEXT]))),
    CONSTRAINT personal_preferences_language_check CHECK ((LANGUAGE = 'vi-VN'::TEXT)),
    CONSTRAINT personal_preferences_reduced_motion_check CHECK ((reduced_motion = ANY (ARRAY[
        'system'::TEXT, 'reduce'::TEXT]))),
    CONSTRAINT personal_preferences_theme_check CHECK ((theme = ANY (ARRAY['light'::TEXT, 'dark'::TEXT,
        'system'::TEXT]))),
    CONSTRAINT personal_preferences_version_check CHECK ((version > 0)),
    CONSTRAINT personal_preferences_pkey PRIMARY KEY (user_id)
);

CREATE TABLE account_platform.profile_field_grants (
    id UUID NOT NULL,
    profile_id UUID NOT NULL,
    field TEXT NOT NULL,
    grantee_id UUID NOT NULL,
    space_id UUID NOT NULL,
    granted_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    revoked_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT profile_field_grants_check CHECK ((profile_id <> grantee_id)),
    CONSTRAINT profile_field_grants_check1 CHECK (((revoked_at IS NULL)
        OR (revoked_at >= granted_at))),
    CONSTRAINT profile_field_grants_field_check CHECK ((field = ANY (ARRAY['display_name'::TEXT,
        'avatar_ref'::TEXT, 'nickname'::TEXT, 'birthday'::TEXT, 'bio'::TEXT]))),
    CONSTRAINT profile_field_grants_pkey PRIMARY KEY (id)
);

CREATE TABLE account_platform.profiles (
    user_id UUID NOT NULL,
    display_name TEXT NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    nickname TEXT,
    birthday DATE,
    bio TEXT,
    avatar_ref UUID,
    CONSTRAINT profiles_bio_check CHECK (((bio IS NULL) OR ((length(bio) >= 1)
        AND (length(bio) <= 4000)))),
    CONSTRAINT profiles_birthday_check CHECK (((birthday IS NULL) OR isfinite(birthday))),
    CONSTRAINT profiles_display_name_check CHECK (((length(btrim(display_name)) >= 1)
        AND (length(btrim(display_name)) <= 120))),
    CONSTRAINT profiles_nickname_check CHECK (((nickname IS NULL) OR ((length(nickname) >= 1)
        AND (length(nickname) <= 120)))),
    CONSTRAINT profiles_version_check CHECK ((version > 0)),
    CONSTRAINT profiles_pkey PRIMARY KEY (user_id)
);

CREATE TABLE account_platform.resource_grants (
    id UUID NOT NULL,
    resource_id UUID NOT NULL,
    granted_by UUID NOT NULL,
    grantee_id UUID NOT NULL,
    space_id UUID NOT NULL,
    role TEXT NOT NULL,
    granted_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    revoked_at TIMESTAMP WITH TIME ZONE,
    can_download BOOLEAN DEFAULT FALSE NOT NULL,
    can_publish BOOLEAN DEFAULT FALSE NOT NULL,
    CONSTRAINT resource_grants_check CHECK ((granted_by <> grantee_id)),
    CONSTRAINT resource_grants_check1 CHECK (((revoked_at IS NULL)
        OR (revoked_at >= granted_at))),
    CONSTRAINT resource_grants_publish_only_editor CHECK (((NOT can_publish)
        OR (role = 'editor'::TEXT))),
    CONSTRAINT resource_grants_role_check CHECK ((role = ANY (ARRAY['editor'::TEXT, 'contributor'::TEXT,
        'commenter'::TEXT, 'viewer'::TEXT]))),
    CONSTRAINT resource_grants_pkey PRIMARY KEY (id)
);

CREATE TABLE account_platform.resource_links (
    source_id UUID NOT NULL,
    target_id UUID NOT NULL,
    relation TEXT NOT NULL,
    CONSTRAINT resource_links_check CHECK ((source_id <> target_id)),
    CONSTRAINT resource_links_relation_check CHECK ((relation ~ '^[a-z][a-z0-9_]{0,63}$'::TEXT)),
    CONSTRAINT resource_links_pkey PRIMARY KEY (source_id, target_id, relation)
);

CREATE TABLE account_platform.resources (
    id UUID NOT NULL,
    module TEXT NOT NULL,
    kind TEXT NOT NULL,
    owner_id UUID NOT NULL,
    access_mode TEXT DEFAULT 'standard'::TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    deleted_at TIMESTAMP WITH TIME ZONE,
    version BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT resources_access_mode_check CHECK ((access_mode = ANY (ARRAY['standard'::TEXT,
        'conditional'::TEXT]))),
    CONSTRAINT resources_check CHECK (((deleted_at IS NULL) OR (deleted_at >= created_at))),
    CONSTRAINT resources_kind_check CHECK ((kind ~ '^[a-z][a-z0-9_]{0,63}$'::TEXT)),
    CONSTRAINT resources_module_check CHECK ((module ~ '^M0[1-9]$'::TEXT)),
    CONSTRAINT resources_version_check CHECK ((version > 0)),
    CONSTRAINT resources_pkey PRIMARY KEY (id),
    CONSTRAINT resources_id_owner_id_key UNIQUE (id, owner_id)
);

CREATE TABLE account_platform.restore_jobs (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    account_id UUID NOT NULL,
    scope TEXT NOT NULL,
    source_job_id UUID NOT NULL,
    status TEXT DEFAULT 'pending'::TEXT NOT NULL,
    result_ref TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    completed_at TIMESTAMP WITH TIME ZONE,
    space_id UUID,
    approved_by UUID,
    approved_at TIMESTAMP WITH TIME ZONE,
    integrity_verified BOOLEAN DEFAULT FALSE NOT NULL,
    CONSTRAINT restore_jobs_scope_check CHECK ((scope = ANY (ARRAY['personal'::TEXT, 'shared'::TEXT,
        'full_system'::TEXT]))),
    CONSTRAINT restore_jobs_status_check CHECK ((status = ANY (ARRAY['pending'::TEXT,
        'pending_approval'::TEXT, 'approved'::TEXT, 'completed'::TEXT, 'failed'::TEXT]))),
    CONSTRAINT restore_jobs_pkey PRIMARY KEY (id)
);

CREATE TABLE account_platform.security_events (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    account_id UUID NOT NULL,
    event_type TEXT NOT NULL,
    outcome TEXT NOT NULL,
    summary TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT security_events_event_type_check CHECK ((event_type = ANY (ARRAY['login_succeeded'::TEXT,
        'login_failed'::TEXT, 'login_rate_limited'::TEXT, 'logout'::TEXT, 'session_revoked'::TEXT,
        'other_sessions_revoked'::TEXT, 'password_recovery_requested'::TEXT, 'password_changed'::TEXT,
        'mfa_setup_started'::TEXT, 'mfa_verified'::TEXT, 'mfa_failed'::TEXT, 'mfa_recovery_issued'::TEXT,
        'mfa_recovery_replaced'::TEXT, 'mfa_enabled'::TEXT, 'mfa_cancelled'::TEXT,
        'mfa_removal_started'::TEXT, 'mfa_removed'::TEXT, 'mfa_rate_limited'::TEXT]))),
    CONSTRAINT security_events_outcome_check CHECK ((outcome = ANY (ARRAY['allowed'::TEXT, 'denied'::TEXT,
        'rate_limited'::TEXT]))),
    CONSTRAINT security_events_summary_check CHECK (((length(summary) >= 1)
        AND (length(summary) <= 200))),
    CONSTRAINT security_events_pkey PRIMARY KEY (id)
);

CREATE TABLE account_platform.session_revocations (
    session_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    revoked_at TIMESTAMP WITH TIME ZONE NOT NULL,
    reason TEXT NOT NULL,
    CONSTRAINT session_revocations_reason_check CHECK ((reason = ANY (ARRAY['user_revoked'::TEXT,
        'account_inactive'::TEXT, 'mfa_changed'::TEXT, 'credentials_invalidated'::TEXT]))),
    CONSTRAINT session_revocations_pkey PRIMARY KEY (session_id)
);

CREATE TABLE account_platform.sessions (
    id UUID NOT NULL,
    account_id UUID NOT NULL,
    token_hash TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE NOT NULL,
    revoked_at TIMESTAMP WITH TIME ZONE,
    last_seen TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT sessions_check CHECK ((expires_at > created_at)),
    CONSTRAINT sessions_check1 CHECK (((revoked_at IS NULL) OR (revoked_at >= created_at))),
    CONSTRAINT sessions_last_seen_valid CHECK ((last_seen >= created_at)),
    CONSTRAINT sessions_token_hash_check CHECK ((token_hash ~ '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT sessions_pkey PRIMARY KEY (id),
    CONSTRAINT sessions_token_hash_key UNIQUE (token_hash)
);

CREATE TABLE account_platform.space_disconnects (
    space_id UUID NOT NULL,
    initiated_by UUID NOT NULL,
    initiated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    processing_until TIMESTAMP WITH TIME ZONE GENERATED ALWAYS AS ((((initiated_at AT TIME ZONE
        'UTC'::TEXT) + '30 days'::INTERVAL) AT TIME ZONE 'UTC'::TEXT)) STORED,
    CONSTRAINT space_disconnects_pkey PRIMARY KEY (space_id)
);

CREATE TABLE account_platform.trashed_items (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    owner_id UUID NOT NULL,
    space_id UUID,
    source_module TEXT NOT NULL,
    source_type TEXT NOT NULL,
    source_id UUID NOT NULL,
    title_key TEXT NOT NULL,
    trashed_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE DEFAULT (now() + '720:00:00'::INTERVAL) NOT NULL,
    state TEXT DEFAULT 'trashed'::TEXT NOT NULL,
    CONSTRAINT trashed_items_source_module_check CHECK (((length(source_module) >= 1)
        AND (length(source_module) <= 20))),
    CONSTRAINT trashed_items_source_type_check CHECK (((length(source_type) >= 1)
        AND (length(source_type) <= 40))),
    CONSTRAINT trashed_items_state_check CHECK ((state = ANY (ARRAY['trashed'::TEXT, 'restored'::TEXT,
        'purged'::TEXT]))),
    CONSTRAINT trashed_items_title_key_check CHECK (((length(btrim(title_key)) >= 1)
        AND (length(btrim(title_key)) <= 200))),
    CONSTRAINT trashed_items_pkey PRIMARY KEY (id)
);

-- ============================================================================
-- 02. app_internal
-- ============================================================================

CREATE TABLE app_internal.audit_events (
    event_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    command_id UUID NOT NULL,
    module TEXT NOT NULL,
    action TEXT NOT NULL,
    resource_id UUID NOT NULL,
    recorded_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT audit_events_action_check CHECK ((action ~ '^[a-z][a-z0-9_.]{0,99}$'::TEXT)),
    CONSTRAINT audit_events_module_check CHECK ((module ~ '^M(0[1-9]|10)$'::TEXT)),
    CONSTRAINT audit_events_pkey PRIMARY KEY (event_id)
);

CREATE TABLE app_internal.auth_rate_buckets (
    action TEXT NOT NULL,
    subject_hash TEXT NOT NULL,
    window_start TIMESTAMP WITH TIME ZONE NOT NULL,
    count INTEGER NOT NULL,
    notified BOOLEAN DEFAULT FALSE NOT NULL,
    CONSTRAINT auth_rate_buckets_count_check CHECK ((count >= 0)),
    CONSTRAINT auth_rate_buckets_subject_hash_check CHECK ((subject_hash ~ '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT auth_rate_buckets_pkey PRIMARY KEY (action, subject_hash)
);

CREATE TABLE app_internal.auth_rate_policies (
    action TEXT NOT NULL,
    max_requests INTEGER NOT NULL,
    window_seconds INTEGER NOT NULL,
    CONSTRAINT auth_rate_policies_action_check CHECK ((action = ANY (ARRAY['login_fail'::TEXT,
        'signup'::TEXT, 'password_recovery'::TEXT, 'password_prepare'::TEXT, 'password_complete'::TEXT,
        'mfa_fail'::TEXT, 'mfa_reauth'::TEXT, 'mfa_resume_removal'::TEXT, 'auth_ip'::TEXT,
        'security_activity_list'::TEXT]))),
    CONSTRAINT auth_rate_policies_max_requests_check CHECK (((max_requests >= 1)
        AND (max_requests <= 1000))),
    CONSTRAINT auth_rate_policies_window_seconds_check CHECK (((window_seconds >= 1)
        AND (window_seconds <= 86400))),
    CONSTRAINT auth_rate_policies_pkey PRIMARY KEY (action)
);

CREATE TABLE app_internal.auth_verifier (
    singleton BOOLEAN DEFAULT TRUE NOT NULL,
    issuer TEXT NOT NULL,
    signing_key TEXT NOT NULL,
    CONSTRAINT auth_verifier_signing_key_check CHECK ((length(signing_key) >= 40)),
    CONSTRAINT auth_verifier_singleton_check CHECK (singleton),
    CONSTRAINT auth_verifier_pkey PRIMARY KEY (singleton)
);

CREATE TABLE app_internal.binary_objects (
    id UUID NOT NULL,
    resource_id UUID NOT NULL,
    purpose TEXT NOT NULL,
    bucket TEXT NOT NULL,
    object_key UUID DEFAULT gen_random_uuid() NOT NULL,
    byte_size BIGINT NOT NULL,
    sha256 TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT binary_objects_bucket_check CHECK ((bucket ~ '^[a-z][a-z0-9-]{0,62}$'::TEXT)),
    CONSTRAINT binary_objects_byte_size_check CHECK ((byte_size >= 0)),
    CONSTRAINT binary_objects_purpose_check CHECK ((purpose = ANY (ARRAY['original'::TEXT, 'preview'::TEXT,
        'document'::TEXT, 'variant'::TEXT]))),
    CONSTRAINT binary_objects_sha256_check CHECK ((sha256 ~ '^[a-f0-9]{64}$'::TEXT)),
    CONSTRAINT binary_objects_pkey PRIMARY KEY (id),
    CONSTRAINT binary_objects_bucket_object_key_key UNIQUE (bucket, object_key)
);

CREATE TABLE app_internal.command_receipts (
    actor_id UUID NOT NULL,
    command_id UUID NOT NULL,
    module TEXT NOT NULL,
    action TEXT NOT NULL,
    request_hash TEXT NOT NULL,
    result_ref UUID,
    committed_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT command_receipts_action_check CHECK ((action ~ '^[a-z][a-z0-9_.]{0,99}$'::TEXT)),
    CONSTRAINT command_receipts_module_check CHECK ((module ~ '^M(0[1-9]|10)$'::TEXT)),
    CONSTRAINT command_receipts_request_hash_check CHECK ((request_hash ~ '^[a-f0-9]{64}$'::TEXT)),
    CONSTRAINT command_receipts_pkey PRIMARY KEY (actor_id, command_id)
);

CREATE TABLE app_internal.outbox (
    event_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    command_id UUID NOT NULL,
    source_module TEXT NOT NULL,
    source_id UUID NOT NULL,
    source_revision BIGINT NOT NULL,
    event_type TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    available_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    completed_at TIMESTAMP WITH TIME ZONE,
    attempts INTEGER DEFAULT 0 NOT NULL,
    CONSTRAINT outbox_attempts_check CHECK ((attempts >= 0)),
    CONSTRAINT outbox_event_type_check CHECK ((event_type ~ '^[a-z][a-z0-9_.]{0,99}$'::TEXT)),
    CONSTRAINT outbox_source_module_check CHECK ((source_module ~ '^M(0[1-9]|10)$'::TEXT)),
    CONSTRAINT outbox_source_revision_check CHECK ((source_revision > 0)),
    CONSTRAINT outbox_pkey PRIMARY KEY (event_id),
    CONSTRAINT outbox_source_module_source_id_source_revision_event_type_key UNIQUE (source_module,
        source_id, source_revision, event_type)
);

CREATE TABLE app_internal.pairing_request_budgets (
    account_id UUID NOT NULL,
    action TEXT NOT NULL,
    window_started_at TIMESTAMP WITH TIME ZONE NOT NULL,
    requests INTEGER NOT NULL,
    CONSTRAINT pairing_request_budgets_requests_check CHECK ((requests >= 1)),
    CONSTRAINT pairing_request_budgets_pkey PRIMARY KEY (account_id, action)
);

CREATE TABLE app_internal.pairing_request_policies (
    action TEXT NOT NULL,
    max_requests INTEGER NOT NULL,
    window_seconds INTEGER NOT NULL,
    CONSTRAINT pairing_request_policies_action_check CHECK (((action = ANY (ARRAY['list'::TEXT,
        'create'::TEXT, 'inspect'::TEXT, 'accept'::TEXT, 'reject'::TEXT, 'revoke'::TEXT, 'confirm'::TEXT,
        'spaces_list'::TEXT, 'disconnect'::TEXT, 'permission_inspect'::TEXT, 'permission_list'::TEXT,
        'permission_grant'::TEXT, 'permission_revoke'::TEXT, 'binary_download'::TEXT, 'profile_read'::TEXT,
        'profile_update'::TEXT, 'profile_partner'::TEXT, 'profile_grants'::TEXT, 'profile_share'::TEXT,
        'profile_revoke'::TEXT, 'profile_couple'::TEXT, 'profile_couple_history'::TEXT,
        'profile_couple_update'::TEXT, 'profile_preferences'::TEXT, 'profile_preferences_update'::TEXT,
        'notifications_list'::TEXT, 'notifications_count'::TEXT, 'notifications_read'::TEXT,
        'notifications_hide'::TEXT, 'notifications_read_all'::TEXT, 'notifications_preferences'::TEXT,
        'notifications_preferences_update'::TEXT, 'trash_list'::TEXT, 'trash_restore'::TEXT,
        'trash_purge'::TEXT, 'trash_purge_expired'::TEXT, 'export_jobs_create'::TEXT,
        'export_jobs_list'::TEXT, 'backup_jobs_create'::TEXT, 'backup_jobs_list'::TEXT,
        'restore_jobs_create'::TEXT, 'restore_jobs_list'::TEXT, 'export_account_create'::TEXT,
        'export_account_download'::TEXT, 'media_share'::TEXT, 'media_upload_begin'::TEXT,
        'media_upload_status'::TEXT, 'media_upload_bytes'::TEXT, 'media_upload_cancel'::TEXT,
        'media_upload_reuse'::TEXT, 'media_list'::TEXT, 'media_preview'::TEXT, 'media_album_create'::TEXT,
        'media_album_list'::TEXT, 'media_album_add'::TEXT, 'media_album_remove'::TEXT,
        'media_album_update'::TEXT, 'media_variant_save'::TEXT, 'media_variant_list'::TEXT,
        'media_variant_read'::TEXT, 'media_variant_source_dimensions'::TEXT,
        'media_original_download'::TEXT, 'media_storage_dashboard'::TEXT, 'media_picker_list'::TEXT,
        'media_album_export_metadata'::TEXT, 'media_export_request'::TEXT, 'media_export_list'::TEXT,
        'media_register'::TEXT, 'photobook_create'::TEXT, 'photobook_read'::TEXT,
        'photobook_publish'::TEXT, 'photobook_edit'::TEXT, 'calendar_event_create'::TEXT,
        'calendar_event_read'::TEXT, 'calendar_event_respond'::TEXT, 'media_usage_read'::TEXT,
        'media_usage_write'::TEXT, 'diary_entry_create'::TEXT, 'diary_entry_read'::TEXT,
        'diary_entry_edit'::TEXT, 'diary_entry_publish'::TEXT])) OR (action = ANY (ARRAY[
        'places_read'::TEXT, 'places_write'::TEXT])) OR (action = ANY (ARRAY['trips_read'::TEXT,
        'trips_write'::TEXT, 'trip_documents_upload'::TEXT])) OR (action = ANY (ARRAY['bucket_read'::TEXT,
        'bucket_write'::TEXT])) OR (action = ANY (ARRAY['money_read'::TEXT, 'money_write'::TEXT]))
        OR (action = ANY (ARRAY['couple_interaction_read'::TEXT, 'couple_interaction_write'::TEXT]))
        OR (action = 'space_finalize'::TEXT) OR (action = ANY (ARRAY['profile_avatar'::TEXT,
        'profile_couple_links'::TEXT, 'home_dashboard'::TEXT, 'home_widgets'::TEXT]))
        OR (action = 'notifications_open'::TEXT) OR (action = ANY (ARRAY['storage_overview'::TEXT,
        'export_job_download'::TEXT, 'restore_jobs_approve'::TEXT]))
        OR (action = ANY (ARRAY['account_lifecycle_read'::TEXT, 'account_deactivate'::TEXT,
        'account_delete_request'::TEXT])))),
    CONSTRAINT pairing_request_policies_max_requests_check CHECK (((max_requests >= 1)
        AND (max_requests <= 10000))),
    CONSTRAINT pairing_request_policies_window_seconds_check CHECK (((window_seconds >= 1)
        AND (window_seconds <= 86400))),
    CONSTRAINT pairing_request_policies_pkey PRIMARY KEY (action)
);

CREATE TABLE app_internal.password_recovery_consumptions (
    token_digest TEXT NOT NULL,
    consumed_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT password_recovery_consumptions_token_digest_check CHECK ((token_digest ~
        '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT password_recovery_consumptions_pkey PRIMARY KEY (token_digest)
);

CREATE TABLE app_internal.photobook_canvas_element_recovery (
    delete_command_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    book_id UUID NOT NULL,
    page_id UUID NOT NULL,
    element_id UUID NOT NULL,
    element_payload JSONB NOT NULL,
    element_ordinal BIGINT NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE NOT NULL,
    CONSTRAINT photobook_canvas_element_recovery_element_ordinal_check CHECK ((element_ordinal > 0)),
    CONSTRAINT photobook_canvas_element_recovery_pkey PRIMARY KEY (delete_command_id)
);

CREATE TABLE app_internal.photobook_slot_changes (
    actor_id UUID NOT NULL,
    session_id UUID NOT NULL,
    command_id UUID NOT NULL,
    page_id UUID NOT NULL,
    element_id UUID NOT NULL,
    before_value JSONB NOT NULL,
    after_value JSONB NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE NOT NULL,
    CONSTRAINT photobook_slot_changes_pkey PRIMARY KEY (actor_id, command_id)
);

CREATE TABLE app_internal.photobook_template_recoveries (
    recovery_id UUID DEFAULT gen_random_uuid() NOT NULL,
    book_id UUID NOT NULL,
    page_id UUID NOT NULL,
    applied_by UUID NOT NULL,
    prior_content JSONB NOT NULL,
    prior_media_usage_links JSONB DEFAULT '[]'::JSONB NOT NULL,
    applied_page_version BIGINT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE DEFAULT (clock_timestamp() + '30 days'::INTERVAL) NOT NULL,
    restored_at TIMESTAMP WITH TIME ZONE,
    restored_by UUID,
    restored_page_version BIGINT,
    CONSTRAINT photobook_template_recoveries_applied_page_version_check CHECK ((applied_page_version
        > 0)),
    CONSTRAINT photobook_template_recoveries_check CHECK (((restored_at IS NULL) = (restored_by IS
        NULL))),
    CONSTRAINT photobook_template_recoveries_check1 CHECK (((restored_at IS NULL) = (
        restored_page_version IS NULL))),
    CONSTRAINT photobook_template_recoveries_pkey PRIMARY KEY (recovery_id)
);

CREATE TABLE app_internal.resource_role_policies (
    module TEXT NOT NULL,
    kind TEXT NOT NULL,
    role TEXT NOT NULL,
    CONSTRAINT resource_role_policies_kind_check CHECK ((kind ~ '^[a-z][a-z0-9_]{0,63}$'::TEXT)),
    CONSTRAINT resource_role_policies_module_check CHECK ((module ~ '^M0[1-9]$'::TEXT)),
    CONSTRAINT resource_role_policies_role_check CHECK ((role = ANY (ARRAY['viewer'::TEXT,
        'commenter'::TEXT, 'editor'::TEXT]))),
    CONSTRAINT resource_role_policies_pkey PRIMARY KEY (module, kind, role)
);

-- ============================================================================
-- 03. bucket_list
-- ============================================================================

CREATE TABLE bucket_list.achievements (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    owner_id UUID NOT NULL,
    goal_id UUID,
    wish_id UUID,
    title TEXT NOT NULL,
    note TEXT DEFAULT ''::TEXT NOT NULL,
    achieved_on DATE NOT NULL,
    goal_definition INTEGER,
    method TEXT,
    condition JSONB DEFAULT '{}'::JSONB NOT NULL,
    created_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT achievements_check CHECK ((NOT ((goal_id IS NOT NULL)
        AND (wish_id IS NOT NULL)))),
    CONSTRAINT achievements_title_check CHECK ((title ~ '[^[:space:]]'::TEXT)),
    CONSTRAINT achievements_pkey PRIMARY KEY (id)
);

CREATE TABLE bucket_list.calendar_links (
    goal_id UUID NOT NULL,
    milestone_id UUID,
    slot UUID GENERATED ALWAYS AS (COALESCE(milestone_id, goal_id)) STORED NOT NULL,
    event_id UUID NOT NULL,
    event_version BIGINT NOT NULL,
    pending BOOLEAN DEFAULT FALSE NOT NULL,
    CONSTRAINT calendar_links_pkey PRIMARY KEY (goal_id, slot),
    CONSTRAINT calendar_links_event_id_key UNIQUE (event_id)
);

CREATE TABLE bucket_list.contributor_scopes (
    grant_id UUID NOT NULL,
    CONSTRAINT contributor_scopes_pkey PRIMARY KEY (grant_id)
);

CREATE TABLE bucket_list.export_requests (
    job_id UUID NOT NULL,
    item_id UUID,
    scope TEXT NOT NULL,
    CONSTRAINT export_requests_scope_check CHECK ((scope = ANY (ARRAY['all'::TEXT, 'personal'::TEXT,
        'shared'::TEXT, 'item'::TEXT]))),
    CONSTRAINT export_requests_pkey PRIMARY KEY (job_id)
);

CREATE TABLE bucket_list.goal_confirmations (
    goal_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    definition INTEGER NOT NULL,
    confirmed_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT goal_confirmations_definition_check CHECK ((definition > 0)),
    CONSTRAINT goal_confirmations_pkey PRIMARY KEY (goal_id, actor_id, definition)
);

CREATE TABLE bucket_list.goal_sources (
    goal_id UUID NOT NULL,
    source_id UUID NOT NULL,
    CONSTRAINT goal_sources_pkey PRIMARY KEY (goal_id)
);

CREATE TABLE bucket_list.goal_wishes (
    goal_id UUID NOT NULL,
    wish_id UUID NOT NULL,
    CONSTRAINT goal_wishes_pkey PRIMARY KEY (goal_id, wish_id)
);

CREATE TABLE bucket_list.goals (
    id UUID NOT NULL,
    state TEXT DEFAULT 'draft'::TEXT NOT NULL,
    method TEXT NOT NULL,
    criteria TEXT DEFAULT ''::TEXT NOT NULL,
    definition INTEGER DEFAULT 1 NOT NULL,
    target NUMERIC,
    unit TEXT,
    current_value NUMERIC,
    deadline_date DATE,
    metric TEXT,
    from_date DATE,
    until_date DATE,
    participant TEXT DEFAULT 'visible'::TEXT NOT NULL,
    outcome_met BOOLEAN DEFAULT FALSE NOT NULL,
    confirmation_mode TEXT DEFAULT 'owner'::TEXT NOT NULL,
    completed_at TIMESTAMP WITH TIME ZONE,
    completed_definition INTEGER,
    completion_actor UUID,
    CONSTRAINT goals_check CHECK (((from_date IS NULL) OR (until_date IS NULL)
        OR (from_date <= until_date))),
    CONSTRAINT goals_confirmation_mode_check CHECK ((confirmation_mode = ANY (ARRAY['owner'::TEXT,
        'both'::TEXT]))),
    CONSTRAINT goals_current_value_check CHECK ((abs(current_value) <= ('9007199254740991'::BIGINT)::NUMERIC)),
    CONSTRAINT goals_definition_check CHECK ((definition > 0)),
    CONSTRAINT goals_method_check CHECK ((method = ANY (ARRAY['numeric'::TEXT, 'checklist'::TEXT,
        'outcome'::TEXT, 'linked'::TEXT]))),
    CONSTRAINT goals_metric_check CHECK ((metric = ANY (ARRAY['places'::TEXT, 'visits'::TEXT, 'trip'::TEXT]))),
    CONSTRAINT goals_participant_check CHECK ((participant = ANY (ARRAY['visible'::TEXT, 'owner'::TEXT]))),
    CONSTRAINT goals_state_check CHECK ((state = ANY (ARRAY['draft'::TEXT, 'active'::TEXT, 'paused'::TEXT,
        'cancelled'::TEXT, 'completed'::TEXT]))),
    CONSTRAINT goals_target_check CHECK (((target > (0)::NUMERIC) AND (target <= ('9007199254740991'::BIGINT)::NUMERIC))),
    CONSTRAINT goals_pkey PRIMARY KEY (id)
);

CREATE TABLE bucket_list.history (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    item_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    action TEXT NOT NULL,
    details JSONB DEFAULT '{}'::JSONB NOT NULL,
    recorded_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT history_pkey PRIMARY KEY (id)
);

CREATE TABLE bucket_list.items (
    id UUID NOT NULL,
    title TEXT NOT NULL,
    description TEXT DEFAULT ''::TEXT NOT NULL,
    category TEXT DEFAULT ''::TEXT NOT NULL,
    tags TEXT[] DEFAULT '{}'::TEXT[] NOT NULL,
    priority TEXT DEFAULT ''::TEXT NOT NULL,
    timeframe TEXT DEFAULT ''::TEXT NOT NULL,
    status TEXT,
    fulfilled_date DATE,
    fulfillment_note TEXT DEFAULT ''::TEXT NOT NULL,
    is_archived BOOLEAN DEFAULT FALSE NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT items_status_check CHECK ((status = ANY (ARRAY['wishlisted'::TEXT, 'considering'::TEXT,
        'planned'::TEXT, 'fulfilled'::TEXT, 'dropped'::TEXT]))),
    CONSTRAINT items_title_check CHECK ((title ~ '[^[:space:]]'::TEXT)),
    CONSTRAINT items_pkey PRIMARY KEY (id)
);

CREATE TABLE bucket_list.memberships (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    collection_id UUID NOT NULL,
    wish_id UUID NOT NULL,
    "position" BIGINT NOT NULL,
    CONSTRAINT memberships_pkey PRIMARY KEY (id),
    CONSTRAINT memberships_collection_id_position_key UNIQUE (collection_id, "position") DEFERRABLE
        INITIALLY DEFERRED,
    CONSTRAINT memberships_collection_id_wish_id_key UNIQUE (collection_id, wish_id)
);

CREATE TABLE bucket_list.milestones (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    goal_id UUID NOT NULL,
    title TEXT NOT NULL,
    criteria TEXT DEFAULT ''::TEXT NOT NULL,
    owner_id UUID,
    due_date DATE,
    status TEXT DEFAULT 'not_started'::TEXT NOT NULL,
    "position" BIGINT NOT NULL,
    completed_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT milestones_position_check CHECK (("position" > 0)),
    CONSTRAINT milestones_status_check CHECK ((status = ANY (ARRAY['not_started'::TEXT,
        'in_progress'::TEXT, 'completed'::TEXT, 'skipped'::TEXT, 'cancelled'::TEXT]))),
    CONSTRAINT milestones_title_check CHECK ((title ~ '[^[:space:]]'::TEXT)),
    CONSTRAINT milestones_pkey PRIMARY KEY (id),
    CONSTRAINT milestones_id_goal_id_key UNIQUE (id, goal_id)
);

CREATE TABLE bucket_list.pins (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    item_id UUID NOT NULL,
    evidence_for UUID,
    creator UUID NOT NULL,
    kind TEXT NOT NULL,
    source_id UUID,
    usage_id UUID,
    description TEXT NOT NULL,
    url TEXT,
    "position" BIGINT NOT NULL,
    cover BOOLEAN DEFAULT FALSE NOT NULL,
    revision BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT pins_check CHECK (((kind = ANY (ARRAY['note'::TEXT, 'url'::TEXT])) = (source_id IS
        NULL))),
    CONSTRAINT pins_check1 CHECK (((kind = 'media'::TEXT) = (usage_id IS NOT NULL))),
    CONSTRAINT pins_check2 CHECK (((kind = 'url'::TEXT) = (url IS NOT NULL))),
    CONSTRAINT pins_check3 CHECK (((kind <> 'note'::TEXT) OR (btrim(description) <> ''::TEXT))),
    CONSTRAINT pins_check4 CHECK (((NOT cover) OR ((kind = 'media'::TEXT)
        AND (evidence_for IS NULL)))),
    CONSTRAINT pins_description_check CHECK ((length(description) <= 1000)),
    CONSTRAINT pins_kind_check CHECK ((kind = ANY (ARRAY['media'::TEXT, 'diary'::TEXT, 'book'::TEXT,
        'surprise'::TEXT, 'capsule'::TEXT, 'place'::TEXT, 'visit'::TEXT, 'trip'::TEXT, 'note'::TEXT,
        'url'::TEXT]))),
    CONSTRAINT pins_url_check CHECK (((length(url) <= 2048) AND (url ~
        '^https?://[a-zA-Z0-9.-]+(:[0-9]+)?([/?#][^[:space:]]*)?$'::TEXT))),
    CONSTRAINT pins_pkey PRIMARY KEY (id)
);

CREATE TABLE bucket_list.task_assignees (
    task_id UUID NOT NULL,
    account_id UUID NOT NULL,
    CONSTRAINT task_assignees_pkey PRIMARY KEY (task_id, account_id)
);

CREATE TABLE bucket_list.tasks (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    goal_id UUID NOT NULL,
    milestone_id UUID,
    title TEXT NOT NULL,
    description TEXT DEFAULT ''::TEXT NOT NULL,
    notes TEXT DEFAULT ''::TEXT NOT NULL,
    status TEXT DEFAULT 'todo'::TEXT NOT NULL,
    out_of_scope BOOLEAN DEFAULT FALSE NOT NULL,
    due_date DATE,
    priority TEXT DEFAULT ''::TEXT NOT NULL,
    "position" BIGINT NOT NULL,
    completed_at TIMESTAMP WITH TIME ZONE,
    completed_by UUID,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT tasks_check CHECK (((NOT out_of_scope) OR (status = 'skipped'::TEXT))),
    CONSTRAINT tasks_position_check CHECK (("position" > 0)),
    CONSTRAINT tasks_status_check CHECK ((status = ANY (ARRAY['todo'::TEXT, 'in_progress'::TEXT,
        'done'::TEXT, 'skipped'::TEXT, 'cancelled'::TEXT]))),
    CONSTRAINT tasks_title_check CHECK ((title ~ '[^[:space:]]'::TEXT)),
    CONSTRAINT tasks_pkey PRIMARY KEY (id)
);

CREATE TABLE bucket_list.trash_contents (
    item_id UUID NOT NULL,
    visible_refs JSONB NOT NULL,
    CONSTRAINT trash_contents_pkey PRIMARY KEY (item_id)
);

-- ============================================================================
-- 04. budget_savings
-- ============================================================================

CREATE TABLE budget_savings.budgets (
    id UUID NOT NULL,
    title TEXT NOT NULL,
    scope TEXT NOT NULL,
    currency TEXT NOT NULL,
    limit_amount NUMERIC NOT NULL,
    period_start DATE NOT NULL,
    period_end DATE NOT NULL,
    timezone TEXT DEFAULT 'Asia/Ho_Chi_Minh'::TEXT NOT NULL,
    category_id UUID,
    trip_id UUID,
    space_id UUID,
    alert_thresholds INTEGER[] DEFAULT ARRAY[80, 100] NOT NULL,
    status TEXT DEFAULT 'active'::TEXT NOT NULL,
    closed_snapshot JSONB,
    closed_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT budgets_alert_thresholds_check CHECK (((cardinality(alert_thresholds) > 0)
        AND (0 < ALL (alert_thresholds)) AND (100 >= ALL (alert_thresholds)))),
    CONSTRAINT budgets_check CHECK ((period_end >= period_start)),
    CONSTRAINT budgets_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT budgets_limit_amount_check CHECK ((limit_amount > (0)::NUMERIC)),
    CONSTRAINT budgets_scope_check CHECK ((scope = ANY (ARRAY['monthly'::TEXT, 'category'::TEXT,
        'trip'::TEXT, 'custom'::TEXT]))),
    CONSTRAINT budgets_status_check CHECK ((status = ANY (ARRAY['active'::TEXT, 'closed'::TEXT,
        'archived'::TEXT]))),
    CONSTRAINT budgets_timezone_check CHECK (((length(btrim(timezone)) >= 1)
        AND (length(btrim(timezone)) <= 64))),
    CONSTRAINT budgets_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 160))),
    CONSTRAINT budgets_pkey PRIMARY KEY (id)
);

CREATE TABLE budget_savings.categories (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    owner_id UUID,
    label TEXT NOT NULL,
    parent_id UUID,
    is_builtin BOOLEAN DEFAULT FALSE NOT NULL,
    is_archived BOOLEAN DEFAULT FALSE NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT categories_check CHECK ((is_builtin = (owner_id IS NULL))),
    CONSTRAINT categories_label_check CHECK (((length(btrim(label)) >= 1)
        AND (length(btrim(label)) <= 80))),
    CONSTRAINT categories_pkey PRIMARY KEY (id)
);

CREATE TABLE budget_savings.change_context (
    change_id UUID NOT NULL,
    expense_id UUID NOT NULL,
    version BIGINT NOT NULL,
    grant_id UUID,
    net_before NUMERIC NOT NULL,
    paid_by UUID,
    CONSTRAINT change_context_pkey PRIMARY KEY (change_id)
);

CREATE TABLE budget_savings.expense_adjustments (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    expense_id UUID NOT NULL,
    requested_by UUID NOT NULL,
    delta_amount NUMERIC NOT NULL,
    currency TEXT NOT NULL,
    adjusted_on DATE NOT NULL,
    reason TEXT NOT NULL,
    before_snapshot JSONB NOT NULL,
    after_snapshot JSONB NOT NULL,
    allocations_delta JSONB NOT NULL,
    status TEXT DEFAULT 'pending'::TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    decided_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT expense_adjustments_check CHECK (((status = 'pending'::TEXT) = (decided_at IS NULL))),
    CONSTRAINT expense_adjustments_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT expense_adjustments_delta_amount_check CHECK ((delta_amount <> (0)::NUMERIC)),
    CONSTRAINT expense_adjustments_reason_check CHECK (((length(btrim(reason)) >= 1)
        AND (length(btrim(reason)) <= 500))),
    CONSTRAINT expense_adjustments_status_check CHECK ((status = ANY (ARRAY['pending'::TEXT,
        'confirmed'::TEXT, 'rejected'::TEXT, 'disputed'::TEXT]))),
    CONSTRAINT expense_adjustments_pkey PRIMARY KEY (id)
);

CREATE TABLE budget_savings.expense_allocations (
    expense_id UUID NOT NULL,
    account_id UUID NOT NULL,
    amount NUMERIC(18, 2) NOT NULL,
    CONSTRAINT expense_allocations_amount_check CHECK ((amount > (0)::NUMERIC)),
    CONSTRAINT expense_allocations_pkey PRIMARY KEY (expense_id, account_id)
);

CREATE TABLE budget_savings.expense_approvals (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    expense_id UUID NOT NULL,
    beneficiary_id UUID NOT NULL,
    expense_version BIGINT NOT NULL,
    decision TEXT DEFAULT 'pending'::TEXT NOT NULL,
    reason TEXT DEFAULT ''::TEXT NOT NULL,
    decided_at TIMESTAMP WITH TIME ZONE,
    grant_id UUID,
    CONSTRAINT expense_approvals_check CHECK (((decision = 'pending'::TEXT) = (decided_at IS NULL))),
    CONSTRAINT expense_approvals_decision_check CHECK ((decision = ANY (ARRAY['pending'::TEXT,
        'approved'::TEXT, 'rejected'::TEXT]))),
    CONSTRAINT expense_approvals_expense_version_check CHECK ((expense_version > 0)),
    CONSTRAINT expense_approvals_reason_check CHECK ((length(reason) <= 500)),
    CONSTRAINT expense_approvals_pkey PRIMARY KEY (id),
    CONSTRAINT expense_approvals_expense_id_beneficiary_id_expense_version_key UNIQUE (expense_id,
        beneficiary_id, expense_version)
);

CREATE TABLE budget_savings.expense_payments (
    expense_id UUID NOT NULL,
    payer_id UUID NOT NULL,
    amount NUMERIC(18, 2) NOT NULL,
    CONSTRAINT expense_payments_amount_check CHECK ((amount > (0)::NUMERIC)),
    CONSTRAINT expense_payments_pkey PRIMARY KEY (expense_id, payer_id)
);

CREATE TABLE budget_savings.expense_refunds (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    expense_id UUID NOT NULL,
    requested_by UUID NOT NULL,
    refunded_to UUID NOT NULL,
    amount NUMERIC NOT NULL,
    currency TEXT NOT NULL,
    refunded_on DATE NOT NULL,
    reason TEXT NOT NULL,
    allocations JSONB NOT NULL,
    status TEXT DEFAULT 'pending'::TEXT NOT NULL,
    expense_version BIGINT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    decided_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT expense_refunds_amount_check CHECK ((amount > (0)::NUMERIC)),
    CONSTRAINT expense_refunds_check CHECK (((status = 'pending'::TEXT) = (decided_at IS NULL))),
    CONSTRAINT expense_refunds_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT expense_refunds_expense_version_check CHECK ((expense_version > 0)),
    CONSTRAINT expense_refunds_reason_check CHECK (((length(btrim(reason)) >= 1)
        AND (length(btrim(reason)) <= 500))),
    CONSTRAINT expense_refunds_status_check CHECK ((status = ANY (ARRAY['pending'::TEXT, 'confirmed'::TEXT,
        'rejected'::TEXT, 'disputed'::TEXT]))),
    CONSTRAINT expense_refunds_pkey PRIMARY KEY (id)
);

CREATE TABLE budget_savings.expense_revisions (
    expense_id UUID NOT NULL,
    version BIGINT NOT NULL,
    actor_id UUID NOT NULL,
    command_id UUID NOT NULL,
    recorded_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    original JSONB NOT NULL,
    CONSTRAINT expense_revisions_pkey PRIMARY KEY (expense_id, version)
);

CREATE TABLE budget_savings.expense_sources (
    expense_id UUID NOT NULL,
    source_id UUID NOT NULL,
    source_kind TEXT NOT NULL,
    linked_by UUID NOT NULL,
    CONSTRAINT expense_sources_source_kind_check CHECK ((source_kind = ANY (ARRAY['visit'::TEXT,
        'place'::TEXT, 'trip'::TEXT, 'event'::TEXT, 'activity'::TEXT, 'booking'::TEXT]))),
    CONSTRAINT expense_sources_pkey PRIMARY KEY (expense_id, source_id)
);

CREATE TABLE budget_savings.expenses (
    id UUID NOT NULL,
    title TEXT NOT NULL,
    amount NUMERIC(18, 2) NOT NULL,
    currency TEXT NOT NULL,
    spent_on DATE NOT NULL,
    payer_id UUID NOT NULL,
    status TEXT NOT NULL,
    notes TEXT DEFAULT ''::TEXT NOT NULL,
    space_id UUID,
    category_id UUID,
    split_method TEXT DEFAULT 'equal'::TEXT NOT NULL,
    split_config JSONB DEFAULT '{}'::JSONB NOT NULL,
    receipt_media_id UUID,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    confirmed_at TIMESTAMP WITH TIME ZONE,
    confirmed_before_frozen BOOLEAN DEFAULT FALSE NOT NULL,
    CONSTRAINT expenses_amount_check CHECK ((amount > (0)::NUMERIC)),
    CONSTRAINT expenses_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT expenses_notes_check CHECK ((length(notes) <= 4000)),
    CONSTRAINT expenses_split_method_check CHECK ((split_method = ANY (ARRAY['equal'::TEXT, 'fixed'::TEXT,
        'percentage'::TEXT, 'weighted'::TEXT]))),
    CONSTRAINT expenses_status_check CHECK ((status = ANY (ARRAY['draft'::TEXT, 'pending'::TEXT,
        'confirmed'::TEXT, 'rejected'::TEXT, 'void'::TEXT]))),
    CONSTRAINT expenses_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 200))),
    CONSTRAINT expenses_pkey PRIMARY KEY (id)
);

CREATE TABLE budget_savings.export_permissions (
    grant_id UUID NOT NULL,
    revision UUID DEFAULT gen_random_uuid() NOT NULL,
    allowed BOOLEAN NOT NULL,
    CONSTRAINT export_permissions_pkey PRIMARY KEY (grant_id)
);

CREATE TABLE budget_savings.export_requests (
    job_id UUID NOT NULL,
    manifest JSONB NOT NULL,
    CONSTRAINT export_requests_pkey PRIMARY KEY (job_id)
);

CREATE TABLE budget_savings.fund_links (
    source_id UUID NOT NULL,
    fund_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    CONSTRAINT fund_links_pkey PRIMARY KEY (source_id)
);

CREATE TABLE budget_savings.funds (
    id UUID NOT NULL,
    space_id UUID,
    title TEXT NOT NULL,
    currency TEXT NOT NULL,
    opening NUMERIC NOT NULL,
    target NUMERIC NOT NULL,
    deadline DATE,
    state TEXT NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT funds_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT funds_opening_check CHECK ((opening >= (0)::NUMERIC)),
    CONSTRAINT funds_state_check CHECK ((state = ANY (ARRAY['draft'::TEXT, 'active'::TEXT, 'paused'::TEXT,
        'completed'::TEXT, 'cancelled'::TEXT, 'archived'::TEXT]))),
    CONSTRAINT funds_target_check CHECK ((target > (0)::NUMERIC)),
    CONSTRAINT funds_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 160))),
    CONSTRAINT funds_pkey PRIMARY KEY (id)
);

CREATE TABLE budget_savings.fx_snapshots (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    owner_id UUID NOT NULL,
    base_currency TEXT NOT NULL,
    quote_currency TEXT NOT NULL,
    rate NUMERIC NOT NULL,
    effective_date DATE NOT NULL,
    source_label TEXT NOT NULL,
    method TEXT DEFAULT 'manual'::TEXT NOT NULL,
    confirmed_by UUID NOT NULL,
    confirmed_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT fx_snapshots_base_currency_check CHECK ((base_currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT fx_snapshots_check CHECK ((base_currency <> quote_currency)),
    CONSTRAINT fx_snapshots_method_check CHECK (((length(btrim(method)) >= 1)
        AND (length(btrim(method)) <= 60))),
    CONSTRAINT fx_snapshots_quote_currency_check CHECK ((quote_currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT fx_snapshots_rate_check CHECK ((rate > (0)::NUMERIC)),
    CONSTRAINT fx_snapshots_source_label_check CHECK (((length(btrim(source_label)) >= 1)
        AND (length(btrim(source_label)) <= 120))),
    CONSTRAINT fx_snapshots_pkey PRIMARY KEY (id)
);

CREATE TABLE budget_savings.history (
    command_id UUID NOT NULL,
    resource_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    action TEXT NOT NULL,
    reason TEXT NOT NULL,
    before_value JSONB,
    after_value JSONB NOT NULL,
    recorded_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT history_pkey PRIMARY KEY (actor_id, command_id)
);

CREATE TABLE budget_savings.movements (
    id UUID NOT NULL,
    fund_id UUID NOT NULL,
    requested_by UUID NOT NULL,
    approver UUID NOT NULL,
    kind TEXT NOT NULL,
    amount NUMERIC NOT NULL,
    reason TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    decision TEXT DEFAULT 'pending'::TEXT NOT NULL,
    decided_at TIMESTAMP WITH TIME ZONE,
    grant_id UUID,
    expense_id UUID,
    reverses_movement_id UUID,
    CONSTRAINT movements_amount_check CHECK ((amount <> (0)::NUMERIC)),
    CONSTRAINT movements_check CHECK (((decision = 'pending'::TEXT) = (decided_at IS NULL))),
    CONSTRAINT movements_check1 CHECK (((kind = 'adjustment'::TEXT)
        OR ((amount < (0)::NUMERIC) = (kind = 'withdrawal'::TEXT)))),
    CONSTRAINT movements_decision_check CHECK ((decision = ANY (ARRAY['pending'::TEXT, 'confirmed'::TEXT,
        'rejected'::TEXT, 'cancelled'::TEXT]))),
    CONSTRAINT movements_kind_check CHECK ((kind = ANY (ARRAY['contribution'::TEXT, 'withdrawal'::TEXT,
        'adjustment'::TEXT, 'target'::TEXT]))),
    CONSTRAINT movements_pkey PRIMARY KEY (id)
);

CREATE TABLE budget_savings.obligation_approvals (
    kind TEXT NOT NULL,
    target_id UUID NOT NULL,
    account_id UUID NOT NULL,
    decision TEXT DEFAULT 'pending'::TEXT NOT NULL,
    reason TEXT DEFAULT ''::TEXT NOT NULL,
    decided_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT obligation_approvals_decision_check CHECK ((decision = ANY (ARRAY['pending'::TEXT,
        'approved'::TEXT, 'rejected'::TEXT, 'disputed'::TEXT]))),
    CONSTRAINT obligation_approvals_kind_check CHECK ((kind = ANY (ARRAY['refund'::TEXT,
        'adjustment'::TEXT]))),
    CONSTRAINT obligation_approvals_reason_check CHECK ((length(reason) <= 500)),
    CONSTRAINT obligation_approvals_pkey PRIMARY KEY (kind, target_id, account_id)
);

CREATE TABLE budget_savings.recurring_candidates (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    rule_id UUID NOT NULL,
    period_key TEXT NOT NULL,
    due_date DATE NOT NULL,
    amount NUMERIC NOT NULL,
    currency TEXT NOT NULL,
    status TEXT DEFAULT 'pending'::TEXT NOT NULL,
    expense_id UUID,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    template JSONB NOT NULL,
    CONSTRAINT recurring_candidates_amount_check CHECK ((amount > (0)::NUMERIC)),
    CONSTRAINT recurring_candidates_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT recurring_candidates_status_check CHECK ((status = ANY (ARRAY['pending'::TEXT,
        'confirmed'::TEXT, 'skipped'::TEXT]))),
    CONSTRAINT recurring_candidates_pkey PRIMARY KEY (id),
    CONSTRAINT recurring_candidates_rule_id_period_key_key UNIQUE (rule_id, period_key)
);

CREATE TABLE budget_savings.recurring_rules (
    id UUID NOT NULL,
    title TEXT NOT NULL,
    amount NUMERIC NOT NULL,
    currency TEXT NOT NULL,
    category_id UUID,
    cadence TEXT NOT NULL,
    interval_count INTEGER DEFAULT 1 NOT NULL,
    anchor_date DATE NOT NULL,
    day_of_month INTEGER,
    timezone TEXT DEFAULT 'Asia/Ho_Chi_Minh'::TEXT NOT NULL,
    template JSONB NOT NULL,
    split_method TEXT DEFAULT 'equal'::TEXT NOT NULL,
    status TEXT DEFAULT 'active'::TEXT NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT recurring_rules_amount_check CHECK ((amount > (0)::NUMERIC)),
    CONSTRAINT recurring_rules_cadence_check CHECK ((cadence = ANY (ARRAY['daily'::TEXT, 'weekly'::TEXT,
        'monthly'::TEXT, 'yearly'::TEXT]))),
    CONSTRAINT recurring_rules_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT recurring_rules_day_of_month_check CHECK (((day_of_month IS NULL)
        OR ((day_of_month >= 1) AND (day_of_month <= 31)))),
    CONSTRAINT recurring_rules_interval_count_check CHECK (((interval_count >= 1)
        AND (interval_count <= 365))),
    CONSTRAINT recurring_rules_split_method_check CHECK ((split_method = ANY (ARRAY['equal'::TEXT,
        'fixed'::TEXT, 'percentage'::TEXT, 'weighted'::TEXT]))),
    CONSTRAINT recurring_rules_status_check CHECK ((status = ANY (ARRAY['active'::TEXT, 'paused'::TEXT,
        'ended'::TEXT]))),
    CONSTRAINT recurring_rules_timezone_check CHECK (((length(btrim(timezone)) >= 1)
        AND (length(btrim(timezone)) <= 64))),
    CONSTRAINT recurring_rules_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 160))),
    CONSTRAINT recurring_rules_pkey PRIMARY KEY (id)
);

CREATE TABLE budget_savings.settlements (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    sender_id UUID NOT NULL,
    receiver_id UUID NOT NULL,
    amount NUMERIC NOT NULL,
    currency TEXT NOT NULL,
    settled_on DATE NOT NULL,
    method TEXT DEFAULT 'transfer'::TEXT NOT NULL,
    note TEXT DEFAULT ''::TEXT NOT NULL,
    expense_id UUID,
    space_id UUID,
    status TEXT DEFAULT 'pending'::TEXT NOT NULL,
    reverses_settlement_id UUID,
    correction_reason TEXT DEFAULT ''::TEXT NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    decided_at TIMESTAMP WITH TIME ZONE,
    decided_by UUID,
    received_amount NUMERIC,
    received_currency TEXT,
    fx_rate NUMERIC,
    fx_fee NUMERIC,
    fx_remainder NUMERIC,
    fx_source TEXT,
    fx_effective_date DATE,
    CONSTRAINT settlements_amount_check CHECK ((amount > (0)::NUMERIC)),
    CONSTRAINT settlements_check CHECK ((sender_id <> receiver_id)),
    CONSTRAINT settlements_check1 CHECK (((status = 'pending'::TEXT) = (decided_at IS NULL))),
    CONSTRAINT settlements_correction_reason_check CHECK ((length(correction_reason) <= 500)),
    CONSTRAINT settlements_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT settlements_fx_fee_check CHECK (((fx_fee IS NULL) OR (fx_fee >= (0)::NUMERIC))),
    CONSTRAINT settlements_fx_rate_check CHECK (((fx_rate IS NULL)
        OR (fx_rate > (0)::NUMERIC))),
    CONSTRAINT settlements_method_check CHECK (((length(btrim(method)) >= 1)
        AND (length(btrim(method)) <= 60))),
    CONSTRAINT settlements_note_check CHECK ((length(note) <= 1000)),
    CONSTRAINT settlements_received_amount_check CHECK (((received_amount IS NULL)
        OR (received_amount > (0)::NUMERIC))),
    CONSTRAINT settlements_received_currency_check CHECK (((received_currency IS NULL)
        OR (received_currency ~ '^[A-Z]{3}$'::TEXT))),
    CONSTRAINT settlements_status_check CHECK ((status = ANY (ARRAY['pending'::TEXT, 'confirmed'::TEXT,
        'rejected'::TEXT, 'disputed'::TEXT, 'cancelled'::TEXT, 'reversed'::TEXT]))),
    CONSTRAINT settlements_version_check CHECK ((version > 0)),
    CONSTRAINT settlements_pkey PRIMARY KEY (id)
);

CREATE TABLE budget_savings.spaces (
    id UUID NOT NULL,
    title TEXT NOT NULL,
    kind TEXT DEFAULT 'private'::TEXT NOT NULL,
    default_currency TEXT DEFAULT 'VND'::TEXT NOT NULL,
    state TEXT DEFAULT 'active'::TEXT NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT spaces_default_currency_check CHECK ((default_currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT spaces_kind_check CHECK ((kind = ANY (ARRAY['private'::TEXT, 'shared'::TEXT]))),
    CONSTRAINT spaces_state_check CHECK ((state = ANY (ARRAY['active'::TEXT, 'archived'::TEXT]))),
    CONSTRAINT spaces_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 160))),
    CONSTRAINT spaces_pkey PRIMARY KEY (id)
);

-- ============================================================================
-- 05. couple_calendar
-- ============================================================================

CREATE TABLE couple_calendar.anniversaries (
    id UUID NOT NULL,
    owner_id UUID NOT NULL,
    name TEXT NOT NULL,
    anniversary_type TEXT NOT NULL,
    original_date DATE NOT NULL,
    reference_timezone TEXT NOT NULL,
    yearly BOOLEAN DEFAULT TRUE NOT NULL,
    feb_29_policy TEXT DEFAULT 'feb_28'::TEXT NOT NULL,
    counter_mode TEXT DEFAULT 'elapsed'::TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT anniversaries_anniversary_type_check CHECK (((length(btrim(anniversary_type)) >= 1)
        AND (length(btrim(anniversary_type)) <= 60))),
    CONSTRAINT anniversaries_check CHECK ((updated_at >= created_at)),
    CONSTRAINT anniversaries_counter_mode_check CHECK ((counter_mode = ANY (ARRAY['elapsed'::TEXT,
        'ordinal'::TEXT]))),
    CONSTRAINT anniversaries_feb_29_policy_check CHECK ((feb_29_policy = ANY (ARRAY['feb_28'::TEXT,
        'mar_1'::TEXT]))),
    CONSTRAINT anniversaries_name_check CHECK (((length(btrim(name)) >= 1)
        AND (length(btrim(name)) <= 120))),
    CONSTRAINT anniversaries_version_check CHECK ((version > 0)),
    CONSTRAINT anniversaries_pkey PRIMARY KEY (id)
);

CREATE TABLE couple_calendar.anniversary_reminders (
    anniversary_id UUID NOT NULL,
    recipient_id UUID NOT NULL,
    grant_id UUID,
    days_before INTEGER[] NOT NULL,
    revision BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT anniversary_reminders_days_before_check CHECK (((days_before <@ ARRAY[0, 1, 7])
        AND (cardinality(days_before) <= 3))),
    CONSTRAINT anniversary_reminders_pkey PRIMARY KEY (recipient_id, anniversary_id)
);

CREATE TABLE couple_calendar.busy_windows (
    event_id UUID NOT NULL,
    original_day DATE NOT NULL,
    space_id UUID NOT NULL,
    space_version BIGINT NOT NULL,
    event_version BIGINT NOT NULL,
    series_version BIGINT,
    starts_at TIMESTAMP WITH TIME ZONE NOT NULL,
    ends_at TIMESTAMP WITH TIME ZONE NOT NULL,
    CONSTRAINT busy_windows_check CHECK ((ends_at > starts_at)),
    CONSTRAINT busy_windows_pkey PRIMARY KEY (event_id, original_day)
);

CREATE TABLE couple_calendar.event_attendance (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    event_id UUID NOT NULL,
    participant_id UUID NOT NULL,
    invited_by_account_id UUID NOT NULL,
    grant_id UUID,
    invited_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    response TEXT DEFAULT 'no_response'::TEXT NOT NULL,
    responded_at TIMESTAMP WITH TIME ZONE,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT event_attendance_check CHECK ((((response = 'no_response'::TEXT)
        AND (responded_at IS NULL)) OR ((response <> 'no_response'::TEXT)
        AND (responded_at IS NOT NULL)))),
    CONSTRAINT event_attendance_response_check CHECK ((response = ANY (ARRAY['going'::TEXT, 'maybe'::TEXT,
        'not_going'::TEXT, 'no_response'::TEXT]))),
    CONSTRAINT event_attendance_version_check CHECK ((version > 0)),
    CONSTRAINT event_attendance_pkey PRIMARY KEY (event_id, participant_id),
    CONSTRAINT event_attendance_id_key UNIQUE (id)
);

CREATE TABLE couple_calendar.event_occurrence_edits (
    series_event_id UUID NOT NULL,
    command_id UUID NOT NULL,
    scope TEXT NOT NULL,
    original_date DATE NOT NULL,
    changes JSONB NOT NULL,
    created_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT event_occurrence_edits_changes_check CHECK (((jsonb_typeof(changes) = 'object'::TEXT)
        AND (changes <> '{}'::JSONB))),
    CONSTRAINT event_occurrence_edits_scope_check CHECK ((scope = ANY (ARRAY['this_occurrence'::TEXT,
        'this_and_following'::TEXT, 'entire_series'::TEXT]))),
    CONSTRAINT event_occurrence_edits_pkey PRIMARY KEY (series_event_id, command_id)
);

CREATE TABLE couple_calendar.event_occurrence_exceptions (
    series_event_id UUID NOT NULL,
    original_date DATE NOT NULL,
    override_start_date DATE,
    is_cancelled BOOLEAN DEFAULT FALSE NOT NULL,
    created_by UUID NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT event_occurrence_exceptions_check CHECK (((NOT is_cancelled)
        OR (override_start_date IS NULL))),
    CONSTRAINT event_occurrence_exceptions_version_check CHECK ((version > 0)),
    CONSTRAINT event_occurrence_exceptions_pkey PRIMARY KEY (series_event_id, original_date)
);

CREATE TABLE couple_calendar.event_recurrence_commands (
    actor_id UUID NOT NULL,
    command_id UUID NOT NULL,
    request_hash TEXT NOT NULL,
    event_id UUID NOT NULL,
    location_hash BYTEA,
    CONSTRAINT event_recurrence_commands_request_hash_check CHECK ((request_hash ~ '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT event_recurrence_commands_pkey PRIMARY KEY (actor_id, command_id)
);

CREATE TABLE couple_calendar.event_reminder_configs (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    event_id UUID NOT NULL,
    recipient_id UUID NOT NULL,
    grant_id UUID,
    occurrence_date DATE NOT NULL,
    starts_at TIMESTAMP WITH TIME ZONE NOT NULL,
    ends_at TIMESTAMP WITH TIME ZONE NOT NULL,
    offset_minutes INTEGER NOT NULL,
    enabled BOOLEAN NOT NULL,
    state TEXT NOT NULL,
    processed_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT event_reminder_configs_check CHECK ((ends_at > starts_at)),
    CONSTRAINT event_reminder_configs_check1 CHECK (((processed_at IS NOT NULL) = (state =
        'processed'::TEXT))),
    CONSTRAINT event_reminder_configs_offset_minutes_check CHECK (((offset_minutes >= 0)
        AND (offset_minutes <= 525600))),
    CONSTRAINT event_reminder_configs_state_check CHECK ((state = ANY (ARRAY['scheduled'::TEXT,
        'deferred'::TEXT, 'processed'::TEXT, 'cancelled'::TEXT, 'skipped'::TEXT]))),
    CONSTRAINT event_reminder_configs_pkey PRIMARY KEY (id),
    CONSTRAINT event_reminder_configs_event_id_recipient_id_occurrence_dat_key UNIQUE (event_id,
        recipient_id, occurrence_date, offset_minutes)
);

CREATE TABLE couple_calendar.event_revisions (
    event_id UUID NOT NULL,
    revision BIGINT NOT NULL,
    actor_id UUID NOT NULL,
    action TEXT NOT NULL,
    snapshot JSONB NOT NULL,
    occurred_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT event_revisions_action_check CHECK ((action = ANY (ARRAY['created'::TEXT, 'updated'::TEXT,
        'cancelled'::TEXT, 'trashed'::TEXT, 'restored'::TEXT]))),
    CONSTRAINT event_revisions_pkey PRIMARY KEY (event_id, revision)
);

CREATE TABLE couple_calendar.event_series (
    event_id UUID NOT NULL,
    recurrence_rule JSONB NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT event_series_check CHECK ((updated_at >= created_at)),
    CONSTRAINT event_series_recurrence_rule_check CHECK ((jsonb_typeof(recurrence_rule) = 'object'::TEXT)),
    CONSTRAINT event_series_recurrence_rule_check1 CHECK (((recurrence_rule ->> 'frequency'::TEXT) =
        ANY (ARRAY['daily'::TEXT, 'weekly'::TEXT, 'monthly'::TEXT, 'yearly'::TEXT, 'custom'::TEXT]))),
    CONSTRAINT event_series_recurrence_rule_check2 CHECK (((recurrence_rule ->> 'interval'::TEXT) ~
        '^[1-9][0-9]?$'::TEXT)),
    CONSTRAINT event_series_recurrence_rule_check3 CHECK ((NOT ((recurrence_rule ? 'count'::TEXT)
        AND (recurrence_rule ? 'endDate'::TEXT)))),
    CONSTRAINT event_series_version_check CHECK ((version > 0)),
    CONSTRAINT event_series_pkey PRIMARY KEY (event_id)
);

CREATE TABLE couple_calendar.event_source_links (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    event_id UUID NOT NULL,
    source_resource_id UUID NOT NULL,
    source_module TEXT NOT NULL,
    purpose TEXT NOT NULL,
    scope TEXT NOT NULL,
    occurrence_key DATE,
    state TEXT DEFAULT 'linked'::TEXT NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    created_by UUID NOT NULL,
    updated_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    pending_schedule JSONB,
    proposed_source_version BIGINT,
    confirmed_event_version BIGINT,
    confirmed_source_version BIGINT,
    CONSTRAINT event_source_links_check CHECK (((scope = 'occurrence'::TEXT) = (occurrence_key IS
        NOT NULL))),
    CONSTRAINT event_source_links_purpose_check CHECK ((purpose = 'calendar'::TEXT)),
    CONSTRAINT event_source_links_scope_check CHECK ((scope = ANY (ARRAY['event'::TEXT, 'series'::TEXT,
        'occurrence'::TEXT]))),
    CONSTRAINT event_source_links_source_module_check CHECK ((source_module = ANY (ARRAY['M01'::TEXT,
        'M03'::TEXT, 'M04'::TEXT]))),
    CONSTRAINT event_source_links_state_check CHECK ((state = ANY (ARRAY['linked'::TEXT,
        'pending_sync'::TEXT, 'conflict'::TEXT, 'unavailable'::TEXT, 'unlinked'::TEXT]))),
    CONSTRAINT event_source_links_version_check CHECK ((version > 0)),
    CONSTRAINT pending_calendar_time_shape CHECK (((pending_schedule IS NULL)
        OR ((source_module = ANY (ARRAY['M03'::TEXT, 'M04'::TEXT]))
        AND (scope = 'event'::TEXT) AND (state = 'conflict'::TEXT)
        AND (proposed_source_version IS NOT NULL) AND (jsonb_typeof(pending_schedule) = 'array'::TEXT)
        AND (jsonb_array_length(pending_schedule) = 10)))),
    CONSTRAINT event_source_links_pkey PRIMARY KEY (id)
);

CREATE TABLE couple_calendar.event_trash_recoveries (
    trash_item_id UUID NOT NULL,
    event_id UUID NOT NULL,
    reminder_ids UUID[] DEFAULT '{}'::UUID[] NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT event_trash_recoveries_pkey PRIMARY KEY (trash_item_id)
);

CREATE TABLE couple_calendar.events (
    id UUID NOT NULL,
    owner_id UUID NOT NULL,
    title TEXT NOT NULL,
    category TEXT NOT NULL,
    description TEXT,
    status TEXT DEFAULT 'tentative'::TEXT NOT NULL,
    is_all_day BOOLEAN NOT NULL,
    start_date DATE NOT NULL,
    end_date DATE,
    time_zone TEXT,
    start_local TIMESTAMP WITHOUT TIME ZONE,
    start_at TIMESTAMP WITH TIME ZONE,
    start_offset_minutes SMALLINT,
    end_local TIMESTAMP WITHOUT TIME ZONE,
    end_at TIMESTAMP WITH TIME ZONE,
    end_offset_minutes SMALLINT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    location TEXT,
    CONSTRAINT events_category_check CHECK ((category = ANY (ARRAY['couple_date'::TEXT,
        'anniversary'::TEXT, 'birthday'::TEXT, 'trip'::TEXT, 'personal'::TEXT, 'appointment'::TEXT,
        'custom'::TEXT]))),
    CONSTRAINT events_check CHECK ((updated_at >= created_at)),
    CONSTRAINT events_check1 CHECK (((end_date IS NULL) OR (end_date >= start_date))),
    CONSTRAINT events_check2 CHECK (((is_all_day AND (time_zone IS NULL)
        AND (start_local IS NULL) AND (start_at IS NULL) AND (start_offset_minutes IS NULL)
        AND (end_local IS NULL) AND (end_at IS NULL) AND (end_offset_minutes IS NULL))
        OR ((NOT is_all_day) AND (end_date IS NULL) AND (time_zone IS NOT NULL)
        AND (start_local IS NOT NULL) AND (start_at IS NOT NULL) AND ((start_offset_minutes >=
        '-840'::INTEGER) AND (start_offset_minutes <= 840)) AND (start_date = (start_local)::DATE)
        AND (start_at = ((start_local AT TIME ZONE 'UTC'::TEXT) - make_interval(mins => (
        start_offset_minutes)::INTEGER))) AND (((end_local IS NULL)
        AND (end_at IS NULL) AND (end_offset_minutes IS NULL)) OR ((end_local IS NOT NULL)
        AND (end_at IS NOT NULL) AND ((end_offset_minutes >= '-840'::INTEGER)
        AND (end_offset_minutes <= 840)) AND (end_at = ((end_local AT TIME ZONE 'UTC'::TEXT) -
        make_interval(mins => (end_offset_minutes)::INTEGER))) AND (end_at > start_at)))))),
    CONSTRAINT events_location_check CHECK (((length(location) >= 1)
        AND (length(location) <= 300))),
    CONSTRAINT events_status_check CHECK ((status = ANY (ARRAY['tentative'::TEXT, 'confirmed'::TEXT,
        'completed'::TEXT, 'cancelled'::TEXT]))),
    CONSTRAINT events_title_check CHECK ((length(btrim(title)) > 0)),
    CONSTRAINT events_version_check CHECK ((version > 0)),
    CONSTRAINT events_pkey PRIMARY KEY (id)
);

CREATE TABLE couple_calendar.occurrence_history (
    actor_id UUID NOT NULL,
    command_id UUID NOT NULL,
    scope TEXT NOT NULL,
    original_date DATE NOT NULL,
    cancelled BOOLEAN NOT NULL,
    CONSTRAINT occurrence_history_scope_check CHECK ((scope = ANY (ARRAY['this_occurrence'::TEXT,
        'this_and_following'::TEXT, 'entire_series'::TEXT]))),
    CONSTRAINT occurrence_history_pkey PRIMARY KEY (actor_id, command_id)
);

CREATE TABLE couple_calendar.personal_settings (
    account_id UUID NOT NULL,
    week_start TEXT DEFAULT 'monday'::TEXT NOT NULL,
    default_view TEXT DEFAULT 'month'::TEXT NOT NULL,
    show_personal BOOLEAN DEFAULT TRUE NOT NULL,
    show_shared BOOLEAN DEFAULT TRUE NOT NULL,
    show_counter BOOLEAN DEFAULT TRUE NOT NULL,
    default_reminder_offsets INTEGER[] DEFAULT '{}'::INTEGER[] NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT personal_settings_default_reminder_offsets_check CHECK (((cardinality(
        default_reminder_offsets) <= 4) AND (default_reminder_offsets <@ ARRAY[0, 10, 30, 60, 1440]))),
    CONSTRAINT personal_settings_default_view_check CHECK ((default_view = ANY (ARRAY['month'::TEXT,
        'week'::TEXT, 'day'::TEXT, 'agenda'::TEXT]))),
    CONSTRAINT personal_settings_version_check CHECK ((version > 0)),
    CONSTRAINT personal_settings_week_start_check CHECK ((week_start = ANY (ARRAY['monday'::TEXT,
        'sunday'::TEXT]))),
    CONSTRAINT personal_settings_pkey PRIMARY KEY (account_id)
);

-- ============================================================================
-- 06. couple_interaction
-- ============================================================================

CREATE TABLE couple_interaction.activity_events (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    source_module TEXT NOT NULL,
    target_type TEXT NOT NULL,
    target_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    event_type TEXT NOT NULL,
    comment_id UUID,
    reaction_id UUID,
    reaction_type TEXT,
    occurred_at TIMESTAMP WITH TIME ZONE DEFAULT app_internal.m09_now() NOT NULL,
    CONSTRAINT activity_events_event_type_check CHECK ((event_type = ANY (ARRAY['comment.created'::TEXT,
        'reply.created'::TEXT, 'comment.edited'::TEXT, 'comment.deleted'::TEXT, 'comment.restored'::TEXT,
        'reaction.set'::TEXT, 'reaction.removed'::TEXT]))),
    CONSTRAINT activity_events_source_module_check CHECK ((source_module ~ '^M0[1-8]$'::TEXT)),
    CONSTRAINT activity_events_target_type_check CHECK ((target_type ~ '^[a-z][a-z0-9_]{0,63}$'::TEXT)),
    CONSTRAINT activity_events_pkey PRIMARY KEY (id)
);

CREATE TABLE couple_interaction.audit_events (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    actor_id UUID NOT NULL,
    command_id UUID,
    source_module TEXT NOT NULL,
    target_type TEXT NOT NULL,
    target_id UUID NOT NULL,
    entity_id UUID,
    action TEXT NOT NULL,
    previous_version BIGINT,
    current_version BIGINT,
    permission_snapshot JSONB DEFAULT '{}'::JSONB NOT NULL,
    result TEXT NOT NULL,
    occurred_at TIMESTAMP WITH TIME ZONE DEFAULT app_internal.m09_now() NOT NULL,
    CONSTRAINT audit_events_source_module_check CHECK ((source_module ~ '^M0[1-8]$'::TEXT)),
    CONSTRAINT audit_events_target_type_check CHECK ((target_type ~ '^[a-z][a-z0-9_]{0,63}$'::TEXT)),
    CONSTRAINT audit_events_pkey PRIMARY KEY (id)
);

CREATE TABLE couple_interaction.backup_snapshots (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    owner_id UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT app_internal.m09_now() NOT NULL,
    manifest JSONB DEFAULT '{}'::JSONB NOT NULL,
    content_hash TEXT NOT NULL,
    CONSTRAINT backup_snapshots_pkey PRIMARY KEY (id)
);

CREATE TABLE couple_interaction.comment_mentions (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    comment_id UUID NOT NULL,
    comment_version BIGINT NOT NULL,
    mentioned_account_id UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT app_internal.m09_now() NOT NULL,
    notified_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT comment_mentions_comment_version_check CHECK ((comment_version > 0)),
    CONSTRAINT comment_mentions_pkey PRIMARY KEY (id),
    CONSTRAINT comment_mentions_comment_id_mentioned_account_id_key UNIQUE (comment_id,
        mentioned_account_id)
);

CREATE TABLE couple_interaction.comment_revisions (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    comment_id UUID NOT NULL,
    revision BIGINT NOT NULL,
    author_id UUID NOT NULL,
    body TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT app_internal.m09_now() NOT NULL,
    CONSTRAINT comment_revisions_body_check CHECK ((length(body) <= 10000)),
    CONSTRAINT comment_revisions_revision_check CHECK ((revision > 0)),
    CONSTRAINT comment_revisions_pkey PRIMARY KEY (id),
    CONSTRAINT comment_revisions_comment_id_revision_key UNIQUE (comment_id, revision)
);

CREATE TABLE couple_interaction.comments
(
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    source_module TEXT NOT NULL,
    target_type TEXT NOT NULL,
    target_id UUID NOT NULL,
    root_id UUID NOT NULL,
    reply_to_comment_id UUID,
    author_id UUID NOT NULL,
    body TEXT NOT NULL,
    state TEXT DEFAULT 'active'::TEXT NOT NULL,
    is_edited BOOLEAN DEFAULT FALSE NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT app_internal.m09_now() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT app_internal.m09_now() NOT NULL,
    deleted_at TIMESTAMP WITH TIME ZONE,
    deleted_by UUID,
    trash_item_id UUID,
    CONSTRAINT comments_body_check CHECK ((length(body) <= 10000)),
    CONSTRAINT comments_check CHECK (((state <> 'active'::TEXT) OR (length(btrim(body)) > 0))),
    CONSTRAINT comments_check1 CHECK (((state <> 'purged'::TEXT) OR (body = ''::TEXT))),
    CONSTRAINT comments_check2 CHECK ((((root_id = id) AND (reply_to_comment_id IS NULL))
        OR ((root_id <> id) AND (reply_to_comment_id IS NOT NULL)))),
    CONSTRAINT comments_source_module_check CHECK ((source_module ~ '^M0[1-8]$'::TEXT)),
    CONSTRAINT comments_state_check CHECK ((state = ANY (ARRAY['active'::TEXT, 'deleted'::TEXT,
        'purged'::TEXT]))),
    CONSTRAINT comments_target_type_check CHECK ((target_type ~ '^[a-z][a-z0-9_]{0,63}$'::TEXT)),
    CONSTRAINT comments_version_check CHECK ((version > 0)),
    CONSTRAINT comments_pkey PRIMARY KEY (id)
);

CREATE TABLE couple_interaction.export_requests (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    owner_id UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT app_internal.m09_now() NOT NULL,
    state TEXT DEFAULT 'ready'::TEXT NOT NULL,
    manifest JSONB DEFAULT '{}'::JSONB NOT NULL,
    content_hash TEXT NOT NULL,
    CONSTRAINT export_requests_state_check CHECK ((state = ANY (ARRAY['ready'::TEXT, 'revoked'::TEXT,
        'expired'::TEXT]))),
    CONSTRAINT export_requests_pkey PRIMARY KEY (id)
);

CREATE TABLE couple_interaction.notification_refs (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    event_id UUID NOT NULL,
    notification_id UUID NOT NULL,
    recipient_id UUID NOT NULL,
    source_module TEXT NOT NULL,
    target_type TEXT NOT NULL,
    target_id UUID NOT NULL,
    comment_id UUID,
    actor_id UUID NOT NULL,
    reaction_type TEXT,
    category TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT app_internal.m09_now() NOT NULL,
    CONSTRAINT notification_refs_category_check CHECK ((category = ANY (ARRAY['m09_comment'::TEXT,
        'm09_reply'::TEXT, 'm09_mention'::TEXT, 'm09_reaction'::TEXT]))),
    CONSTRAINT notification_refs_source_module_check CHECK ((source_module ~ '^M0[1-8]$'::TEXT)),
    CONSTRAINT notification_refs_target_type_check CHECK ((target_type ~ '^[a-z][a-z0-9_]{0,63}$'::TEXT)),
    CONSTRAINT notification_refs_pkey PRIMARY KEY (id),
    CONSTRAINT notification_refs_notification_id_key UNIQUE (notification_id)
);

CREATE TABLE couple_interaction.reaction_types (
    id TEXT NOT NULL,
    label TEXT NOT NULL,
    symbol TEXT NOT NULL,
    sort_order SMALLINT NOT NULL,
    CONSTRAINT reaction_types_id_check CHECK ((id = ANY (ARRAY['love'::TEXT, 'adore'::TEXT, 'haha'::TEXT,
        'touched'::TEXT, 'celebrate'::TEXT, 'special'::TEXT]))),
    CONSTRAINT reaction_types_sort_order_check CHECK (((sort_order >= 1)
        AND (sort_order <= 6))),
    CONSTRAINT reaction_types_pkey PRIMARY KEY (id),
    CONSTRAINT reaction_types_sort_order_key UNIQUE (sort_order)
);

CREATE TABLE couple_interaction.reactions (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    source_module TEXT NOT NULL,
    target_type TEXT NOT NULL,
    target_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    reaction_type TEXT NOT NULL,
    is_active BOOLEAN DEFAULT TRUE NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT app_internal.m09_now() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT app_internal.m09_now() NOT NULL,
    deactivated_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT reactions_check CHECK ((is_active OR (deactivated_at IS NOT NULL))),
    CONSTRAINT reactions_source_module_check CHECK ((source_module ~ '^M0[1-8]$'::TEXT)),
    CONSTRAINT reactions_target_type_check CHECK ((target_type ~ '^[a-z][a-z0-9_]{0,63}$'::TEXT)),
    CONSTRAINT reactions_version_check CHECK ((version > 0)),
    CONSTRAINT reactions_pkey PRIMARY KEY (id)
);

CREATE TABLE couple_interaction.source_capabilities (
    source_module TEXT NOT NULL,
    target_type TEXT NOT NULL,
    target_id UUID NOT NULL,
    grantee_id UUID NOT NULL,
    can_react BOOLEAN DEFAULT FALSE NOT NULL,
    can_comment BOOLEAN DEFAULT FALSE NOT NULL,
    granted_by UUID NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT app_internal.m09_now() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT source_capabilities_source_module_check CHECK ((source_module ~ '^M0[1-8]$'::TEXT)),
    CONSTRAINT source_capabilities_target_type_check CHECK ((target_type ~ '^[a-z][a-z0-9_]{0,63}$'::TEXT)),
    CONSTRAINT source_capabilities_version_check CHECK ((version > 0)),
    CONSTRAINT source_capabilities_pkey PRIMARY KEY (source_module, target_type, target_id,
        grantee_id)
);

CREATE TABLE couple_interaction.target_settings (
    source_module TEXT NOT NULL,
    target_type TEXT NOT NULL,
    target_id UUID NOT NULL,
    mode TEXT NOT NULL,
    updated_by UUID NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT app_internal.m09_now() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT target_settings_mode_check CHECK ((mode = ANY (ARRAY['both'::TEXT, 'reactions_only'::TEXT,
        'comments_only'::TEXT, 'read_only'::TEXT]))),
    CONSTRAINT target_settings_source_module_check CHECK ((source_module ~ '^M0[1-8]$'::TEXT)),
    CONSTRAINT target_settings_target_type_check CHECK ((target_type ~ '^[a-z][a-z0-9_]{0,63}$'::TEXT)),
    CONSTRAINT target_settings_version_check CHECK ((version > 0)),
    CONSTRAINT target_settings_pkey PRIMARY KEY (source_module, target_type, target_id)
);

-- ============================================================================
-- 07. food_places
-- ============================================================================

CREATE TABLE food_places.collection_entries (
    collection_id UUID NOT NULL,
    place_id UUID NOT NULL,
    added_by UUID NOT NULL,
    added_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    "position" BIGINT NOT NULL,
    priority SMALLINT DEFAULT 0 NOT NULL,
    note TEXT DEFAULT ''::TEXT NOT NULL,
    revision UUID DEFAULT gen_random_uuid() NOT NULL,
    CONSTRAINT collection_entries_priority_check CHECK (((priority >= 0)
        AND (priority <= 2))),
    CONSTRAINT collection_entries_pkey PRIMARY KEY (collection_id, place_id),
    CONSTRAINT collection_entries_collection_id_position_key UNIQUE (collection_id, "position")
        DEFERRABLE INITIALLY DEFERRED
);

CREATE TABLE food_places.collections (
    id UUID NOT NULL,
    name TEXT NOT NULL,
    description TEXT DEFAULT ''::TEXT NOT NULL,
    is_wishlist BOOLEAN NOT NULL,
    is_archived BOOLEAN DEFAULT FALSE NOT NULL,
    CONSTRAINT collections_name_check CHECK ((((length(name) >= 1)
        AND (length(name) <= 180)) AND (name ~ '[^[:space:]]'::TEXT))),
    CONSTRAINT collections_pkey PRIMARY KEY (id)
);

CREATE TABLE food_places.date_plan_participants (
    plan_id UUID NOT NULL,
    account_id UUID NOT NULL,
    role TEXT NOT NULL,
    state TEXT NOT NULL,
    CONSTRAINT date_plan_participants_role_check CHECK ((role = ANY (ARRAY['creator'::TEXT,
        'partner'::TEXT]))),
    CONSTRAINT date_plan_participants_state_check CHECK ((state = ANY (ARRAY['confirmed'::TEXT,
        'proposed'::TEXT]))),
    CONSTRAINT date_plan_participants_pkey PRIMARY KEY (plan_id, account_id)
);

CREATE TABLE food_places.date_plans (
    id UUID NOT NULL,
    primary_place_id UUID NOT NULL,
    name TEXT NOT NULL,
    status TEXT DEFAULT 'idea'::TEXT NOT NULL,
    notes TEXT DEFAULT ''::TEXT NOT NULL,
    estimated_budget NUMERIC(14, 2),
    collection_id UUID,
    created_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    status_changed_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    last_transition JSONB DEFAULT '{}'::JSONB NOT NULL,
    CONSTRAINT date_plans_estimated_budget_check CHECK (((estimated_budget IS NULL)
        OR (estimated_budget >= (0)::NUMERIC))),
    CONSTRAINT date_plans_last_transition_check CHECK ((jsonb_typeof(last_transition) = 'object'::TEXT)),
    CONSTRAINT date_plans_name_check CHECK ((((length(name) >= 1) AND (length(name) <= 160))
        AND (name ~ '[^[:space:]]'::TEXT))),
    CONSTRAINT date_plans_status_check CHECK ((status = ANY (ARRAY['idea'::TEXT, 'scheduled'::TEXT,
        'postponed'::TEXT, 'completed'::TEXT, 'cancelled'::TEXT]))),
    CONSTRAINT date_plans_pkey PRIMARY KEY (id)
);

CREATE TABLE food_places.diary_links (
    visit_id UUID NOT NULL,
    diary_id UUID NOT NULL,
    linked_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT diary_links_pkey PRIMARY KEY (visit_id, diary_id)
);

CREATE TABLE food_places.dish_preferences (
    dish_id UUID NOT NULL,
    account_id UUID NOT NULL,
    want_to_try BOOLEAN DEFAULT FALSE NOT NULL,
    favorite BOOLEAN DEFAULT FALSE NOT NULL,
    CONSTRAINT dish_preferences_pkey PRIMARY KEY (dish_id, account_id)
);

CREATE TABLE food_places.dish_reviews (
    item_id UUID NOT NULL,
    reviewer_id UUID NOT NULL,
    rating NUMERIC(2, 1),
    notes TEXT DEFAULT ''::TEXT NOT NULL,
    CONSTRAINT dish_reviews_notes_check CHECK ((length(notes) <= 4000)),
    CONSTRAINT dish_reviews_rating_check CHECK ((((rating >= (1)::NUMERIC)
        AND (rating <= (5)::NUMERIC)) AND (mod((rating * (2)::NUMERIC), (1)::NUMERIC) = (0)::NUMERIC))),
    CONSTRAINT dish_reviews_pkey PRIMARY KEY (item_id, reviewer_id)
);

CREATE TABLE food_places.dishes (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    place_id UUID NOT NULL,
    name TEXT NOT NULL,
    kind TEXT NOT NULL,
    notes TEXT DEFAULT ''::TEXT NOT NULL,
    reference_price NUMERIC(14, 2),
    currency TEXT,
    archived BOOLEAN DEFAULT FALSE NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT dishes_check CHECK (((reference_price IS NULL) = (currency IS NULL))),
    CONSTRAINT dishes_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT dishes_kind_check CHECK ((kind = ANY (ARRAY['food'::TEXT, 'drink'::TEXT, 'other'::TEXT]))),
    CONSTRAINT dishes_name_check CHECK (((length(btrim(name)) >= 1)
        AND (length(btrim(name)) <= 180))),
    CONSTRAINT dishes_notes_check CHECK ((length(notes) <= 4000)),
    CONSTRAINT dishes_reference_price_check CHECK ((reference_price >= (0)::NUMERIC)),
    CONSTRAINT dishes_pkey PRIMARY KEY (id)
);

CREATE TABLE food_places.missing_media_references (
    target_id UUID NOT NULL,
    usage_id UUID NOT NULL,
    CONSTRAINT missing_media_references_pkey PRIMARY KEY (target_id, usage_id)
);

CREATE TABLE food_places.place_covers (
    place_id UUID NOT NULL,
    usage_id UUID NOT NULL,
    CONSTRAINT place_covers_pkey PRIMARY KEY (place_id)
);

CREATE TABLE food_places.place_preferences (
    id UUID NOT NULL,
    place_id UUID NOT NULL,
    account_id UUID NOT NULL,
    favorite BOOLEAN DEFAULT FALSE NOT NULL,
    revisit BOOLEAN,
    note TEXT DEFAULT ''::TEXT NOT NULL,
    CONSTRAINT place_preferences_note_check CHECK ((length(note) <= 4000)),
    CONSTRAINT place_preferences_pkey PRIMARY KEY (id),
    CONSTRAINT place_preferences_place_id_account_id_key UNIQUE (place_id, account_id)
);

CREATE TABLE food_places.places (
    id UUID NOT NULL,
    name TEXT NOT NULL,
    categories TEXT[] NOT NULL,
    tags TEXT[] DEFAULT '{}'::TEXT[] NOT NULL,
    details JSONB NOT NULL,
    is_archived BOOLEAN DEFAULT FALSE NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT places_categories_check CHECK (((cardinality(categories) > 0)
        AND (categories <@ ARRAY['restaurant'::TEXT, 'cafe'::TEXT, 'entertainment'::TEXT, 'culture'::TEXT,
        'nature'::TEXT, 'shopping'::TEXT, 'activity'::TEXT, 'other'::TEXT]))),
    CONSTRAINT places_details_check CHECK ((jsonb_typeof(details) = 'object'::TEXT)),
    CONSTRAINT places_name_check CHECK ((btrim(name) <> ''::TEXT)),
    CONSTRAINT places_pkey PRIMARY KEY (id)
);

CREATE TABLE food_places.portability_sections (
    job_id UUID NOT NULL,
    account_id UUID NOT NULL,
    purpose TEXT NOT NULL,
    scope TEXT NOT NULL,
    payload JSONB NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT portability_sections_purpose_check CHECK ((purpose = ANY (ARRAY['backup'::TEXT,
        'export'::TEXT, 'restore'::TEXT]))),
    CONSTRAINT portability_sections_scope_check CHECK ((scope = ANY (ARRAY['personal'::TEXT,
        'shared'::TEXT, 'full_system'::TEXT]))),
    CONSTRAINT portability_sections_pkey PRIMARY KEY (job_id)
);

CREATE TABLE food_places.visit_items (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    visit_id UUID NOT NULL,
    dish_id UUID,
    label TEXT NOT NULL,
    quantity NUMERIC(10, 2),
    observed_price NUMERIC(14, 2),
    currency TEXT,
    version BIGINT DEFAULT 1 NOT NULL,
    archived BOOLEAN DEFAULT FALSE NOT NULL,
    CONSTRAINT visit_items_check CHECK (((observed_price IS NULL) = (currency IS NULL))),
    CONSTRAINT visit_items_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT visit_items_label_check CHECK (((length(btrim(label)) >= 1)
        AND (length(btrim(label)) <= 180))),
    CONSTRAINT visit_items_observed_price_check CHECK ((observed_price >= (0)::NUMERIC)),
    CONSTRAINT visit_items_quantity_check CHECK ((quantity > (0)::NUMERIC)),
    CONSTRAINT visit_items_pkey PRIMARY KEY (id)
);

CREATE TABLE food_places.visit_participants (
    visit_id UUID NOT NULL,
    account_id UUID NOT NULL,
    state TEXT NOT NULL,
    responded_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT visit_participants_state_check CHECK ((state = ANY (ARRAY['proposed'::TEXT,
        'confirmed'::TEXT, 'declined'::TEXT]))),
    CONSTRAINT visit_participants_pkey PRIMARY KEY (visit_id, account_id)
);

CREATE TABLE food_places.visit_review_revisions (
    review_id UUID NOT NULL,
    version BIGINT NOT NULL,
    snapshot JSONB NOT NULL,
    recorded_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT visit_review_revisions_pkey PRIMARY KEY (review_id, version)
);

CREATE TABLE food_places.visit_reviews (
    id UUID NOT NULL,
    visit_id UUID NOT NULL,
    reviewer_id UUID NOT NULL,
    overall NUMERIC(2, 1) NOT NULL,
    aspects JSONB DEFAULT '{}'::JSONB NOT NULL,
    notes TEXT DEFAULT ''::TEXT NOT NULL,
    would_revisit BOOLEAN,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT visit_reviews_notes_check CHECK ((length(notes) <= 4000)),
    CONSTRAINT visit_reviews_overall_check CHECK ((((overall >= (1)::NUMERIC)
        AND (overall <= (5)::NUMERIC)) AND (mod((overall * (2)::NUMERIC), (1)::NUMERIC) = (0)::NUMERIC))),
    CONSTRAINT visit_reviews_pkey PRIMARY KEY (id),
    CONSTRAINT visit_reviews_visit_id_reviewer_id_key UNIQUE (visit_id, reviewer_id)
);

CREATE TABLE food_places.visits (
    id UUID NOT NULL,
    place_id UUID NOT NULL,
    plan_id UUID,
    visited_on DATE NOT NULL,
    visited_time TIME WITHOUT TIME ZONE,
    notes TEXT DEFAULT ''::TEXT NOT NULL,
    activity TEXT DEFAULT ''::TEXT NOT NULL,
    created_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT visits_activity_check CHECK ((length(activity) <= 4000)),
    CONSTRAINT visits_notes_check CHECK ((length(notes) <= 4000)),
    CONSTRAINT visits_visited_on_check CHECK (((visited_on >= '1900-01-01'::DATE)
        AND (visited_on <= '2100-12-31'::DATE))),
    CONSTRAINT visits_pkey PRIMARY KEY (id)
);

-- ============================================================================
-- 08. media_library
-- ============================================================================

CREATE TABLE media_library.album_items (
    media_id UUID NOT NULL,
    album_id UUID NOT NULL,
    added_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    "position" INTEGER NOT NULL,
    CONSTRAINT album_items_position_positive CHECK (("position" > 0)),
    CONSTRAINT album_items_pkey PRIMARY KEY (media_id, album_id),
    CONSTRAINT album_items_position_key UNIQUE (album_id, "position")
);

CREATE TABLE media_library.album_media_order_sequences (
    album_id UUID NOT NULL,
    next_position INTEGER NOT NULL,
    CONSTRAINT album_media_order_sequences_next_position_check CHECK ((next_position > 0)),
    CONSTRAINT album_media_order_sequences_pkey PRIMARY KEY (album_id)
);

CREATE TABLE media_library.albums (
    id UUID NOT NULL,
    title TEXT NOT NULL,
    description TEXT,
    created_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    cover_media_id UUID,
    CONSTRAINT albums_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 200))),
    CONSTRAINT albums_version_check CHECK ((version > 0)),
    CONSTRAINT albums_pkey PRIMARY KEY (id)
);

CREATE TABLE media_library.media (
    id UUID NOT NULL,
    title TEXT NOT NULL,
    description TEXT,
    mime_type TEXT NOT NULL,
    uploaded_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    memory_date DATE,
    memory_date_set_by UUID,
    memory_date_set_at TIMESTAMP WITH TIME ZONE,
    captured_local_at TIMESTAMP WITHOUT TIME ZONE,
    captured_offset_minutes SMALLINT,
    captured_provenance TEXT,
    original_name TEXT,
    CONSTRAINT media_capture_metadata_provenance CHECK ((((captured_local_at IS NULL)
        AND (captured_offset_minutes IS NULL) AND (captured_provenance IS NULL))
        OR ((captured_local_at IS NOT NULL) AND isfinite(captured_local_at)
        AND (captured_provenance = 'exif:DateTimeOriginal'::TEXT) AND ((captured_offset_minutes IS
        NULL) OR ((captured_offset_minutes >= '-840'::INTEGER) AND (captured_offset_minutes <= 840)))))),
    CONSTRAINT media_memory_date_provenance CHECK ((((memory_date IS NULL)
        OR (isfinite(memory_date) AND ((memory_date >= '0001-01-01'::DATE)
        AND (memory_date <= '9999-12-31'::DATE)) AND (memory_date_set_by IS NOT NULL)))
        AND ((memory_date_set_by IS NULL) = (memory_date_set_at IS NULL))
        AND ((memory_date_set_at IS NULL) OR isfinite(memory_date_set_at)))),
    CONSTRAINT media_original_name_valid CHECK (((original_name IS NULL)
        OR (((length(original_name) >= 1) AND (length(original_name) <= 255))
        AND (octet_length(original_name) <= 1024) AND (btrim(original_name) <> ''::TEXT)
        AND (original_name !~ '[[:cntrl:]]'::TEXT) AND (POSITION(('/'::TEXT) IN (original_name)) = 0)
        AND (POSITION((chr(92)) IN (original_name)) = 0)))),
    CONSTRAINT media_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 200))),
    CONSTRAINT media_version_check CHECK ((version > 0)),
    CONSTRAINT media_pkey PRIMARY KEY (id)
);

CREATE TABLE media_library.media_copy_sources (
    copy_id UUID NOT NULL,
    source_media_id UUID NOT NULL,
    binary_id UUID NOT NULL,
    created_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT media_copy_sources_check CHECK ((copy_id <> source_media_id)),
    CONSTRAINT media_copy_sources_pkey PRIMARY KEY (copy_id)
);

CREATE TABLE media_library.media_export_artifacts (
    job_id UUID NOT NULL,
    bucket TEXT NOT NULL,
    object_key UUID NOT NULL,
    byte_size BIGINT NOT NULL,
    sha256 TEXT NOT NULL,
    media_ids UUID[] NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    part_number INTEGER DEFAULT 0 NOT NULL,
    cleanup_token UUID,
    cleanup_lease_expires_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT media_export_artifact_cleanup_lease_pair CHECK (((cleanup_token IS NULL) = (
        cleanup_lease_expires_at IS NULL))),
    CONSTRAINT media_export_artifacts_bucket_check CHECK ((bucket = 'media-exports'::TEXT)),
    CONSTRAINT media_export_artifacts_byte_size_check CHECK (((byte_size >= 1)
        AND (byte_size <= 524288000))),
    CONSTRAINT media_export_artifacts_media_ids_check CHECK (((cardinality(media_ids) >= 1)
        AND (cardinality(media_ids) <= 65534))),
    CONSTRAINT media_export_artifacts_part_number_check CHECK ((part_number >= 0)),
    CONSTRAINT media_export_artifacts_sha256_check CHECK ((sha256 ~ '^[a-f0-9]{64}$'::TEXT)),
    CONSTRAINT media_export_artifacts_pkey PRIMARY KEY (job_id, part_number),
    CONSTRAINT media_export_artifacts_bucket_object_key_key UNIQUE (bucket, object_key)
);

CREATE TABLE media_library.media_export_items (
    job_id UUID NOT NULL,
    ordinal BIGINT NOT NULL,
    media_id UUID NOT NULL,
    state TEXT DEFAULT 'pending'::TEXT NOT NULL,
    part_number INTEGER,
    CONSTRAINT media_export_items_check CHECK (((state = 'pending'::TEXT) = (part_number IS NULL))),
    CONSTRAINT media_export_items_ordinal_check CHECK ((ordinal > 0)),
    CONSTRAINT media_export_items_state_check CHECK ((state = ANY (ARRAY['pending'::TEXT, 'exported'::TEXT,
        'skipped'::TEXT]))),
    CONSTRAINT media_export_items_pkey PRIMARY KEY (job_id, ordinal),
    CONSTRAINT media_export_items_job_id_media_id_key UNIQUE (job_id, media_id)
);

CREATE TABLE media_library.media_export_jobs (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    actor_id UUID NOT NULL,
    scope TEXT NOT NULL,
    album_id UUID,
    media_ids UUID[] NOT NULL,
    item_count BIGINT NOT NULL,
    status TEXT DEFAULT 'queued'::TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    completed_at TIMESTAMP WITH TIME ZONE,
    lease_token UUID,
    lease_expires_at TIMESTAMP WITH TIME ZONE,
    attempt_count INTEGER DEFAULT 0 NOT NULL,
    exported_count BIGINT DEFAULT 0 NOT NULL,
    skipped_count BIGINT DEFAULT 0 NOT NULL,
    variant_choices JSONB DEFAULT '{}'::JSONB NOT NULL,
    library_cursor BIGINT DEFAULT 0 NOT NULL,
    last_lease_token UUID,
    CONSTRAINT media_export_jobs_album_item_count CHECK (((scope <> 'album'::TEXT)
        OR (item_count <= 1000))),
    CONSTRAINT media_export_jobs_attempt_count_check CHECK ((attempt_count >= 0)),
    CONSTRAINT media_export_jobs_check CHECK (((scope = 'library'::TEXT)
        OR (item_count = cardinality(media_ids)))),
    CONSTRAINT media_export_jobs_check1 CHECK ((((scope = 'selection'::TEXT)
        AND (album_id IS NULL) AND ((item_count >= 1) AND (item_count <= 100))
        AND (cardinality(media_ids) = item_count)) OR ((scope = 'album'::TEXT)
        AND (album_id IS NOT NULL) AND ((item_count >= 1) AND (item_count <= 1000))
        AND (cardinality(media_ids) = item_count)) OR ((scope = 'library'::TEXT)
        AND (album_id IS NULL) AND (item_count >= 0) AND (cardinality(media_ids) = 0)))),
    CONSTRAINT media_export_jobs_check2 CHECK (((status = 'completed'::TEXT) = (completed_at IS NOT
        NULL))),
    CONSTRAINT media_export_jobs_exported_count_check CHECK ((exported_count >= 0)),
    CONSTRAINT media_export_jobs_lease_pair CHECK (((lease_token IS NULL) = (lease_expires_at IS
        NULL))),
    CONSTRAINT media_export_jobs_library_cursor_check CHECK ((library_cursor >= 0)),
    CONSTRAINT media_export_jobs_scope_check CHECK ((scope = ANY (ARRAY['selection'::TEXT, 'album'::TEXT,
        'library'::TEXT]))),
    CONSTRAINT media_export_jobs_skipped_count_check CHECK ((skipped_count >= 0)),
    CONSTRAINT media_export_jobs_status_check CHECK ((status = ANY (ARRAY['queued'::TEXT,
        'processing'::TEXT, 'completed'::TEXT, 'failed'::TEXT, 'cancelled'::TEXT]))),
    CONSTRAINT media_export_jobs_variant_choices_check CHECK ((jsonb_typeof(variant_choices) =
        'object'::TEXT)),
    CONSTRAINT media_export_jobs_pkey PRIMARY KEY (id)
);

CREATE TABLE media_library.media_export_orphan_cleanup (
    job_id UUID NOT NULL,
    object_key UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    cleanup_token UUID,
    lease_expires_at TIMESTAMP WITH TIME ZONE,
    upload_lease UUID,
    CONSTRAINT media_export_orphan_cleanup_pkey PRIMARY KEY (job_id, object_key),
    CONSTRAINT media_export_orphan_cleanup_object_key_key UNIQUE (object_key)
);

CREATE TABLE media_library.media_export_part_checkpoints (
    job_id UUID NOT NULL,
    part_number INTEGER NOT NULL,
    cursor_after BIGINT NOT NULL,
    object_key UUID,
    byte_size BIGINT,
    sha256 TEXT,
    exported_ids UUID[] NOT NULL,
    skipped_ids UUID[] NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT media_export_part_checkpoints_check CHECK ((((object_key IS NULL)
        AND (byte_size IS NULL) AND (sha256 IS NULL) AND (cardinality(exported_ids) = 0))
        OR ((object_key IS NOT NULL) AND ((byte_size >= 1) AND (byte_size <= 524288000))
        AND (sha256 ~ '^[a-f0-9]{64}$'::TEXT) AND ((cardinality(exported_ids) >= 1)
        AND (cardinality(exported_ids) <= 1000))))),
    CONSTRAINT media_export_part_checkpoints_cursor_after_check CHECK ((cursor_after > 0)),
    CONSTRAINT media_export_part_checkpoints_part_number_check CHECK ((part_number > 0)),
    CONSTRAINT media_export_part_checkpoints_skipped_ids_check CHECK ((cardinality(skipped_ids) <=
        1000)),
    CONSTRAINT media_export_part_checkpoints_pkey PRIMARY KEY (job_id, part_number)
);

CREATE TABLE media_library.media_favorites (
    account_id UUID NOT NULL,
    media_id UUID NOT NULL,
    favorited BOOLEAN NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT media_favorites_version_check CHECK ((version > 0)),
    CONSTRAINT media_favorites_pkey PRIMARY KEY (account_id, media_id)
);

CREATE TABLE media_library.media_tags (
    media_id UUID NOT NULL,
    tag_id UUID NOT NULL,
    CONSTRAINT media_tags_pkey PRIMARY KEY (media_id, tag_id)
);

CREATE TABLE media_library.media_usage_links (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    media_id UUID NOT NULL,
    variant_id UUID,
    consumer_module TEXT NOT NULL,
    consumer_resource_id UUID NOT NULL,
    placement_id UUID NOT NULL,
    usage_type TEXT NOT NULL,
    created_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    revoked_at TIMESTAMP WITH TIME ZONE,
    revoked_by UUID,
    CONSTRAINT media_usage_links_check CHECK (((revoked_at IS NULL) = (revoked_by IS NULL))),
    CONSTRAINT media_usage_links_consumer_module_check CHECK ((consumer_module = ANY (ARRAY['M01'::TEXT,
        'M03'::TEXT, 'M04'::TEXT, 'M05'::TEXT, 'M06'::TEXT, 'M07'::TEXT, 'M08'::TEXT, 'M10'::TEXT]))),
    CONSTRAINT media_usage_links_usage_type_check CHECK ((usage_type = ANY (ARRAY['photobook_page'::TEXT,
        'diary_entry'::TEXT, 'place'::TEXT, 'visit'::TEXT, 'date_plan'::TEXT, 'trip'::TEXT,
        'activity'::TEXT, 'trip_recap'::TEXT, 'event'::TEXT, 'anniversary'::TEXT, 'moment'::TEXT,
        'capsule'::TEXT, 'avatar'::TEXT, 'cover'::TEXT, 'inspiration'::TEXT, 'receipt'::TEXT]))),
    CONSTRAINT media_usage_links_pkey PRIMARY KEY (id)
);

CREATE TABLE media_library.media_variants (
    id UUID NOT NULL,
    media_id UUID NOT NULL,
    source_binary_id UUID NOT NULL,
    source_variant_id UUID,
    created_by UUID NOT NULL,
    begin_command_id UUID NOT NULL,
    expected_media_version BIGINT NOT NULL,
    recipe JSONB NOT NULL,
    mime_type TEXT NOT NULL,
    state TEXT DEFAULT 'processing'::TEXT NOT NULL,
    bucket TEXT DEFAULT 'media'::TEXT NOT NULL,
    object_key UUID DEFAULT gen_random_uuid() NOT NULL,
    byte_size BIGINT,
    sha256 TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    ready_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT media_variants_bucket_check CHECK ((bucket ~ '^[a-z][a-z0-9-]{0,62}$'::TEXT)),
    CONSTRAINT media_variants_byte_size_check CHECK ((byte_size > 0)),
    CONSTRAINT media_variants_check CHECK (((source_variant_id IS NULL)
        OR (source_variant_id <> id))),
    CONSTRAINT media_variants_check1 CHECK ((((state = 'processing'::TEXT)
        AND (byte_size IS NULL) AND (sha256 IS NULL) AND (ready_at IS NULL))
        OR ((state = 'ready'::TEXT) AND (byte_size IS NOT NULL) AND (sha256 IS NOT NULL)
        AND (ready_at IS NOT NULL)))),
    CONSTRAINT media_variants_expected_media_version_check CHECK ((expected_media_version > 0)),
    CONSTRAINT media_variants_mime_type_check CHECK ((mime_type = ANY (ARRAY['image/jpeg'::TEXT,
        'image/png'::TEXT, 'image/webp'::TEXT]))),
    CONSTRAINT media_variants_recipe_check CHECK ((jsonb_typeof(recipe) = 'object'::TEXT)),
    CONSTRAINT media_variants_sha256_check CHECK ((sha256 ~ '^[a-f0-9]{64}$'::TEXT)),
    CONSTRAINT media_variants_state_check CHECK ((state = ANY (ARRAY['processing'::TEXT, 'ready'::TEXT]))),
    CONSTRAINT media_variants_pkey PRIMARY KEY (id),
    CONSTRAINT media_variants_bucket_object_key_key UNIQUE (bucket, object_key),
    CONSTRAINT media_variants_created_by_begin_command_id_key UNIQUE (created_by, begin_command_id)
);

CREATE TABLE media_library.tags (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    owner_id UUID NOT NULL,
    value TEXT NOT NULL,
    CONSTRAINT tags_value_check CHECK (((value = btrim(value)) AND (length(value) > 0))),
    CONSTRAINT tags_pkey PRIMARY KEY (id),
    CONSTRAINT tags_owner_id_value_key UNIQUE (owner_id, value)
);

CREATE TABLE media_library.upload_items (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    owner_id UUID NOT NULL,
    title TEXT NOT NULL,
    mime_type TEXT NOT NULL,
    byte_size BIGINT NOT NULL,
    sha256 TEXT NOT NULL,
    bucket TEXT DEFAULT 'media'::TEXT NOT NULL,
    object_key UUID DEFAULT gen_random_uuid() NOT NULL,
    finalize_command UUID DEFAULT gen_random_uuid() NOT NULL,
    media_id UUID,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    completed_at TIMESTAMP WITH TIME ZONE,
    cancelled_at TIMESTAMP WITH TIME ZONE,
    reused BOOLEAN DEFAULT FALSE NOT NULL,
    original_name TEXT,
    CONSTRAINT reused_upload_completed CHECK (((NOT reused) OR (media_id IS NOT NULL))),
    CONSTRAINT upload_items_bucket_check CHECK ((bucket = 'media'::TEXT)),
    CONSTRAINT upload_items_byte_size_check CHECK ((byte_size > 0)),
    CONSTRAINT upload_items_check CHECK (((media_id IS NULL) = (completed_at IS NULL))),
    CONSTRAINT upload_items_mime_type_check CHECK ((mime_type = ANY (ARRAY['image/jpeg'::TEXT,
        'image/png'::TEXT, 'image/webp'::TEXT, 'image/heic'::TEXT, 'video/mp4'::TEXT,
        'video/quicktime'::TEXT]))),
    CONSTRAINT upload_items_sha256_check CHECK ((sha256 ~ '^[a-f0-9]{64}$'::TEXT)),
    CONSTRAINT upload_items_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 200))),
    CONSTRAINT upload_original_name_valid CHECK (((original_name IS NULL)
        OR (((length(original_name) >= 1) AND (length(original_name) <= 255))
        AND (octet_length(original_name) <= 1024) AND (btrim(original_name) <> ''::TEXT)
        AND (original_name !~ '[[:cntrl:]]'::TEXT) AND (POSITION(('/'::TEXT) IN (original_name)) = 0)
        AND (POSITION((chr(92)) IN (original_name)) = 0)))),
    CONSTRAINT upload_single_terminal_state CHECK (((media_id IS NULL)
        OR (cancelled_at IS NULL))),
    CONSTRAINT upload_items_pkey PRIMARY KEY (id),
    CONSTRAINT upload_items_finalize_command_key UNIQUE (finalize_command),
    CONSTRAINT upload_items_object_key_key UNIQUE (object_key)
);

CREATE TABLE media_library.upload_separate_decisions (
    upload_id UUID NOT NULL,
    command_id UUID DEFAULT gen_random_uuid() NOT NULL,
    confirmed_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT upload_separate_decisions_pkey PRIMARY KEY (upload_id),
    CONSTRAINT upload_separate_decisions_command_id_key UNIQUE (command_id)
);

-- ============================================================================
-- 09. photobooks
-- ============================================================================

CREATE TABLE photobooks.canvas_element_copies (
    command_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    source_book_id UUID NOT NULL,
    source_page_id UUID NOT NULL,
    source_element_id UUID NOT NULL,
    book_id UUID NOT NULL,
    page_id UUID NOT NULL,
    element_id UUID NOT NULL,
    element_payload JSONB NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    is_present BOOLEAN DEFAULT TRUE NOT NULL,
    history_version BIGINT DEFAULT 1 NOT NULL,
    previous_element_id UUID,
    next_element_id UUID,
    restore_ordinal BIGINT,
    CONSTRAINT canvas_element_copies_element_payload_check CHECK ((jsonb_typeof(element_payload) =
        'object'::TEXT)),
    CONSTRAINT canvas_element_copies_history_version_check CHECK ((history_version > 0)),
    CONSTRAINT canvas_element_copies_pkey PRIMARY KEY (command_id),
    CONSTRAINT canvas_element_copies_page_id_element_id_key UNIQUE (page_id, element_id)
);

CREATE TABLE photobooks.canvas_text_documents (
    page_id UUID NOT NULL,
    element_id UUID NOT NULL,
    epoch UUID DEFAULT gen_random_uuid() NOT NULL,
    revision BIGINT DEFAULT 0 NOT NULL,
    MATERIALIZED TEXT NOT NULL,
    state_bytes BYTEA,
    CONSTRAINT canvas_text_documents_pkey PRIMARY KEY (page_id, element_id)
);

CREATE TABLE photobooks.diary_entries (
    id UUID NOT NULL,
    owner_id UUID NOT NULL,
    event_date DATE NOT NULL,
    title TEXT,
    body TEXT DEFAULT ''::TEXT NOT NULL,
    status TEXT DEFAULT 'draft'::TEXT NOT NULL,
    published_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    mood TEXT,
    tags TEXT[] DEFAULT '{}'::TEXT[] NOT NULL,
    place_label TEXT,
    archived_publication TIMESTAMP WITH TIME ZONE,
    trash_previous_status TEXT,
    CONSTRAINT diary_entries_body_check CHECK ((length(body) <= 20000)),
    CONSTRAINT diary_entries_check CHECK ((updated_at >= created_at)),
    CONSTRAINT diary_entries_check1 CHECK (((status = 'published'::TEXT) = (published_at IS NOT NULL))),
    CONSTRAINT diary_entries_mood_check CHECK (((mood IS NULL) OR (length(mood) <= 200))),
    CONSTRAINT diary_entries_place_label_check CHECK (((place_label IS NULL)
        OR ((length(btrim(place_label)) >= 1) AND (length(btrim(place_label)) <= 200)))),
    CONSTRAINT diary_entries_status_check CHECK ((status = ANY (ARRAY['draft'::TEXT, 'published'::TEXT,
        'archived'::TEXT, 'trashed'::TEXT]))),
    CONSTRAINT diary_entries_tags_count_check CHECK (((cardinality(tags) <= 30)
        AND (array_position(tags, NULL::TEXT) IS NULL))),
    CONSTRAINT diary_entries_title_check CHECK (((title IS NULL) OR (length(title) <= 300))),
    CONSTRAINT diary_entries_trash_previous_status_check CHECK ((trash_previous_status = ANY (ARRAY[
        'draft'::TEXT, 'published'::TEXT, 'archived'::TEXT]))),
    CONSTRAINT diary_entries_version_check CHECK ((version > 0)),
    CONSTRAINT diary_entries_pkey PRIMARY KEY (id)
);

CREATE TABLE photobooks.diary_entry_history (
    entry_id UUID NOT NULL,
    version BIGINT NOT NULL,
    event_date DATE NOT NULL,
    title TEXT,
    body TEXT NOT NULL,
    mood TEXT,
    tags TEXT[] NOT NULL,
    place_label TEXT,
    status TEXT NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL,
    CONSTRAINT diary_entry_history_pkey PRIMARY KEY (entry_id, version)
);

CREATE TABLE photobooks.diary_snapshot_provenance (
    id UUID NOT NULL,
    page_id UUID NOT NULL,
    source_entry_id UUID,
    source_title TEXT,
    source_event_date DATE NOT NULL,
    source_version BIGINT NOT NULL,
    snapshot_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    snapshot_by UUID NOT NULL,
    CONSTRAINT diary_snapshot_provenance_source_version_check CHECK ((source_version > 0)),
    CONSTRAINT diary_snapshot_provenance_pkey PRIMARY KEY (id),
    CONSTRAINT diary_snapshot_provenance_page_id_id_key UNIQUE (page_id, id)
);

CREATE TABLE photobooks.orientation_recoveries (
    id UUID NOT NULL,
    book_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    previous_orientation TEXT NOT NULL,
    applied_orientation TEXT NOT NULL,
    applied_version BIGINT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    restored_at TIMESTAMP WITH TIME ZONE,
    restored_version BIGINT,
    CONSTRAINT orientation_recoveries_applied_orientation_check CHECK ((applied_orientation = ANY (
        ARRAY['portrait'::TEXT, 'landscape'::TEXT]))),
    CONSTRAINT orientation_recoveries_applied_version_check CHECK ((applied_version > 0)),
    CONSTRAINT orientation_recoveries_check CHECK ((previous_orientation <> applied_orientation)),
    CONSTRAINT orientation_recoveries_check1 CHECK (((restored_at IS NULL) = (restored_version IS
        NULL))),
    CONSTRAINT orientation_recoveries_previous_orientation_check CHECK ((previous_orientation = ANY
        (ARRAY['portrait'::TEXT, 'landscape'::TEXT]))),
    CONSTRAINT orientation_recoveries_restored_version_check CHECK ((restored_version > 0)),
    CONSTRAINT orientation_recoveries_pkey PRIMARY KEY (id)
);

CREATE TABLE photobooks.page_recoveries (
    page_id UUID NOT NULL,
    book_id UUID NOT NULL,
    original_page_order BIGINT NOT NULL,
    deleted_by UUID NOT NULL,
    deleted_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    restored_at TIMESTAMP WITH TIME ZONE,
    restored_by UUID,
    recovery_id UUID DEFAULT gen_random_uuid() NOT NULL,
    CONSTRAINT page_recoveries_check CHECK (((restored_at IS NULL) = (restored_by IS NULL))),
    CONSTRAINT page_recoveries_original_page_order_check CHECK ((original_page_order > 0)),
    CONSTRAINT page_recoveries_pkey PRIMARY KEY (recovery_id)
);

CREATE TABLE photobooks.pages (
    id UUID NOT NULL,
    book_id UUID NOT NULL,
    owner_id UUID NOT NULL,
    page_order BIGINT NOT NULL,
    title TEXT DEFAULT ''::TEXT NOT NULL,
    content JSONB DEFAULT '{"elements": []}'::JSONB NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    access_mode TEXT DEFAULT 'inherited'::TEXT NOT NULL,
    collaboration_generation BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT pages_access_mode_check CHECK ((access_mode = ANY (ARRAY['inherited'::TEXT, 'private'::TEXT]))),
    CONSTRAINT pages_check CHECK ((updated_at >= created_at)),
    CONSTRAINT pages_collaboration_generation_check CHECK ((collaboration_generation > 0)),
    CONSTRAINT pages_content_check CHECK ((jsonb_typeof(content) = 'object'::TEXT)),
    CONSTRAINT pages_page_order_check CHECK ((page_order > 0)),
    CONSTRAINT pages_version_check CHECK ((version > 0)),
    CONSTRAINT pages_pkey PRIMARY KEY (id),
    CONSTRAINT pages_book_id_page_order_key UNIQUE (book_id, page_order)
);

CREATE TABLE photobooks.photobook_collaboration_archives (
    page_id UUID NOT NULL,
    generation BIGINT NOT NULL,
    document JSONB,
    updates JSONB NOT NULL,
    archived_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT photobook_collaboration_archives_pkey PRIMARY KEY (page_id, generation)
);

CREATE TABLE photobooks.photobook_collaboration_documents (
    book_id UUID NOT NULL,
    page_id UUID NOT NULL,
    base_title TEXT NOT NULL,
    base_text TEXT NOT NULL,
    text_element_id TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT photobook_collaboration_documents_pkey PRIMARY KEY (page_id),
    CONSTRAINT photobook_collaboration_documents_book_id_page_id_key UNIQUE (book_id, page_id)
);

CREATE TABLE photobooks.photobook_collaboration_tickets (
    token_hash TEXT NOT NULL,
    session_hash TEXT NOT NULL,
    book_id UUID NOT NULL,
    page_id UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE NOT NULL,
    revoked_at TIMESTAMP WITH TIME ZONE,
    generation BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT photobook_collaboration_tickets_check CHECK ((expires_at > created_at)),
    CONSTRAINT photobook_collaboration_tickets_session_hash_check CHECK ((session_hash ~
        '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT photobook_collaboration_tickets_token_hash_check CHECK ((token_hash ~
        '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT photobook_collaboration_tickets_pkey PRIMARY KEY (token_hash)
);

CREATE TABLE photobooks.photobook_collaboration_updates (
    id BIGINT GENERATED ALWAYS AS IDENTITY,
    book_id UUID NOT NULL,
    page_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    update_hash TEXT NOT NULL,
    update_bytes BYTEA NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT photobook_collaboration_updates_update_bytes_check CHECK (((octet_length(update_bytes)
        >= 1) AND (octet_length(update_bytes) <= 1048576))),
    CONSTRAINT photobook_collaboration_updates_update_hash_check CHECK ((update_hash ~
        '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT photobook_collaboration_updates_pkey PRIMARY KEY (id),
    CONSTRAINT photobook_collaboration_updates_page_id_update_hash_key UNIQUE (page_id, update_hash)
);

CREATE TABLE photobooks.photobook_draft_revisions (
    id UUID NOT NULL,
    book_id UUID NOT NULL,
    revision_number BIGINT NOT NULL,
    reason TEXT NOT NULL,
    source_publication_id UUID NOT NULL,
    snapshot JSONB NOT NULL,
    created_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT photobook_draft_revisions_reason_check CHECK ((reason = ANY (ARRAY['before_restore'::TEXT,
        'restore'::TEXT]))),
    CONSTRAINT photobook_draft_revisions_revision_number_check CHECK ((revision_number > 0)),
    CONSTRAINT photobook_draft_revisions_snapshot_check CHECK ((jsonb_typeof(snapshot) = 'object'::TEXT)),
    CONSTRAINT photobook_draft_revisions_pkey PRIMARY KEY (id),
    CONSTRAINT photobook_draft_revisions_book_id_revision_number_key UNIQUE (book_id,
        revision_number)
);

CREATE TABLE photobooks.photobook_element_edit_leases (
    page_id UUID NOT NULL,
    element_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    session_id UUID NOT NULL,
    lease_token_hash TEXT NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT photobook_element_edit_leases_lease_token_hash_check CHECK ((lease_token_hash ~
        '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT photobook_element_edit_leases_pkey PRIMARY KEY (page_id, element_id)
);

CREATE TABLE photobooks.photobook_presence_tickets (
    token_hash TEXT NOT NULL,
    session_hash TEXT NOT NULL,
    book_id UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE NOT NULL,
    revoked_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT photobook_presence_tickets_check CHECK ((expires_at > created_at)),
    CONSTRAINT photobook_presence_tickets_session_hash_check CHECK ((session_hash ~ '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT photobook_presence_tickets_token_hash_check CHECK ((token_hash ~ '^[0-9a-f]{64}$'::TEXT)),
    CONSTRAINT photobook_presence_tickets_pkey PRIMARY KEY (token_hash)
);

CREATE TABLE photobooks.photobook_publications (
    id UUID NOT NULL,
    book_id UUID NOT NULL,
    publication_version BIGINT NOT NULL,
    title TEXT NOT NULL,
    description TEXT,
    orientation TEXT NOT NULL,
    pages JSONB NOT NULL,
    published_by UUID NOT NULL,
    published_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT photobook_publications_orientation_check CHECK ((orientation = ANY (ARRAY['portrait'::TEXT,
        'landscape'::TEXT]))),
    CONSTRAINT photobook_publications_pages_check CHECK ((jsonb_typeof(pages) = 'array'::TEXT)),
    CONSTRAINT photobook_publications_publication_version_check CHECK ((publication_version > 0)),
    CONSTRAINT photobook_publications_pkey PRIMARY KEY (id),
    CONSTRAINT photobook_publications_book_id_publication_version_key UNIQUE (book_id,
        publication_version),
    CONSTRAINT photobook_publications_id_book_id_key UNIQUE (id, book_id)
);

CREATE TABLE photobooks.photobook_trash_recoveries (
    trash_item_id UUID NOT NULL,
    book_id UUID NOT NULL,
    prior_status TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    restored_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT photobook_trash_recoveries_prior_status_check CHECK ((prior_status = ANY (ARRAY[
        'draft'::TEXT, 'published'::TEXT, 'archived'::TEXT]))),
    CONSTRAINT photobook_trash_recoveries_pkey PRIMARY KEY (trash_item_id)
);

CREATE TABLE photobooks.photobooks (
    id UUID NOT NULL,
    owner_id UUID NOT NULL,
    title TEXT NOT NULL,
    description TEXT,
    orientation TEXT NOT NULL,
    status TEXT DEFAULT 'draft'::TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    published_publication_id UUID,
    theme TEXT DEFAULT 'classic'::TEXT NOT NULL,
    CONSTRAINT photobooks_check CHECK ((updated_at >= created_at)),
    CONSTRAINT photobooks_orientation_check CHECK ((orientation = ANY (ARRAY['portrait'::TEXT,
        'landscape'::TEXT]))),
    CONSTRAINT photobooks_status_check CHECK ((status = ANY (ARRAY['draft'::TEXT, 'published'::TEXT,
        'archived'::TEXT, 'trashed'::TEXT]))),
    CONSTRAINT photobooks_theme_check CHECK ((theme = ANY (ARRAY['classic'::TEXT, 'warm'::TEXT,
        'minimal'::TEXT]))),
    CONSTRAINT photobooks_title_check CHECK ((length(btrim(title)) > 0)),
    CONSTRAINT photobooks_version_check CHECK ((version > 0)),
    CONSTRAINT photobooks_pkey PRIMARY KEY (id)
);

-- ============================================================================
-- 10. special_moments
-- ============================================================================

CREATE TABLE special_moments.backup_snapshots (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    account_id UUID NOT NULL,
    scope TEXT NOT NULL,
    payload JSONB NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT backup_snapshots_payload_check CHECK ((jsonb_typeof(payload) = 'object'::TEXT)),
    CONSTRAINT backup_snapshots_scope_check CHECK ((scope = ANY (ARRAY['personal'::TEXT, 'shared'::TEXT]))),
    CONSTRAINT backup_snapshots_pkey PRIMARY KEY (id)
);

CREATE TABLE special_moments.collection_memberships (
    collection_id UUID NOT NULL,
    moment_id UUID NOT NULL,
    added_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT collection_memberships_pkey PRIMARY KEY (collection_id, moment_id)
);

CREATE TABLE special_moments.collections (
    id UUID NOT NULL,
    owner_id UUID NOT NULL,
    space_id UUID,
    title TEXT NOT NULL,
    description TEXT DEFAULT ''::TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    archived_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT collections_description_check CHECK ((length(description) <= 4000)),
    CONSTRAINT collections_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 160))),
    CONSTRAINT collections_pkey PRIMARY KEY (id)
);

CREATE TABLE special_moments.deletion_requests (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    requester_id UUID NOT NULL,
    media_id UUID,
    state TEXT DEFAULT 'requested'::TEXT NOT NULL,
    requested_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT deletion_requests_state_check CHECK ((state = ANY (ARRAY['requested'::TEXT,
        'under_review'::TEXT, 'approved'::TEXT, 'rejected'::TEXT, 'partially_approved'::TEXT,
        'processing'::TEXT, 'completed'::TEXT, 'failed'::TEXT]))),
    CONSTRAINT deletion_requests_pkey PRIMARY KEY (id)
);

CREATE TABLE special_moments.export_requests (
    job_id UUID NOT NULL,
    account_id UUID NOT NULL,
    scope TEXT NOT NULL,
    payload JSONB NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT export_requests_payload_check CHECK ((jsonb_typeof(payload) = 'object'::TEXT)),
    CONSTRAINT export_requests_scope_check CHECK ((scope = ANY (ARRAY['personal'::TEXT, 'shared'::TEXT]))),
    CONSTRAINT export_requests_pkey PRIMARY KEY (job_id)
);

CREATE TABLE special_moments.letter_recipient_state (
    letter_id UUID NOT NULL,
    recipient_id UUID NOT NULL,
    opened_at TIMESTAMP WITH TIME ZONE,
    archived_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT letter_recipient_state_pkey PRIMARY KEY (letter_id, recipient_id)
);

CREATE TABLE special_moments.letter_revisions (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    letter_id UUID NOT NULL,
    revision BIGINT NOT NULL,
    title TEXT NOT NULL,
    body TEXT DEFAULT ''::TEXT NOT NULL,
    created_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT letter_revisions_body_check CHECK ((length(body) <= 30000)),
    CONSTRAINT letter_revisions_revision_check CHECK ((revision > 0)),
    CONSTRAINT letter_revisions_title_check CHECK ((length(title) <= 200)),
    CONSTRAINT letter_revisions_pkey PRIMARY KEY (id),
    CONSTRAINT letter_revisions_letter_id_revision_key UNIQUE (letter_id, revision)
);

CREATE TABLE special_moments.love_letters (
    id UUID NOT NULL,
    author_id UUID NOT NULL,
    recipient_id UUID,
    space_id UUID,
    title TEXT DEFAULT 'Thư riêng'::TEXT NOT NULL,
    state TEXT DEFAULT 'draft'::TEXT NOT NULL,
    scheduled_at TIMESTAMP WITH TIME ZONE,
    timezone TEXT,
    delivered_at TIMESTAMP WITH TIME ZONE,
    delivered_revision BIGINT,
    cancelled_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    previous_id UUID,
    anniversary_id UUID,
    CONSTRAINT love_letters_check CHECK (((recipient_id IS NULL) OR (recipient_id <> author_id))),
    CONSTRAINT love_letters_check1 CHECK (((state = 'delivered'::TEXT) = ((delivered_at IS NOT NULL)
        AND (delivered_revision IS NOT NULL)))),
    CONSTRAINT love_letters_check2 CHECK (((state <> 'delivered'::TEXT)
        OR (space_id IS NOT NULL))),
    CONSTRAINT love_letters_check3 CHECK (((state = 'cancelled'::TEXT) = (cancelled_at IS NOT NULL))),
    CONSTRAINT love_letters_check4 CHECK (((state <> 'scheduled'::TEXT)
        OR ((scheduled_at IS NOT NULL) AND (recipient_id IS NOT NULL)
        AND (timezone IS NOT NULL)))),
    CONSTRAINT love_letters_check5 CHECK (((recipient_id IS NULL) OR (state = ANY (ARRAY['draft'::TEXT,
        'scheduled'::TEXT, 'processing'::TEXT, 'delivered'::TEXT, 'failed'::TEXT, 'cancelled'::TEXT])))),
    CONSTRAINT love_letters_state_check CHECK ((state = ANY (ARRAY['draft'::TEXT, 'scheduled'::TEXT,
        'processing'::TEXT, 'delivered'::TEXT, 'failed'::TEXT, 'cancelled'::TEXT]))),
    CONSTRAINT love_letters_title_check CHECK ((length(title) <= 200)),
    CONSTRAINT love_letters_version_check CHECK ((version > 0)),
    CONSTRAINT love_letters_pkey PRIMARY KEY (id)
);

CREATE TABLE special_moments.milestones (
    id UUID NOT NULL,
    owner_id UUID NOT NULL,
    space_id UUID,
    title TEXT NOT NULL,
    description TEXT DEFAULT ''::TEXT NOT NULL,
    occurred_on DATE,
    anniversary_id UUID,
    state TEXT DEFAULT 'published'::TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    archived_at TIMESTAMP WITH TIME ZONE,
    version BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT milestones_check CHECK (((occurred_on IS NOT NULL) OR (anniversary_id IS NOT NULL))),
    CONSTRAINT milestones_check1 CHECK ((NOT ((occurred_on IS NOT NULL)
        AND (anniversary_id IS NOT NULL)))),
    CONSTRAINT milestones_check2 CHECK (((state = 'archived'::TEXT) = (archived_at IS NOT NULL))),
    CONSTRAINT milestones_description_check CHECK ((length(description) <= 12000)),
    CONSTRAINT milestones_state_check CHECK ((state = ANY (ARRAY['draft'::TEXT, 'published'::TEXT,
        'archived'::TEXT]))),
    CONSTRAINT milestones_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 160))),
    CONSTRAINT milestones_version_check CHECK ((version > 0)),
    CONSTRAINT milestones_pkey PRIMARY KEY (id)
);

CREATE TABLE special_moments.moment_perspectives (
    moment_id UUID NOT NULL,
    author_id UUID NOT NULL,
    body TEXT DEFAULT ''::TEXT NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT moment_perspectives_body_check CHECK ((length(body) <= 20000)),
    CONSTRAINT moment_perspectives_version_check CHECK ((version > 0)),
    CONSTRAINT moment_perspectives_pkey PRIMARY KEY (moment_id, author_id)
);

CREATE TABLE special_moments.moments (
    id UUID NOT NULL,
    owner_id UUID NOT NULL,
    space_id UUID,
    title TEXT NOT NULL,
    body TEXT DEFAULT ''::TEXT NOT NULL,
    occurred_on DATE NOT NULL,
    occurred_time TIME WITHOUT TIME ZONE,
    timezone TEXT,
    state TEXT DEFAULT 'published'::TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    archived_at TIMESTAMP WITH TIME ZONE,
    version BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT moments_body_check CHECK ((length(body) <= 20000)),
    CONSTRAINT moments_check CHECK (((timezone IS NULL) OR (occurred_time IS NOT NULL))),
    CONSTRAINT moments_check1 CHECK (((state = 'archived'::TEXT) = (archived_at IS NOT NULL))),
    CONSTRAINT moments_check2 CHECK ((updated_at >= created_at)),
    CONSTRAINT moments_state_check CHECK ((state = ANY (ARRAY['draft'::TEXT, 'published'::TEXT,
        'archived'::TEXT]))),
    CONSTRAINT moments_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 160))),
    CONSTRAINT moments_version_check CHECK ((version > 0)),
    CONSTRAINT moments_pkey PRIMARY KEY (id)
);

CREATE TABLE special_moments.reconnect_consents (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    space_id UUID NOT NULL,
    account_id UUID NOT NULL,
    consented_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    command_id UUID NOT NULL,
    resource_id UUID,
    revision BIGINT,
    CONSTRAINT reconnect_consents_revision_check CHECK ((revision > 0)),
    CONSTRAINT reconnect_consents_pkey PRIMARY KEY (id),
    CONSTRAINT reconnect_consents_space_id_account_id_command_id_key UNIQUE (space_id, account_id,
        command_id),
    CONSTRAINT reconnect_consents_space_id_resource_id_revision_account_id_key UNIQUE (space_id,
        resource_id, revision, account_id)
);

CREATE TABLE special_moments.secret_surprises (
    id UUID NOT NULL,
    owner_id UUID NOT NULL,
    recipient_id UUID NOT NULL,
    space_id UUID NOT NULL,
    anniversary_id UUID,
    title TEXT NOT NULL,
    content TEXT NOT NULL,
    reveal_at TIMESTAMP WITH TIME ZONE,
    reveal_timezone TEXT,
    reveal_mode TEXT DEFAULT 'secret'::TEXT NOT NULL,
    teaser_text TEXT,
    state TEXT DEFAULT 'scheduled'::TEXT NOT NULL,
    revealed_at TIMESTAMP WITH TIME ZONE,
    cancelled_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    opened_at TIMESTAMP WITH TIME ZONE,
    archived_at TIMESTAMP WITH TIME ZONE,
    linked_task_id UUID,
    linked_expense_id UUID,
    private_notes TEXT DEFAULT ''::TEXT NOT NULL,
    recipient_archived_at TIMESTAMP WITH TIME ZONE,
    CONSTRAINT m08_surprise_body CHECK (((length(content) <= 12000)
        AND ((state <> ALL (ARRAY['scheduled'::TEXT, 'revealed'::TEXT]))
        OR ((length(btrim(content)) > 0) AND (reveal_at IS NOT NULL)
        AND isfinite(reveal_at) AND (reveal_timezone IS NOT NULL))))),
    CONSTRAINT m08_surprise_read CHECK (((opened_at IS NULL) OR (state = 'revealed'::TEXT))),
    CONSTRAINT secret_surprises_check CHECK ((owner_id <> recipient_id)),
    CONSTRAINT secret_surprises_check1 CHECK (((reveal_mode <> 'secret'::TEXT)
        OR (teaser_text IS NULL))),
    CONSTRAINT secret_surprises_check2 CHECK (((state = 'revealed'::TEXT) = (revealed_at IS NOT NULL))),
    CONSTRAINT secret_surprises_check3 CHECK (((state = 'cancelled'::TEXT) = (cancelled_at IS NOT
        NULL))),
    CONSTRAINT secret_surprises_check4 CHECK ((updated_at >= created_at)),
    CONSTRAINT secret_surprises_private_notes_check CHECK ((length(private_notes) <= 12000)),
    CONSTRAINT secret_surprises_reveal_mode_check CHECK ((reveal_mode = ANY (ARRAY['secret'::TEXT,
        'teaser'::TEXT]))),
    CONSTRAINT secret_surprises_state_check CHECK ((state = ANY (ARRAY['draft'::TEXT, 'preparing'::TEXT,
        'scheduled'::TEXT, 'revealed'::TEXT, 'cancelled'::TEXT, 'archived'::TEXT]))),
    CONSTRAINT secret_surprises_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 160))),
    CONSTRAINT secret_surprises_version_check CHECK ((version > 0)),
    CONSTRAINT secret_surprises_pkey PRIMARY KEY (id)
);

CREATE TABLE special_moments.story_links (
    link_id UUID DEFAULT gen_random_uuid() NOT NULL,
    story_id UUID NOT NULL,
    kind TEXT NOT NULL,
    source_id UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT story_links_kind_check CHECK ((kind = ANY (ARRAY['diary'::TEXT, 'photobook'::TEXT,
        'media'::TEXT, 'place'::TEXT, 'visit'::TEXT, 'trip'::TEXT, 'activity'::TEXT, 'goal'::TEXT,
        'achievement'::TEXT, 'task'::TEXT, 'expense'::TEXT, 'moment'::TEXT, 'letter'::TEXT,
        'capsule'::TEXT]))),
    CONSTRAINT story_links_pkey PRIMARY KEY (story_id, kind, source_id),
    CONSTRAINT story_links_link_id_key UNIQUE (link_id)
);

CREATE TABLE special_moments.time_capsule_cancel_confirmations (
    capsule_id UUID NOT NULL,
    collaborator_id UUID NOT NULL,
    command_id UUID NOT NULL,
    confirmed_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    consent_space UUID,
    sealed_revision BIGINT,
    CONSTRAINT time_capsule_cancel_confirmations_sealed_revision_check CHECK ((sealed_revision > 0)),
    CONSTRAINT time_capsule_cancel_confirmations_pkey PRIMARY KEY (capsule_id, collaborator_id)
);

CREATE TABLE special_moments.time_capsule_collaborators (
    capsule_id UUID NOT NULL,
    collaborator_id UUID NOT NULL,
    added_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT time_capsule_collaborators_pkey PRIMARY KEY (capsule_id, collaborator_id)
);

CREATE TABLE special_moments.time_capsule_confirmations (
    capsule_id UUID NOT NULL,
    collaborator_id UUID NOT NULL,
    revision BIGINT NOT NULL,
    confirmed_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT time_capsule_confirmations_revision_check CHECK ((revision > 0)),
    CONSTRAINT time_capsule_confirmations_pkey PRIMARY KEY (capsule_id, collaborator_id, revision)
);

CREATE TABLE special_moments.time_capsule_items (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    capsule_id UUID NOT NULL,
    "position" INTEGER DEFAULT 0 NOT NULL,
    kind TEXT NOT NULL,
    text_content TEXT,
    media_resource_id UUID,
    link_url TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT time_capsule_items_check CHECK ((((kind = 'text'::TEXT)
        AND (text_content IS NOT NULL) AND (length(btrim(text_content)) > 0)
        AND (media_resource_id IS NULL) AND (link_url IS NULL)) OR ((kind = ANY (ARRAY['photo'::TEXT,
        'video'::TEXT])) AND (media_resource_id IS NOT NULL) AND (text_content IS NULL)
        AND (link_url IS NULL)) OR ((kind = 'link'::TEXT) AND (link_url IS NOT NULL)
        AND (text_content IS NULL) AND (media_resource_id IS NULL)))),
    CONSTRAINT time_capsule_items_kind_check CHECK ((kind = ANY (ARRAY['text'::TEXT, 'photo'::TEXT,
        'video'::TEXT, 'link'::TEXT]))),
    CONSTRAINT time_capsule_items_link_url_check CHECK (((link_url IS NULL)
        OR ((link_url ~ '^https?://[^[:space:]/?#]+[^[:space:]]*$'::TEXT)
        AND ((length(regexp_replace(link_url, '^https?://'::TEXT, ''::TEXT)) >= 1)
        AND (length(regexp_replace(link_url, '^https?://'::TEXT, ''::TEXT)) <= 500))))),
    CONSTRAINT time_capsule_items_position_check CHECK (("position" >= 0)),
    CONSTRAINT time_capsule_items_text_content_check CHECK (((text_content IS NULL)
        OR (length(text_content) <= 20000))),
    CONSTRAINT time_capsule_items_pkey PRIMARY KEY (id),
    CONSTRAINT time_capsule_items_capsule_id_position_key UNIQUE (capsule_id, "position")
);

CREATE TABLE special_moments.time_capsule_recipients (
    capsule_id UUID NOT NULL,
    recipient_id UUID NOT NULL,
    opened_at TIMESTAMP WITH TIME ZONE,
    archived_at TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT time_capsule_recipients_pkey PRIMARY KEY (capsule_id, recipient_id)
);

CREATE TABLE special_moments.time_capsule_snapshots (
    capsule_id UUID NOT NULL,
    sealed_version BIGINT NOT NULL,
    original_unlock_at TIMESTAMP WITH TIME ZONE NOT NULL,
    manifest JSONB NOT NULL,
    snapshot JSONB NOT NULL,
    sealed_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    sha256 TEXT DEFAULT ''::TEXT NOT NULL,
    CONSTRAINT time_capsule_snapshots_manifest_check CHECK ((jsonb_typeof(manifest) = 'array'::TEXT)),
    CONSTRAINT time_capsule_snapshots_sealed_version_check CHECK ((sealed_version > 0)),
    CONSTRAINT time_capsule_snapshots_snapshot_check CHECK ((jsonb_typeof(snapshot) = 'object'::TEXT)),
    CONSTRAINT time_capsule_snapshots_pkey PRIMARY KEY (capsule_id)
);

CREATE TABLE special_moments.time_capsules (
    id UUID NOT NULL,
    owner_id UUID NOT NULL,
    recipient_id UUID,
    space_id UUID NOT NULL,
    anniversary_id UUID,
    title TEXT NOT NULL,
    content TEXT,
    unlock_at TIMESTAMP WITH TIME ZONE,
    timezone TEXT,
    sealed_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp(),
    opened_at TIMESTAMP WITH TIME ZONE,
    revoked_at TIMESTAMP WITH TIME ZONE,
    cancelled_at TIMESTAMP WITH TIME ZONE,
    state TEXT DEFAULT 'sealed'::TEXT NOT NULL,
    reveal_mode TEXT DEFAULT 'secret'::TEXT NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    archived_at TIMESTAMP WITH TIME ZONE,
    cover TEXT DEFAULT 'paper'::TEXT NOT NULL,
    CONSTRAINT capsule_timing CHECK ((((unlock_at IS NULL) = (timezone IS NULL))
        AND ((state = ANY (ARRAY['draft'::TEXT, 'ready'::TEXT])) OR ((sealed_at IS NOT NULL)
        AND (unlock_at IS NOT NULL))))),
    CONSTRAINT time_capsules_check CHECK (((owner_id <> recipient_id)
        AND (sealed_at < unlock_at))),
    CONSTRAINT time_capsules_check1 CHECK (((opened_at IS NULL) OR (opened_at >= unlock_at))),
    CONSTRAINT time_capsules_check2 CHECK (((cancelled_at IS NULL)
        OR ((cancelled_at < unlock_at) AND (opened_at IS NULL)))),
    CONSTRAINT time_capsules_content_check CHECK (((length(content) <= 12000)
        AND (content ~ '[^[:space:]]'::TEXT))),
    CONSTRAINT time_capsules_cover_check CHECK ((cover = ANY (ARRAY['paper'::TEXT, 'blossom'::TEXT,
        'night'::TEXT]))),
    CONSTRAINT time_capsules_reveal_mode_check CHECK ((reveal_mode = ANY (ARRAY['secret'::TEXT,
        'countdown'::TEXT]))),
    CONSTRAINT time_capsules_state_check CHECK ((state = ANY (ARRAY['draft'::TEXT, 'ready'::TEXT,
        'sealed'::TEXT, 'cancelled'::TEXT, 'archived'::TEXT]))),
    CONSTRAINT time_capsules_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 160))),
    CONSTRAINT time_capsules_unlock_at_check CHECK (isfinite(unlock_at)),
    CONSTRAINT time_capsules_version_check CHECK ((version > 0)),
    CONSTRAINT time_capsules_pkey PRIMARY KEY (id)
);

-- ============================================================================
-- 11. travel_planner
-- ============================================================================

CREATE TABLE travel_planner.activities (
    id UUID NOT NULL,
    trip_id UUID NOT NULL,
    day_id UUID,
    "position" INTEGER NOT NULL,
    title TEXT NOT NULL,
    activity_type TEXT DEFAULT 'custom'::TEXT NOT NULL,
    status TEXT DEFAULT 'planned'::TEXT NOT NULL,
    time_zone TEXT,
    start_local TIMESTAMP WITHOUT TIME ZONE,
    start_at TIMESTAMP WITH TIME ZONE,
    start_offset_minutes SMALLINT,
    end_local TIMESTAMP WITHOUT TIME ZONE,
    end_at TIMESTAMP WITH TIME ZONE,
    end_offset_minutes SMALLINT,
    duration_minutes INTEGER,
    place_id UUID,
    legacy_stop_id UUID,
    notes TEXT DEFAULT ''::TEXT NOT NULL,
    estimated_cost NUMERIC(18, 2),
    estimated_currency TEXT,
    actual_time_note TEXT DEFAULT ''::TEXT NOT NULL,
    completion_note TEXT DEFAULT ''::TEXT NOT NULL,
    participants JSONB DEFAULT '[]'::JSONB NOT NULL,
    created_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    failed_sync_link UUID,
    CONSTRAINT activities_activity_type_check CHECK ((activity_type = ANY (ARRAY['place_visit'::TEXT,
        'food'::TEXT, 'transport'::TEXT, 'accommodation'::TEXT, 'entertainment'::TEXT, 'shopping'::TEXT,
        'free_time'::TEXT, 'custom'::TEXT]))),
    CONSTRAINT activities_actual_time_note_check CHECK ((length(actual_time_note) <= 200)),
    CONSTRAINT activities_check CHECK (((end_at IS NULL) OR (start_at IS NULL)
        OR (end_at > start_at))),
    CONSTRAINT activities_completion_note_check CHECK ((length(completion_note) <= 2000)),
    CONSTRAINT activities_duration_minutes_check CHECK (((duration_minutes IS NULL)
        OR (duration_minutes > 0))),
    CONSTRAINT activities_estimated_cost_check CHECK (((estimated_cost IS NULL)
        OR (estimated_cost >= (0)::NUMERIC))),
    CONSTRAINT activities_estimated_currency_check CHECK (((estimated_currency IS NULL)
        OR (estimated_currency ~ '^[A-Z]{3}$'::TEXT))),
    CONSTRAINT activities_notes_check CHECK ((length(notes) <= 4000)),
    CONSTRAINT activities_participants_check CHECK ((jsonb_typeof(participants) = 'array'::TEXT)),
    CONSTRAINT activities_position_check CHECK (("position" > 0)),
    CONSTRAINT activities_status_check CHECK ((status = ANY (ARRAY['idea'::TEXT, 'planned'::TEXT,
        'confirmed'::TEXT, 'in_progress'::TEXT, 'completed'::TEXT, 'skipped'::TEXT, 'cancelled'::TEXT]))),
    CONSTRAINT activities_time_zone_check CHECK (((time_zone IS NULL)
        OR ((length(btrim(time_zone)) >= 1) AND (length(btrim(time_zone)) <= 100)))),
    CONSTRAINT activities_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 200))),
    CONSTRAINT activities_pkey PRIMARY KEY (id)
);

CREATE TABLE travel_planner.activity_visit_links (
    activity_id UUID NOT NULL,
    visit_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT activity_visit_links_pkey PRIMARY KEY (activity_id, actor_id)
);

CREATE TABLE travel_planner.budget_lines (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    trip_id UUID NOT NULL,
    category TEXT NOT NULL,
    amount NUMERIC(18, 2) NOT NULL,
    currency TEXT NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    CONSTRAINT budget_lines_amount_check CHECK (((amount >= (0)::NUMERIC)
        AND (amount < 'Infinity'::NUMERIC))),
    CONSTRAINT budget_lines_category_check CHECK (((length(btrim(category)) >= 1)
        AND (length(btrim(category)) <= 80))),
    CONSTRAINT budget_lines_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT budget_lines_pkey PRIMARY KEY (id),
    CONSTRAINT budget_lines_trip_id_category_currency_key UNIQUE (trip_id, category, currency)
);

CREATE TABLE travel_planner.checklist_items (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    checklist_id UUID NOT NULL,
    title TEXT NOT NULL,
    category TEXT DEFAULT ''::TEXT NOT NULL,
    quantity INTEGER DEFAULT 1 NOT NULL,
    assignee_id UUID,
    due_date DATE,
    notes TEXT DEFAULT ''::TEXT NOT NULL,
    related_id UUID,
    is_done BOOLEAN DEFAULT FALSE NOT NULL,
    is_deleted BOOLEAN DEFAULT FALSE NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT checklist_items_category_check CHECK ((length(category) <= 80)),
    CONSTRAINT checklist_items_notes_check CHECK ((length(notes) <= 2000)),
    CONSTRAINT checklist_items_quantity_check CHECK ((quantity > 0)),
    CONSTRAINT checklist_items_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 160))),
    CONSTRAINT checklist_items_pkey PRIMARY KEY (id)
);

CREATE TABLE travel_planner.checklists (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    trip_id UUID NOT NULL,
    kind TEXT NOT NULL,
    title TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT checklists_kind_check CHECK ((kind = ANY (ARRAY['packing'::TEXT, 'preparation'::TEXT]))),
    CONSTRAINT checklists_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 120))),
    CONSTRAINT checklists_pkey PRIMARY KEY (id)
);

CREATE TABLE travel_planner.document_cleanup (
    object_key UUID NOT NULL,
    queued_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT document_cleanup_pkey PRIMARY KEY (object_key)
);

CREATE TABLE travel_planner.documents (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    trip_id UUID NOT NULL,
    service_id UUID,
    owner_id UUID NOT NULL,
    command_id UUID NOT NULL,
    object_key UUID DEFAULT gen_random_uuid() NOT NULL,
    file_name TEXT NOT NULL,
    mime TEXT NOT NULL,
    byte_size INTEGER NOT NULL,
    sha256 TEXT NOT NULL,
    is_ready BOOLEAN DEFAULT FALSE NOT NULL,
    shared_grant_id UUID,
    can_download BOOLEAN DEFAULT FALSE NOT NULL,
    version BIGINT DEFAULT 1 NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT documents_byte_size_check CHECK ((byte_size > 0)),
    CONSTRAINT documents_file_name_check CHECK ((((length(file_name) >= 1)
        AND (length(file_name) <= 160)) AND (file_name !~ '[[:cntrl:]]'::TEXT))),
    CONSTRAINT documents_mime_check CHECK ((mime = ANY (ARRAY['application/pdf'::TEXT, 'image/jpeg'::TEXT,
        'image/png'::TEXT, 'text/plain'::TEXT]))),
    CONSTRAINT documents_sha256_check CHECK ((sha256 ~ '^[a-f0-9]{64}$'::TEXT)),
    CONSTRAINT documents_pkey PRIMARY KEY (id),
    CONSTRAINT documents_object_key_key UNIQUE (object_key),
    CONSTRAINT documents_owner_id_command_id_key UNIQUE (owner_id, command_id)
);

CREATE TABLE travel_planner.export_requests (
    job_id UUID NOT NULL,
    trip_id UUID NOT NULL,
    CONSTRAINT export_requests_pkey PRIMARY KEY (job_id)
);

CREATE TABLE travel_planner.memory_links (
    trip_id UUID NOT NULL,
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    source_id UUID,
    linked_by UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT memory_links_pkey PRIMARY KEY (id),
    CONSTRAINT memory_links_trip_id_source_id_key UNIQUE (trip_id, source_id)
);

CREATE TABLE travel_planner.service_activities (
    service_id UUID NOT NULL,
    activity_id UUID NOT NULL,
    CONSTRAINT service_activities_pkey PRIMARY KEY (service_id, activity_id)
);

CREATE TABLE travel_planner.services (
    id UUID NOT NULL,
    trip_id UUID NOT NULL,
    kind TEXT NOT NULL,
    title TEXT NOT NULL,
    service_type TEXT NOT NULL,
    provider TEXT NOT NULL,
    status TEXT NOT NULL,
    booking_id UUID,
    departure TEXT NOT NULL,
    arrival TEXT NOT NULL,
    starts_local TEXT NOT NULL,
    ends_local TEXT NOT NULL,
    start_zone TEXT NOT NULL,
    end_zone TEXT NOT NULL,
    start_at TIMESTAMP WITH TIME ZONE,
    end_at TIMESTAMP WITH TIME ZONE,
    start_offset INTEGER,
    end_offset INTEGER,
    participants TEXT NOT NULL,
    estimate NUMERIC(18, 2),
    currency TEXT,
    notes TEXT NOT NULL,
    private_reference TEXT DEFAULT ''::TEXT NOT NULL,
    needs_provider_recheck BOOLEAN DEFAULT FALSE NOT NULL,
    created_by UUID NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT services_arrival_check CHECK ((length(arrival) <= 240)),
    CONSTRAINT services_check CHECK (((estimate IS NULL) OR (currency IS NOT NULL))),
    CONSTRAINT services_check1 CHECK (((kind <> 'booking'::TEXT) OR (booking_id IS NULL))),
    CONSTRAINT services_check2 CHECK ((end_at >= start_at)),
    CONSTRAINT services_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::TEXT)),
    CONSTRAINT services_departure_check CHECK ((length(departure) <= 240)),
    CONSTRAINT services_estimate_check CHECK (((estimate >= (0)::NUMERIC)
        AND (estimate < 'Infinity'::NUMERIC))),
    CONSTRAINT services_kind_check CHECK ((kind = ANY (ARRAY['transport'::TEXT, 'stay'::TEXT,
        'booking'::TEXT]))),
    CONSTRAINT services_notes_check CHECK ((length(notes) <= 2000)),
    CONSTRAINT services_participants_check CHECK ((participants = ANY (ARRAY['owner'::TEXT,
        'partner'::TEXT, 'both'::TEXT, 'unknown'::TEXT]))),
    CONSTRAINT services_private_reference_check CHECK ((length(private_reference) <= 200)),
    CONSTRAINT services_provider_check CHECK ((length(provider) <= 160)),
    CONSTRAINT services_service_type_check CHECK (((length(btrim(service_type)) >= 1)
        AND (length(btrim(service_type)) <= 80))),
    CONSTRAINT services_status_check CHECK ((status = ANY (ARRAY['planned'::TEXT, 'booked'::TEXT,
        'confirmed'::TEXT, 'used'::TEXT, 'cancelled'::TEXT]))),
    CONSTRAINT services_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 180))),
    CONSTRAINT services_pkey PRIMARY KEY (id)
);

CREATE TABLE travel_planner.trash_contents (
    item_id UUID NOT NULL,
    active_ids UUID[] NOT NULL,
    visible_refs UUID[] NOT NULL,
    CONSTRAINT trash_contents_pkey PRIMARY KEY (item_id)
);

CREATE TABLE travel_planner.trip_days (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    trip_id UUID NOT NULL,
    day_index INTEGER NOT NULL,
    calendar_date DATE,
    title TEXT DEFAULT ''::TEXT NOT NULL,
    notes TEXT DEFAULT ''::TEXT NOT NULL,
    time_zone TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT trip_days_day_index_check CHECK ((day_index > 0)),
    CONSTRAINT trip_days_notes_check CHECK ((length(notes) <= 4000)),
    CONSTRAINT trip_days_time_zone_check CHECK (((time_zone IS NULL)
        OR ((length(btrim(time_zone)) >= 1) AND (length(btrim(time_zone)) <= 100)))),
    CONSTRAINT trip_days_title_check CHECK ((length(title) <= 160)),
    CONSTRAINT trip_days_pkey PRIMARY KEY (id),
    CONSTRAINT trip_days_trip_id_day_index_key UNIQUE (trip_id, day_index)
);

CREATE TABLE travel_planner.trip_destinations (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    trip_id UUID NOT NULL,
    name TEXT NOT NULL,
    country TEXT DEFAULT ''::TEXT NOT NULL,
    region TEXT DEFAULT ''::TEXT NOT NULL,
    notes TEXT DEFAULT ''::TEXT NOT NULL,
    place_id UUID,
    "position" INTEGER NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT trip_destinations_country_check CHECK ((length(country) <= 100)),
    CONSTRAINT trip_destinations_name_check CHECK (((length(btrim(name)) >= 1)
        AND (length(btrim(name)) <= 160))),
    CONSTRAINT trip_destinations_notes_check CHECK ((length(notes) <= 2000)),
    CONSTRAINT trip_destinations_position_check CHECK (("position" > 0)),
    CONSTRAINT trip_destinations_region_check CHECK ((length(region) <= 120)),
    CONSTRAINT trip_destinations_pkey PRIMARY KEY (id)
);

CREATE TABLE travel_planner.trip_history (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    trip_id UUID NOT NULL,
    actor_id UUID NOT NULL,
    action TEXT NOT NULL,
    summary TEXT NOT NULL,
    details JSONB DEFAULT '{}'::JSONB NOT NULL,
    recorded_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT trip_history_action_check CHECK (((length(btrim(action)) >= 1)
        AND (length(btrim(action)) <= 80))),
    CONSTRAINT trip_history_details_check CHECK ((jsonb_typeof(details) = 'object'::TEXT)),
    CONSTRAINT trip_history_summary_check CHECK (((length(btrim(summary)) >= 1)
        AND (length(btrim(summary)) <= 400))),
    CONSTRAINT trip_history_pkey PRIMARY KEY (id)
);

CREATE TABLE travel_planner.trip_stops (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    trip_id UUID NOT NULL,
    place_id UUID NOT NULL,
    "position" INTEGER NOT NULL,
    notes TEXT DEFAULT ''::TEXT NOT NULL,
    CONSTRAINT trip_stops_notes_check CHECK ((length(notes) <= 4000)),
    CONSTRAINT trip_stops_position_check CHECK (("position" > 0)),
    CONSTRAINT trip_stops_pkey PRIMARY KEY (id),
    CONSTRAINT trip_stops_trip_id_position_key UNIQUE (trip_id, "position")
);

CREATE TABLE travel_planner.trips (
    id UUID NOT NULL,
    title TEXT NOT NULL,
    description TEXT DEFAULT ''::TEXT NOT NULL,
    trip_kind TEXT DEFAULT 'custom'::TEXT NOT NULL,
    status TEXT DEFAULT 'planning'::TEXT NOT NULL,
    date_certainty TEXT DEFAULT 'unknown'::TEXT NOT NULL,
    tentative_period TEXT DEFAULT ''::TEXT NOT NULL,
    start_date DATE,
    end_date DATE,
    time_zone TEXT DEFAULT 'Asia/Ho_Chi_Minh'::TEXT NOT NULL,
    main_currency TEXT,
    related_goal_id UUID,
    is_archived BOOLEAN DEFAULT FALSE NOT NULL,
    status_changed_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT trips_date_certainty_check CHECK ((date_certainty = ANY (ARRAY['unknown'::TEXT,
        'tentative'::TEXT, 'confirmed'::TEXT]))),
    CONSTRAINT trips_description_check CHECK ((length(description) <= 4000)),
    CONSTRAINT trips_main_currency_check CHECK (((main_currency IS NULL)
        OR (main_currency ~ '^[A-Z]{3}$'::TEXT))),
    CONSTRAINT trips_status_check CHECK ((status = ANY (ARRAY['dreaming'::TEXT, 'planning'::TEXT,
        'ready'::TEXT, 'in_progress'::TEXT, 'completed'::TEXT, 'cancelled'::TEXT]))),
    CONSTRAINT trips_tentative_period_check CHECK ((length(tentative_period) <= 120)),
    CONSTRAINT trips_time_zone_check CHECK (((length(btrim(time_zone)) >= 1)
        AND (length(btrim(time_zone)) <= 100))),
    CONSTRAINT trips_title_check CHECK (((length(btrim(title)) >= 1)
        AND (length(btrim(title)) <= 200))),
    CONSTRAINT trips_trip_kind_check CHECK ((trip_kind = ANY (ARRAY['day_trip'::TEXT, 'weekend'::TEXT,
        'domestic'::TEXT, 'international'::TEXT, 'multi_destination'::TEXT, 'dream'::TEXT,
        'flexible'::TEXT, 'custom'::TEXT]))),
    CONSTRAINT trips_valid_date_range CHECK (((start_date IS NULL)
        OR (end_date IS NULL) OR (end_date >= start_date))),
    CONSTRAINT trips_pkey PRIMARY KEY (id)
);
