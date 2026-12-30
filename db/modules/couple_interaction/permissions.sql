-- Couple Interaction / Permissions

ALTER TABLE ONLY couple_interaction.comments FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_interaction.activity_events FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_interaction.audit_events FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_interaction.backup_snapshots FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_interaction.comment_mentions FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_interaction.comment_revisions FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_interaction.export_requests FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_interaction.notification_refs FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_interaction.reaction_types FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_interaction.reactions FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_interaction.source_capabilities FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY couple_interaction.target_settings FORCE ROW LEVEL SECURITY;

ALTER TABLE couple_interaction.activity_events ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_interaction.audit_events ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_interaction.backup_snapshots ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_interaction.comment_mentions ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_interaction.comment_revisions ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_interaction.comments
ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_interaction.export_requests ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_interaction.notification_refs ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_interaction.reaction_types ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_interaction.reactions ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_interaction.source_capabilities ENABLE ROW LEVEL SECURITY;

ALTER TABLE couple_interaction.target_settings ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON FUNCTION app_internal.m09_account_can_read_resource(p_actor UUID, p_resource UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_active_partner(p_actor UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_activity_feed(p_session_hash TEXT, p_cursor_occurred_at
    TIMESTAMP WITH TIME ZONE, p_cursor_id UUID, p_limit INTEGER, p_source_module TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_actor_active_in_resource_space(p_actor UUID, p_owner UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_apply_trash_transition() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_audit(p_actor UUID, p_command UUID, p_module TEXT,
    p_target_type TEXT, p_target_id UUID, p_entity_id UUID, p_action TEXT, p_prev_ver BIGINT,
    p_curr_ver BIGINT, p_perm_snapshot JSONB, p_result TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_backup_create(p_session_hash TEXT, p_command UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_now() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_comment_json(p_viewer UUID, p_comment couple_interaction.comments
) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_create_comment(p_session_hash TEXT, p_command UUID, p_module
    TEXT, p_target_type TEXT, p_target_id UUID, p_body TEXT, p_reply_to_comment_id UUID,
    p_mentioned_account_ids UUID[]) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.m09_create_comment(p_session_hash TEXT, p_command UUID, p_module
    TEXT, p_target_type TEXT, p_target_id UUID, p_body TEXT, p_reply_to_comment_id UUID,
    p_mentioned_account_ids UUID[]) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.m09_create_comment_0409(p_session_hash TEXT, p_command UUID,
    p_module TEXT, p_target_type TEXT, p_target_id UUID, p_body TEXT, p_reply_to_comment_id UUID,
    p_mentioned_account_ids UUID[]) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_create_export(p_session_hash TEXT, p_command UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_delete_comment(p_session_hash TEXT, p_command UUID,
    p_comment_id UUID, p_expected_version BIGINT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.m09_delete_comment(p_session_hash TEXT, p_command UUID,
    p_comment_id UUID, p_expected_version BIGINT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.m09_delete_comment_0413(p_session_hash TEXT, p_command UUID,
    p_comment_id UUID, p_expected_version BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_dispatch_notifications(p_limit INTEGER)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_display_name(p_viewer UUID, p_subject UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_edit_comment(p_session_hash TEXT, p_command UUID,
    p_comment_id UUID, p_expected_version BIGINT, p_new_body TEXT, p_mentioned_account_ids UUID[])
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.m09_edit_comment(p_session_hash TEXT, p_command UUID,
    p_comment_id UUID, p_expected_version BIGINT, p_new_body TEXT, p_mentioned_account_ids UUID[])
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.m09_edit_comment_0409(p_session_hash TEXT, p_command UUID,
    p_comment_id UUID, p_expected_version BIGINT, p_new_body TEXT, p_mentioned_account_ids UUID[])
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_export_view(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_guard_append_only() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_guard_reaction_types() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_is_quiet_hours(p_account_id UUID, p_at TIMESTAMP WITH TIME
    ZONE) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_list_backups(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_list_comments(p_session_hash TEXT, p_module TEXT,
    p_target_type TEXT, p_target_id UUID, p_cursor_created_at TIMESTAMP WITH TIME ZONE, p_cursor_id
    UUID, p_limit INTEGER) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_list_exports(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_list_reactions(p_session_hash TEXT, p_module TEXT,
    p_target_type TEXT, p_target_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_list_trash(p_session_hash TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_lock_target_space(p_session_hash TEXT, p_module TEXT,
    p_target_type TEXT, p_target_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_m08_capsule_visible_for_account(p_actor UUID, p_capsule_id
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_mention_candidates(p_session_hash TEXT, p_module TEXT,
    p_target_type TEXT, p_target_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_notification_visible(p_session_hash TEXT, p_notification_id
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_read_export(p_session_hash TEXT, p_job_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_read_history(p_session_hash TEXT, p_module TEXT,
    p_target_type TEXT, p_target_id UUID, p_comment_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_read_target_policy(p_session_hash TEXT, p_module TEXT,
    p_target_type TEXT, p_target_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_resolve_notification_link(p_session_hash TEXT,
    p_notification_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_resolve_target(p_session_hash TEXT, p_module TEXT,
    p_target_type TEXT, p_target_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_resolve_target_for_account(p_actor UUID, p_session_hash TEXT,
    p_module TEXT, p_target_type TEXT, p_target_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_resolve_target_for_account_0413(p_actor UUID, p_session_hash
    TEXT, p_module TEXT, p_target_type TEXT, p_target_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_resource_space_active(p_actor UUID, p_owner UUID, p_module
    TEXT, p_target_type TEXT, p_target_id UUID, p_lock BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_restore_backup(p_session_hash TEXT, p_command UUID,
    p_snapshot_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_restore_comment(p_session_hash TEXT, p_command UUID,
    p_trash_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_search_comments(p_session_hash TEXT, p_query TEXT,
    p_source_module TEXT, p_author_id UUID, p_date_from DATE, p_date_to DATE, p_cursor_created_at
    TIMESTAMP WITH TIME ZONE, p_cursor_id UUID, p_limit INTEGER) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_set_reaction(p_session_hash TEXT, p_command UUID, p_module
    TEXT, p_target_type TEXT, p_target_id UUID, p_reaction_type TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.m09_set_reaction(p_session_hash TEXT, p_command UUID, p_module
    TEXT, p_target_type TEXT, p_target_id UUID, p_reaction_type TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.m09_set_reaction_0408(p_session_hash TEXT, p_command UUID,
    p_module TEXT, p_target_type TEXT, p_target_id UUID, p_reaction_type TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_set_source_capability(p_session_hash TEXT, p_command UUID,
    p_module TEXT, p_target_type TEXT, p_target_id UUID, p_grantee_id UUID, p_can_react BOOLEAN,
    p_can_comment BOOLEAN, p_expected_version BIGINT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.m09_set_source_capability(p_session_hash TEXT, p_command UUID,
    p_module TEXT, p_target_type TEXT, p_target_id UUID, p_grantee_id UUID, p_can_react BOOLEAN,
    p_can_comment BOOLEAN, p_expected_version BIGINT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.m09_set_source_capability_0407(p_session_hash TEXT, p_command
    UUID, p_module TEXT, p_target_type TEXT, p_target_id UUID, p_grantee_id UUID, p_can_react
    BOOLEAN, p_can_comment BOOLEAN, p_expected_version BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_set_target_mode(p_session_hash TEXT, p_command UUID,
    p_module TEXT, p_target_type TEXT, p_target_id UUID, p_mode TEXT, p_expected_version BIGINT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.m09_set_target_mode(p_session_hash TEXT, p_command UUID, p_module
    TEXT, p_target_type TEXT, p_target_id UUID, p_mode TEXT, p_expected_version BIGINT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.m09_set_target_mode_0407(p_session_hash TEXT, p_command UUID,
    p_module TEXT, p_target_type TEXT, p_target_id UUID, p_mode TEXT, p_expected_version BIGINT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m09_target_extra_acl(p_actor UUID, p_module TEXT, p_target_type
    TEXT, p_target_id UUID) FROM PUBLIC;
