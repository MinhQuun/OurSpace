-- Travel Planner / Indexes

CREATE INDEX activities_by_legacy_stop ON travel_planner.activities
    USING btree (legacy_stop_id) WHERE (legacy_stop_id IS NOT NULL);

CREATE INDEX activities_by_place ON travel_planner.activities USING btree (place_id)
    WHERE (place_id IS NOT NULL);

CREATE INDEX activities_by_trip_day ON travel_planner.activities USING btree (trip_id, day_id,
    "position", id);

CREATE INDEX activity_visit_target ON travel_planner.activity_visit_links
    USING btree (visit_id);

CREATE INDEX checklist_trip ON travel_planner.checklists USING btree (trip_id);

CREATE INDEX documents_by_trip ON travel_planner.documents USING btree (trip_id);

CREATE INDEX export_requests_trip ON travel_planner.export_requests
    USING btree (trip_id);

CREATE INDEX items_by_checklist ON travel_planner.checklist_items USING btree (checklist_id);

CREATE INDEX memory_links_source ON travel_planner.memory_links USING btree (source_id);

CREATE INDEX services_by_trip ON travel_planner.services USING btree (trip_id, kind);

CREATE INDEX trip_days_by_trip ON travel_planner.trip_days USING btree (trip_id, day_index);

CREATE INDEX trip_destinations_by_trip ON travel_planner.trip_destinations
    USING btree (trip_id, "position", id);

CREATE INDEX trip_history_by_trip ON travel_planner.trip_history USING btree (trip_id, recorded_at
    DESC, id DESC);

CREATE INDEX trips_by_status ON travel_planner.trips USING btree (status, is_archived, start_date);

CREATE INDEX trips_by_updated ON travel_planner.trips USING btree (updated_at DESC, id);
