-- Food Places / Foreign Keys

ALTER TABLE ONLY food_places.collection_entries
    ADD CONSTRAINT collection_entries_added_by_fkey FOREIGN KEY (added_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY food_places.collection_entries
    ADD CONSTRAINT collection_entries_collection_id_fkey FOREIGN KEY (collection_id)
        REFERENCES food_places.collections(id);

ALTER TABLE ONLY food_places.collection_entries
    ADD CONSTRAINT collection_entries_place_id_fkey FOREIGN KEY (place_id)
        REFERENCES food_places.places(id);

ALTER TABLE ONLY food_places.collections
    ADD CONSTRAINT collections_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);

ALTER TABLE ONLY food_places.date_plan_participants
    ADD CONSTRAINT date_plan_participants_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY food_places.date_plan_participants
    ADD CONSTRAINT date_plan_participants_plan_id_fkey FOREIGN KEY (plan_id)
        REFERENCES food_places.date_plans(id) ON DELETE CASCADE;

ALTER TABLE ONLY food_places.date_plans
    ADD CONSTRAINT date_plans_collection_id_fkey FOREIGN KEY (collection_id)
        REFERENCES food_places.collections(id);

ALTER TABLE ONLY food_places.date_plans
    ADD CONSTRAINT date_plans_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY food_places.date_plans
    ADD CONSTRAINT date_plans_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);

ALTER TABLE ONLY food_places.date_plans
    ADD CONSTRAINT date_plans_primary_place_id_fkey FOREIGN KEY (primary_place_id)
        REFERENCES food_places.places(id);

ALTER TABLE ONLY food_places.diary_links
    ADD CONSTRAINT diary_links_diary_id_fkey FOREIGN KEY (diary_id)
        REFERENCES account_platform.resources(id);

ALTER TABLE ONLY food_places.diary_links
    ADD CONSTRAINT diary_links_linked_by_fkey FOREIGN KEY (linked_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY food_places.diary_links
    ADD CONSTRAINT diary_links_visit_id_fkey FOREIGN KEY (visit_id)
        REFERENCES food_places.visits(id);

ALTER TABLE ONLY food_places.dish_preferences
    ADD CONSTRAINT dish_preferences_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY food_places.dish_preferences
    ADD CONSTRAINT dish_preferences_dish_id_fkey FOREIGN KEY (dish_id)
        REFERENCES food_places.dishes(id);

ALTER TABLE ONLY food_places.dish_reviews
    ADD CONSTRAINT dish_reviews_item_id_fkey FOREIGN KEY (item_id)
        REFERENCES food_places.visit_items(id);

ALTER TABLE ONLY food_places.dish_reviews
    ADD CONSTRAINT dish_reviews_reviewer_id_fkey FOREIGN KEY (reviewer_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY food_places.dishes
    ADD CONSTRAINT dishes_place_id_fkey FOREIGN KEY (place_id) REFERENCES food_places.places(id);

ALTER TABLE ONLY food_places.missing_media_references
    ADD CONSTRAINT missing_media_references_target_id_fkey FOREIGN KEY (target_id)
        REFERENCES account_platform.resources(id);

ALTER TABLE ONLY food_places.place_covers
    ADD CONSTRAINT place_covers_place_id_fkey FOREIGN KEY (place_id)
        REFERENCES food_places.places(id);

ALTER TABLE ONLY food_places.place_covers
    ADD CONSTRAINT place_covers_usage_id_fkey FOREIGN KEY (usage_id)
        REFERENCES media_library.media_usage_links(id);

ALTER TABLE ONLY food_places.place_preferences
    ADD CONSTRAINT place_preferences_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY food_places.place_preferences
    ADD CONSTRAINT place_preferences_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(
        id);

ALTER TABLE ONLY food_places.place_preferences
    ADD CONSTRAINT place_preferences_place_id_fkey FOREIGN KEY (place_id)
        REFERENCES food_places.places(id);

ALTER TABLE ONLY food_places.places
    ADD CONSTRAINT places_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);

ALTER TABLE ONLY food_places.portability_sections
    ADD CONSTRAINT portability_sections_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY food_places.visit_items
    ADD CONSTRAINT visit_items_dish_id_fkey FOREIGN KEY (dish_id) REFERENCES food_places.dishes(id);

ALTER TABLE ONLY food_places.visit_items
    ADD CONSTRAINT visit_items_visit_id_fkey FOREIGN KEY (visit_id)
        REFERENCES food_places.visits(id);

ALTER TABLE ONLY food_places.visit_participants
    ADD CONSTRAINT visit_participants_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY food_places.visit_participants
    ADD CONSTRAINT visit_participants_visit_id_fkey FOREIGN KEY (visit_id)
        REFERENCES food_places.visits(id) ON DELETE CASCADE;

ALTER TABLE ONLY food_places.visit_review_revisions
    ADD CONSTRAINT visit_review_revisions_review_id_fkey FOREIGN KEY (review_id)
        REFERENCES food_places.visit_reviews(id);

ALTER TABLE ONLY food_places.visit_reviews
    ADD CONSTRAINT visit_reviews_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);

ALTER TABLE ONLY food_places.visit_reviews
    ADD CONSTRAINT visit_reviews_reviewer_id_fkey FOREIGN KEY (reviewer_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY food_places.visit_reviews
    ADD CONSTRAINT visit_reviews_visit_id_fkey FOREIGN KEY (visit_id)
        REFERENCES food_places.visits(id);

ALTER TABLE ONLY food_places.visits
    ADD CONSTRAINT visits_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY food_places.visits
    ADD CONSTRAINT visits_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);

ALTER TABLE ONLY food_places.visits
    ADD CONSTRAINT visits_place_id_fkey FOREIGN KEY (place_id) REFERENCES food_places.places(id);

ALTER TABLE ONLY food_places.visits
    ADD CONSTRAINT visits_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES food_places.date_plans(id);
