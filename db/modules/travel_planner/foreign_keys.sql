-- Travel Planner / Foreign Keys

ALTER TABLE ONLY travel_planner.activities
    ADD CONSTRAINT activities_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY travel_planner.activities
    ADD CONSTRAINT activities_day_id_fkey FOREIGN KEY (day_id) REFERENCES travel_planner.trip_days(
        id) ON DELETE SET NULL;

ALTER TABLE ONLY travel_planner.activities
    ADD CONSTRAINT activities_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);

ALTER TABLE ONLY travel_planner.activities
    ADD CONSTRAINT activities_legacy_stop_id_fkey FOREIGN KEY (legacy_stop_id)
        REFERENCES travel_planner.trip_stops(id) ON DELETE SET NULL;

ALTER TABLE ONLY travel_planner.activities
    ADD CONSTRAINT activities_place_id_fkey FOREIGN KEY (place_id)
        REFERENCES food_places.places(id);

ALTER TABLE ONLY travel_planner.activities
    ADD CONSTRAINT activities_trip_id_fkey FOREIGN KEY (trip_id) REFERENCES travel_planner.trips(id)
        ON DELETE CASCADE;

ALTER TABLE ONLY travel_planner.activity_visit_links
    ADD CONSTRAINT activity_visit_links_activity_id_fkey FOREIGN KEY (activity_id)
        REFERENCES travel_planner.activities(id);

ALTER TABLE ONLY travel_planner.activity_visit_links
    ADD CONSTRAINT activity_visit_links_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY travel_planner.activity_visit_links
    ADD CONSTRAINT activity_visit_links_visit_id_fkey FOREIGN KEY (visit_id)
        REFERENCES food_places.visits(id);

ALTER TABLE ONLY travel_planner.budget_lines
    ADD CONSTRAINT budget_lines_trip_id_fkey FOREIGN KEY (trip_id)
        REFERENCES travel_planner.trips(id);

ALTER TABLE ONLY travel_planner.checklist_items
    ADD CONSTRAINT checklist_items_assignee_id_fkey FOREIGN KEY (assignee_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY travel_planner.checklist_items
    ADD CONSTRAINT checklist_items_checklist_id_fkey FOREIGN KEY (checklist_id)
        REFERENCES travel_planner.checklists(id);

ALTER TABLE ONLY travel_planner.checklist_items
    ADD CONSTRAINT checklist_items_related_id_fkey FOREIGN KEY (related_id)
        REFERENCES account_platform.resources(id);

ALTER TABLE ONLY travel_planner.checklists
    ADD CONSTRAINT checklists_trip_id_fkey FOREIGN KEY (trip_id) REFERENCES travel_planner.trips(id);

ALTER TABLE ONLY travel_planner.documents
    ADD CONSTRAINT documents_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES account_platform.accounts
        (id);

ALTER TABLE ONLY travel_planner.documents
    ADD CONSTRAINT documents_service_id_fkey FOREIGN KEY (service_id)
        REFERENCES travel_planner.services(id);

ALTER TABLE ONLY travel_planner.documents
    ADD CONSTRAINT documents_shared_grant_id_fkey FOREIGN KEY (shared_grant_id)
        REFERENCES account_platform.resource_grants(id);

ALTER TABLE ONLY travel_planner.documents
    ADD CONSTRAINT documents_trip_id_fkey FOREIGN KEY (trip_id) REFERENCES travel_planner.trips(id);

ALTER TABLE ONLY travel_planner.export_requests
    ADD CONSTRAINT export_requests_job_id_fkey FOREIGN KEY (job_id)
        REFERENCES account_platform.export_jobs(id);

ALTER TABLE ONLY travel_planner.export_requests
    ADD CONSTRAINT export_requests_trip_id_fkey FOREIGN KEY (trip_id)
        REFERENCES travel_planner.trips(id);

ALTER TABLE ONLY travel_planner.memory_links
    ADD CONSTRAINT memory_links_linked_by_fkey FOREIGN KEY (linked_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY travel_planner.memory_links
    ADD CONSTRAINT memory_links_source_id_fkey FOREIGN KEY (source_id)
        REFERENCES account_platform.resources(id) ON DELETE SET NULL;

ALTER TABLE ONLY travel_planner.memory_links
    ADD CONSTRAINT memory_links_trip_id_fkey FOREIGN KEY (trip_id)
        REFERENCES travel_planner.trips(id);

ALTER TABLE ONLY travel_planner.service_activities
    ADD CONSTRAINT service_activities_activity_id_fkey FOREIGN KEY (activity_id)
        REFERENCES travel_planner.activities(id);

ALTER TABLE ONLY travel_planner.service_activities
    ADD CONSTRAINT service_activities_service_id_fkey FOREIGN KEY (service_id)
        REFERENCES travel_planner.services(id);

ALTER TABLE ONLY travel_planner.services
    ADD CONSTRAINT services_booking_id_fkey FOREIGN KEY (booking_id)
        REFERENCES travel_planner.services(id);

ALTER TABLE ONLY travel_planner.services
    ADD CONSTRAINT services_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY travel_planner.services
    ADD CONSTRAINT services_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);

ALTER TABLE ONLY travel_planner.services
    ADD CONSTRAINT services_trip_id_fkey FOREIGN KEY (trip_id) REFERENCES travel_planner.trips(id);

ALTER TABLE ONLY travel_planner.trash_contents
    ADD CONSTRAINT trash_contents_item_id_fkey FOREIGN KEY (item_id)
        REFERENCES account_platform.trashed_items(id);

ALTER TABLE ONLY travel_planner.trip_days
    ADD CONSTRAINT trip_days_trip_id_fkey FOREIGN KEY (trip_id) REFERENCES travel_planner.trips(id)
        ON DELETE CASCADE;

ALTER TABLE ONLY travel_planner.trip_destinations
    ADD CONSTRAINT trip_destinations_place_id_fkey FOREIGN KEY (place_id)
        REFERENCES food_places.places(id);

ALTER TABLE ONLY travel_planner.trip_destinations
    ADD CONSTRAINT trip_destinations_trip_id_fkey FOREIGN KEY (trip_id)
        REFERENCES travel_planner.trips(id) ON DELETE CASCADE;

ALTER TABLE ONLY travel_planner.trip_history
    ADD CONSTRAINT trip_history_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY travel_planner.trip_history
    ADD CONSTRAINT trip_history_trip_id_fkey FOREIGN KEY (trip_id)
        REFERENCES travel_planner.trips(id) ON DELETE CASCADE;

ALTER TABLE ONLY travel_planner.trip_stops
    ADD CONSTRAINT trip_stops_place_id_fkey FOREIGN KEY (place_id)
        REFERENCES food_places.places(id);

ALTER TABLE ONLY travel_planner.trip_stops
    ADD CONSTRAINT trip_stops_trip_id_fkey FOREIGN KEY (trip_id) REFERENCES travel_planner.trips(id);

ALTER TABLE ONLY travel_planner.trips
    ADD CONSTRAINT trips_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);

ALTER TABLE ONLY travel_planner.trips
    ADD CONSTRAINT trips_related_goal_id_fkey FOREIGN KEY (related_goal_id)
        REFERENCES account_platform.resources(id);
