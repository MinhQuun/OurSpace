-- Special Moments / Permissions

ALTER TABLE ONLY special_moments.backup_snapshots FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.collection_memberships FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.collections FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.deletion_requests FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.export_requests FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.letter_recipient_state FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.letter_revisions FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.love_letters FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.milestones FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.moment_perspectives FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.moments FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.reconnect_consents FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.secret_surprises FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.story_links FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.time_capsule_cancel_confirmations FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.time_capsule_collaborators FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.time_capsule_confirmations FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.time_capsule_items FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.time_capsule_recipients FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.time_capsule_snapshots FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY special_moments.time_capsules FORCE ROW LEVEL SECURITY;

ALTER TABLE special_moments.backup_snapshots ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.collection_memberships ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.collections ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.deletion_requests ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.export_requests ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.letter_recipient_state ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.letter_revisions ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.love_letters ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.milestones ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.moment_perspectives ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.moments ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.reconnect_consents ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.secret_surprises ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.story_links ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.time_capsule_cancel_confirmations ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.time_capsule_collaborators ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.time_capsule_confirmations ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.time_capsule_items ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.time_capsule_recipients ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.time_capsule_snapshots ENABLE ROW LEVEL SECURITY;

ALTER TABLE special_moments.time_capsules ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON FUNCTION app_internal.act_on_time_capsule(p_session_hash TEXT, p_id UUID, p_action
    TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.add_capsule_collaborator(p_session TEXT, p_command UUID,
    p_capsule UUID, p_collaborator UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.add_collection_moment(p_session TEXT, p_command UUID,
    p_collection UUID, p_moment UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.add_moment_perspective(p_session TEXT, p_command UUID, p_moment
    UUID, p_body TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.available_time_capsules(p_session_hash TEXT, p_id UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.available_time_capsules(p_session_hash TEXT, p_id UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.cancel_letter(p_session TEXT, p_command UUID, p_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.cancel_secret_surprise(p_session_hash TEXT, p_id UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.cancel_secret_surprise(p_session_hash TEXT, p_id UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.confirm_capsule(p_session TEXT, p_command UUID, p_capsule UUID,
    p_revision BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.create_capsule_draft(p_session TEXT, p_command UUID, p_id UUID,
    p_title TEXT, p_unlock_at TIMESTAMP WITH TIME ZONE, p_timezone TEXT, p_reveal_mode TEXT,
    p_anniversary UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.create_collection(p_session TEXT, p_command UUID, p_id UUID,
    p_title TEXT, p_description TEXT, p_shared BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.create_letter(p_session TEXT, p_command UUID, p_id UUID, p_title
    TEXT, p_body TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.create_milestone(p_session TEXT, p_command UUID, p_id UUID,
    p_title TEXT, p_description TEXT, p_occurred_on DATE, p_anniversary UUID, p_shared BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.create_moment(p_session TEXT, p_command UUID, p_id UUID, p_title
    TEXT, p_body TEXT, p_occurred_on DATE, p_occurred_time TIME WITHOUT TIME ZONE, p_timezone TEXT,
    p_state TEXT, p_shared BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.fill_capsule_snapshot_hash() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_capsule_snapshot_row() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_delivered_letter() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_letter_revision() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_time_capsule_snapshot() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_collection_moments(p_session TEXT, p_collection UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_collections(p_session TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_letters(p_session TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_milestones(p_session TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_moment_perspectives(p_session TEXT, p_moment UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_moments(p_session TEXT, p_include_archived BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_my_capsules(p_session TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_secret_surprises(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_secret_surprises(p_session_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.m08_apply_trash_transition() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_archive_capsule(h TEXT, cmd UUID, target UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_audit(p_actor UUID, p_command UUID, p_action TEXT,
    p_resource UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_backup_create(p_session TEXT, p_command UUID, p_scope TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_can_edit(p_session TEXT, p_resource UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_can_read_moment(p_session TEXT, p_moment UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_cancellation_cards(h TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_capsule_action_locked(p_session_hash TEXT, p_id UUID,
    p_action TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_capsule_choices(h TEXT, target UUID, term TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_capsule_inbox(h TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_capsule_layout(h TEXT, cmd UUID, target UUID, revision
    BIGINT, design TEXT, first_pos INTEGER, second_pos INTEGER) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_capsule_notices() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_capsule_plan(p_session TEXT, p_capsule UUID, p_revision
    BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_capsule_space(p_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_capsule_writable(p_session TEXT, p_capsule UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_capture_cover() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_change_capsule(h TEXT, cmd UUID, target UUID, revision
    BIGINT, op TEXT, data JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_change_link(h TEXT, cmd UUID, p_id UUID, k TEXT, source UUID,
    attach BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_check_live_transition() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_check_seal_members() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_checked_capsule(h TEXT, target UUID, op TEXT, verified JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_compose(p_session TEXT, p_command UUID, p_id UUID, p_title
    TEXT, p_body TEXT, p_previous UUID, p_anniversary UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_context(p_session TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_decide_cancellation(h TEXT, cmd UUID, target UUID,
    expected_space UUID, expected_revision BIGINT, expected_request UUID, approve BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_deletion_media(h TEXT, term TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_deletion_status(h TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_deletion_transition() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_deliver_letter(p_id UUID, p_version BIGINT, p_event UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_edit_milestone(p_session TEXT, p_command UUID, p_id UUID,
    p_title TEXT, p_description TEXT, p_state TEXT, p_expected_version BIGINT, p_day DATE, p_source
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_enqueue_letter() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_enqueue_surprise() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_export_create(p_session TEXT, p_command UUID, p_scope TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_export_index(doc JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_export_view(p_session TEXT, p_scope TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_followup_guard() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_guard_capsule_child() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_guard_capsule_cover() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_interaction_source_visible(h TEXT, target UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_letter_action(p_session TEXT, p_command UUID, p_id UUID,
    p_action TEXT, p_recipient UUID, p_version BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_letter_body_guard() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_letter_notices() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_link_target(h TEXT, p_id UUID, k TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_list_backups(p_session TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_list_exports(p_session TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_list_trash(p_session TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_lock_access(p_session TEXT, p_id UUID, p_edit BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_lock_pair(p_space UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_mailbox(h TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_media_source(p_session TEXT, p_media UUID, p_kind TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_member_space(p_actor UUID, p_partner UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_new_pair(p_origin UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_notify(p_recipient UUID, p_space UUID, p_type TEXT, p_source
    UUID, p_title TEXT, p_link TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_now() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_open_asset(p_session TEXT, p_capsule UUID, p_position
    INTEGER) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_open_plan(h TEXT, target UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_partner(p_actor UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_pending_resume(p_session TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_personal_history(h TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_picker(h TEXT, p_id UUID, k TEXT, term TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_plan_surprise(h TEXT, cmd UUID, p_id UUID, v BIGINT, p_state
    TEXT, subject TEXT, message TEXT, notes TEXT, recipient UUID, anniversary UUID, due TIMESTAMP
    WITH TIME ZONE, ZONE TEXT, mode TEXT, teaser TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_purge_trash(p_session TEXT, p_command UUID, p_trash UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_read_export(p_session TEXT, p_job UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_read_mail(h TEXT, cmd UUID, p_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_request_deletion(h TEXT, cmd UUID, media UUID, confirmed
    BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_restore_backup(p_session TEXT, p_command UUID, p_snapshot
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_restore_trash(p_session TEXT, p_command UUID, p_trash UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_resume_item(p_session TEXT, p_command UUID, p_id UUID,
    p_revision BIGINT, p_target UUID, p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_reveal_due(p_id UUID, v BIGINT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_reveal_policy(p_space UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_review_capsule(h TEXT, target UUID, revision BIGINT,
    signature UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_role(p_session TEXT, p_resource UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_run_letters(p_author UUID, p_only UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_run_surprises() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_schedule_capsule() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_schedule_letter(p_session TEXT, p_command UUID, p_id UUID,
    p_recipient UUID, p_scheduled_at TIMESTAMP WITH TIME ZONE, p_timezone TEXT, p_version BIGINT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_seal_verified(p_session TEXT, p_command UUID, p_capsule UUID,
    p_confirmed BOOLEAN, p_revision BIGINT, p_plan JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_share_moment(p_session TEXT, p_command UUID, p_id UUID,
    p_expected BIGINT, p_role TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_source_rows(h TEXT, k TEXT, requested UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_standard_resource_owner(p_session TEXT, p_resource UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_story_links(h TEXT, p_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_surprise_action(h TEXT, cmd UUID, p_id UUID, v BIGINT, op
    TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_surprise_inbox(h TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_surprise_notices() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_surprise_page(h TEXT, p_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_timeline(p_session TEXT, p_day DATE, p_after UUID, p_query
    TEXT, p_month TEXT, p_kind TEXT, p_ascending BOOLEAN, p_detail UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_trash_resource(p_session TEXT, p_command UUID, p_resource
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_validate_delivery_grant() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.m08_write_perspective(p_session TEXT, p_command UUID, p_moment
    UUID, p_body TEXT, p_expected BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.open_letter(p_session TEXT, p_command UUID, p_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.process_due_letters(p_session TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_my_capsule(p_session TEXT, p_capsule UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_secret_surprise(p_session_hash TEXT, p_id UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_secret_surprise(p_session_hash TEXT, p_id UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.register_secret_surprise(p_session_hash TEXT, p_command UUID,
    p_id UUID, p_recipient UUID, p_anniversary UUID, p_title TEXT, p_content TEXT, p_reveal_at
    TIMESTAMP WITH TIME ZONE, p_timezone TEXT, p_mode TEXT, p_teaser TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.register_secret_surprise(p_session_hash TEXT, p_command UUID,
    p_id UUID, p_recipient UUID, p_anniversary UUID, p_title TEXT, p_content TEXT, p_reveal_at
    TIMESTAMP WITH TIME ZONE, p_timezone TEXT, p_mode TEXT, p_teaser TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.register_time_capsule(p_session_hash TEXT, p_command UUID,
    p_recipient UUID, p_anniversary UUID, p_title TEXT, p_content TEXT, p_unlock_at TIMESTAMP WITH
    TIME ZONE, p_timezone TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.register_time_capsule(p_session_hash TEXT, p_command UUID,
    p_recipient UUID, p_anniversary UUID, p_title TEXT, p_content TEXT, p_unlock_at TIMESTAMP WITH
    TIME ZONE, p_timezone TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.remove_capsule_item(p_session TEXT, p_command UUID, p_capsule
    UUID, p_position INTEGER) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.remove_collection_moment(p_session TEXT, p_command UUID,
    p_collection UUID, p_moment UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.schedule_letter(p_session TEXT, p_command UUID, p_id UUID,
    p_recipient UUID, p_scheduled_at TIMESTAMP WITH TIME ZONE, p_timezone TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.seal_time_capsule(p_session TEXT, p_command UUID, p_capsule UUID,
    p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.set_capsule_item(p_session TEXT, p_command UUID, p_capsule UUID,
    p_position INTEGER, p_kind TEXT, p_text TEXT, p_media UUID, p_link TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.set_capsule_recipients(p_session TEXT, p_command UUID, p_capsule
    UUID, p_recipients UUID[]) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_capsule_draft(p_session TEXT, p_command UUID, p_id UUID,
    p_title TEXT, p_unlock_at TIMESTAMP WITH TIME ZONE, p_timezone TEXT, p_reveal_mode TEXT,
    p_expected_version BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_letter(p_session TEXT, p_command UUID, p_id UUID, p_title
    TEXT, p_body TEXT, p_expected_version BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_milestone(p_session TEXT, p_command UUID, p_id UUID,
    p_title TEXT, p_description TEXT, p_state TEXT, p_expected_version BIGINT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_moment(p_session TEXT, p_command UUID, p_id UUID, p_title
    TEXT, p_body TEXT, p_occurred_on DATE, p_occurred_time TIME WITHOUT TIME ZONE, p_timezone TEXT,
    p_state TEXT, p_expected_version BIGINT) FROM PUBLIC;
