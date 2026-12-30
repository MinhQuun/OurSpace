-- Bucket List / Permissions

ALTER TABLE ONLY bucket_list.pins FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.goals FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.items FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.tasks FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.achievements FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.calendar_links FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.contributor_scopes FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.export_requests FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.goal_confirmations FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.goal_sources FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.goal_wishes FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.history FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.memberships FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.milestones FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.task_assignees FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY bucket_list.trash_contents FORCE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.achievements ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.calendar_links ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.contributor_scopes ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.export_requests ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.goal_confirmations ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.goal_sources ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.goal_wishes ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.goals ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.history ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.items ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.memberships ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.milestones ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.pins ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.task_assignees ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.tasks ENABLE ROW LEVEL SECURITY;

ALTER TABLE bucket_list.trash_contents ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON FUNCTION app_internal.apply_bucket_trash_transition()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_bucket_list(h TEXT, q JSONB)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_bucket_list(h TEXT, q JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.write_bucket_list(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.write_bucket_list(h TEXT, cmd UUID, q JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.write_bucket_list_0354(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.attach_wish(h TEXT, actor UUID, target UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.board(h TEXT, target UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.board_options(h TEXT, k TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.board_pin(h TEXT, p bucket_list.pins)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.board_source(h TEXT, k TEXT, src UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.calendar_date(goal_key UUID, milestone_key UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.calendar_projection(h TEXT, goal_key UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.change_achievement(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.change_board(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.change_goal(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.change_goal_work(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.change_item(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.change_members(h TEXT, target UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.change_wish_or_collection(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.change_without_calendar(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.change_without_pins(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.change_without_recovery(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.check_goal_person(target UUID, owner_id UUID, person UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.contributor_grant(resource UUID, person UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.export_direct(h TEXT, item_key UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.export_payload(h TEXT, job UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.goal_checklist(g bucket_list.goals)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.goal_confirmations_json(g bucket_list.goals)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.goal_person_allowed(target UUID, owner_id UUID, person UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.goal_ready(h TEXT, g bucket_list.goals)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.goal_view(h TEXT, g bucket_list.goals)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.has_linked_module(h TEXT, item_key UUID, mod TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.has_missing_after_restore(h TEXT, target UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.hide_revoked_assignments() FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.insights(h TEXT, q JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.item_access_info(h TEXT, target UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.item_achievements(h TEXT, target UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.item_is_shared(target UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.item_matches_search(h TEXT, actor UUID, i bucket_list.items, r
    account_platform.resources, q JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.linked_progress(h TEXT, g bucket_list.goals)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.list_export_jobs(h TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.project_item(h TEXT, entry JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.project_without_calendar(h TEXT, entry JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.project_without_pins(h TEXT, entry JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.project_without_recovery(h TEXT, entry JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.purge_item(item_key UUID, actor UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.push_calendar_date(h TEXT, goal_key UUID, milestone_key UUID,
    expected BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.read_items(h TEXT, q JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.require_item_access(h TEXT, target UUID, need TEXT, revision
    BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.sanitize_export_item(entry JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.search_items(h TEXT, q JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.strip_export_accounts(payload JSONB, field_name TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.sync_assignment_notices() FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.task_json(h TEXT, t bucket_list.tasks)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.trash_item(h TEXT, actor UUID, target UUID, rev BIGINT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.unlink_pin(h TEXT, p bucket_list.pins)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.validate_goal(g bucket_list.goals)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION bucket_list.visible_refs(h TEXT, item_key UUID)
    FROM PUBLIC;
