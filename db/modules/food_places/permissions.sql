-- Food Places / Permissions

ALTER TABLE ONLY food_places.places FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.date_plans FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.visits FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.collection_entries FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.collections FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.date_plan_participants FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.diary_links FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.dish_preferences FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.dish_reviews FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.dishes FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.missing_media_references FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.place_covers FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.place_preferences FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.portability_sections FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.visit_items FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.visit_participants FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.visit_review_revisions FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY food_places.visit_reviews FORCE ROW LEVEL SECURITY;

ALTER TABLE food_places.collection_entries ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.collections ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.date_plan_participants ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.date_plans ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.diary_links ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.dish_preferences ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.dish_reviews ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.dishes ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.missing_media_references ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.place_covers ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.place_preferences ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.places ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.portability_sections ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.visit_items ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.visit_participants ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.visit_review_revisions ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.visit_reviews ENABLE ROW LEVEL SECURITY;

ALTER TABLE food_places.visits ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON FUNCTION app_internal.apply_food_places_trash_transition()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_food_places(h TEXT, q JSONB)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_food_places(h TEXT, q JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_food_places_base(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.read_food_places_reviews(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_food_places(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.write_food_places(h TEXT, cmd UUID, q JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.write_food_places_base(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_food_places_integrations(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_food_places_menu(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_food_places_references(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_food_places_reviews(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.write_food_places_trash(h TEXT, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.access_info(h TEXT, target UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.cancel_linked_event(h TEXT, cmd UUID, p_event UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.change_collection(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.change_menu(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.change_place(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.change_plan(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.change_portability(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.change_references(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.change_review(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.change_visit(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.coordinate_pair(raw TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.detach_plan_link(h TEXT, actor UUID, cmd UUID, p_link UUID)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.discover(h TEXT, q JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.export_row(h TEXT, t TEXT, row_data JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.goal_visits(h TEXT, g bucket_list.goals)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.lifecycle_plan(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.overview(h TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.place_card(h TEXT, p food_places.places)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.plan_card(h TEXT, p food_places.date_plans)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.portability_jobs(h TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.portable_section(h TEXT, scope TEXT, for_export BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.read_collections(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.read_export(h TEXT, job UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.read_integrations(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.read_menu(h TEXT, q JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.read_plans(h TEXT, q JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.read_references(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.read_references_base(h TEXT, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.read_reviews(h TEXT, q JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.read_visits(h TEXT, q JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.require_access(h TEXT, target UUID, expected_kind TEXT, need TEXT,
    revision BIGINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.restore_section(h TEXT, payload JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.save_place(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.save_plan(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.save_visit(h TEXT, actor UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.schedule_plan(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.sync_plan_event(h TEXT, actor UUID, cmd UUID, q JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.trash_impact(h TEXT, target UUID, target_kind TEXT)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION food_places.visit_card(h TEXT, v food_places.visits)
    FROM PUBLIC;
