-- Food Places / Indexes

CREATE INDEX collection_entries_by_place ON food_places.collection_entries
    USING btree (place_id);

CREATE INDEX date_plans_by_place ON food_places.date_plans USING btree (primary_place_id);

CREATE INDEX date_plans_by_update ON food_places.date_plans USING btree (updated_at DESC, id);

CREATE INDEX dishes_by_place ON food_places.dishes USING btree (place_id, name, id);

CREATE INDEX places_by_name ON food_places.places USING btree (lower(name));

CREATE INDEX places_by_update ON food_places.places USING btree (updated_at DESC, id);

CREATE INDEX visit_items_by_visit ON food_places.visit_items USING btree (visit_id, id);

CREATE INDEX visit_participants_by_account ON food_places.visit_participants
    USING btree (account_id, state, visit_id);

CREATE INDEX visits_by_date ON food_places.visits USING btree (visited_on DESC, visited_time DESC
    NULLS LAST, created_at DESC, id DESC);

CREATE INDEX visits_by_place_date ON food_places.visits USING btree (place_id, visited_on DESC,
    visited_time DESC NULLS LAST, created_at DESC, id DESC);

CREATE INDEX visits_by_plan ON food_places.visits USING btree (plan_id)
    WHERE (plan_id IS NOT NULL);
