-- Travel Planner / Permissions

ALTER TABLE ONLY travel_planner.activities FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.documents FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.trips FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.services FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.activity_visit_links FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.budget_lines FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.checklist_items FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.checklists FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.document_cleanup FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.export_requests FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.memory_links FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.service_activities FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.trash_contents FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.trip_days FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.trip_destinations FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.trip_history FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY travel_planner.trip_stops FORCE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.activities ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.activity_visit_links ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.budget_lines ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.checklist_items ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.checklists ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.document_cleanup ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.documents ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.export_requests ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.memory_links ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.service_activities ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.services ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.trash_contents ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.trip_days ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.trip_destinations ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.trip_history ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.trip_stops ENABLE ROW LEVEL SECURITY;

ALTER TABLE travel_planner.trips ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON FUNCTION app_internal.apply_trip_trash_transition() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_travel_planner(h TEXT, q JSONB)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_travel_planner(h TEXT, q JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_travel_planner_0341(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_travel_planner_0342(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_travel_planner_0343(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_travel_planner_0344(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_travel_planner_0345(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_travel_planner_0346(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.trip_document(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.trip_document(h TEXT, cmd UUID, q JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.trip_trash_manifest_valid(p_item_id UUID, p_trip_id UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_travel_planner(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.write_travel_planner(h TEXT, cmd UUID, q JSONB) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.write_travel_planner_0341(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_travel_planner_0342(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_travel_planner_0343(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_travel_planner_0344(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_travel_planner_0345(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_travel_planner_0346(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_travel_planner_0347(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.activity_card(h TEXT, a travel_planner.activities)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.activity_card_0342(h TEXT, a travel_planner.activities)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.add_place_stop(h TEXT, trip UUID, place UUID, note TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.change_itinerary(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.change_memory(h TEXT, actor UUID, trip UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.change_preparation(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.change_service(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.change_source(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.change_trip(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.create_travel_book(h TEXT, trip UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.document_visible(h TEXT, d travel_planner.documents, download
    BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.duplicate_trip(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.event_schedule(a travel_planner.activities)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.expense_targets(h TEXT, trip UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.expense_targets_0344(h TEXT, trip UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.export_trip(h TEXT, job UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.link_options(h TEXT, target UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.log_history(p_trip UUID, p_actor UUID, p_action TEXT,
    p_summary TEXT, p_details JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.purge_trip(trip UUID, actor UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.read_itinerary(h TEXT, p_trip UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.read_place_options(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.read_preparation(h TEXT, trip UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.read_services(h TEXT, trip UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.read_trips(h TEXT, q JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.recap(h TEXT, trip UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.recap_diaries(h TEXT, trip UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.recap_media(h TEXT, trip UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.recap_visits(h TEXT, trip UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.reorder_destinations(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.require_trip_access(h TEXT, target UUID, need TEXT, revision
    BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.save_activity(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.save_trip(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.service_time(local_value TEXT, ZONE TEXT, utc_offset INTEGER)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.shift_day() FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.shift_instant(wall TIMESTAMP WITHOUT TIME ZONE, ZONE TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.sync_all_trip_children_grants(p_trip UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.sync_changes(h TEXT, actor UUID, trip UUID, previous JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.sync_child_grants_from_trip(p_trip UUID, p_child UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.trash_trip(h TEXT, actor UUID, trip UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.trip_access_info(h TEXT, target UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.trip_budget(h TEXT, trip UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.trip_card(h TEXT, t travel_planner.trips)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.trip_library(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.trip_refs(h TEXT, trip UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.trip_reschedule_preview(h TEXT, p_trip UUID, p_new_start DATE,
    p_new_end DATE) FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.trip_reschedule_preview_0341(h TEXT, p_trip UUID, p_new_start
    DATE, p_new_end DATE) FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.validate_timezone(tz TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION travel_planner.visible_visits(h TEXT, trip UUID)
    FROM PUBLIC;
