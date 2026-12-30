-- Bucket List / Foreign Keys

ALTER TABLE ONLY bucket_list.achievements
    ADD CONSTRAINT achievements_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY bucket_list.achievements
    ADD CONSTRAINT achievements_goal_id_fkey FOREIGN KEY (goal_id)
        REFERENCES bucket_list.goals(id) ON DELETE SET NULL;

ALTER TABLE ONLY bucket_list.achievements
    ADD CONSTRAINT achievements_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY bucket_list.achievements
    ADD CONSTRAINT achievements_wish_id_fkey FOREIGN KEY (wish_id)
        REFERENCES bucket_list.items(id) ON DELETE SET NULL;

ALTER TABLE ONLY bucket_list.calendar_links
    ADD CONSTRAINT calendar_links_goal_id_fkey FOREIGN KEY (goal_id)
        REFERENCES bucket_list.goals(id) ON DELETE CASCADE;

ALTER TABLE ONLY bucket_list.calendar_links
    ADD CONSTRAINT calendar_links_milestone_id_fkey FOREIGN KEY (milestone_id)
        REFERENCES bucket_list.milestones(id) ON DELETE CASCADE;

ALTER TABLE ONLY bucket_list.contributor_scopes
    ADD CONSTRAINT contributor_scopes_grant_id_fkey FOREIGN KEY (grant_id)
        REFERENCES account_platform.resource_grants(id) ON DELETE CASCADE;

ALTER TABLE ONLY bucket_list.export_requests
    ADD CONSTRAINT export_requests_item_id_fkey FOREIGN KEY (item_id)
        REFERENCES bucket_list.items(id) ON DELETE CASCADE;

ALTER TABLE ONLY bucket_list.export_requests
    ADD CONSTRAINT export_requests_job_id_fkey FOREIGN KEY (job_id)
        REFERENCES account_platform.export_jobs(id);

ALTER TABLE ONLY bucket_list.goal_confirmations
    ADD CONSTRAINT goal_confirmations_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY bucket_list.goal_confirmations
    ADD CONSTRAINT goal_confirmations_goal_id_fkey FOREIGN KEY (goal_id)
        REFERENCES bucket_list.goals(id);

ALTER TABLE ONLY bucket_list.goal_sources
    ADD CONSTRAINT goal_sources_goal_id_fkey FOREIGN KEY (goal_id)
        REFERENCES bucket_list.goals(id) ON DELETE CASCADE;

ALTER TABLE ONLY bucket_list.goal_wishes
    ADD CONSTRAINT goal_wishes_goal_id_fkey FOREIGN KEY (goal_id) REFERENCES bucket_list.goals(id);

ALTER TABLE ONLY bucket_list.goal_wishes
    ADD CONSTRAINT goal_wishes_wish_id_fkey FOREIGN KEY (wish_id) REFERENCES bucket_list.items(id);

ALTER TABLE ONLY bucket_list.goals
    ADD CONSTRAINT goals_completion_actor_fkey FOREIGN KEY (completion_actor)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY bucket_list.goals
    ADD CONSTRAINT goals_id_fkey FOREIGN KEY (id) REFERENCES bucket_list.items(id);

ALTER TABLE ONLY bucket_list.history
    ADD CONSTRAINT history_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES account_platform.accounts
        (id);

ALTER TABLE ONLY bucket_list.history
    ADD CONSTRAINT history_item_id_fkey FOREIGN KEY (item_id) REFERENCES bucket_list.items(id);

ALTER TABLE ONLY bucket_list.items
    ADD CONSTRAINT items_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id);

ALTER TABLE ONLY bucket_list.memberships
    ADD CONSTRAINT memberships_collection_id_fkey FOREIGN KEY (collection_id)
        REFERENCES bucket_list.items(id);

ALTER TABLE ONLY bucket_list.memberships
    ADD CONSTRAINT memberships_wish_id_fkey FOREIGN KEY (wish_id) REFERENCES bucket_list.items(id);

ALTER TABLE ONLY bucket_list.milestones
    ADD CONSTRAINT milestones_goal_id_fkey FOREIGN KEY (goal_id) REFERENCES bucket_list.goals(id);

ALTER TABLE ONLY bucket_list.milestones
    ADD CONSTRAINT milestones_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY bucket_list.pins
    ADD CONSTRAINT pins_creator_fkey FOREIGN KEY (creator) REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY bucket_list.pins
    ADD CONSTRAINT pins_evidence_for_fkey FOREIGN KEY (evidence_for)
        REFERENCES bucket_list.achievements(id) ON DELETE CASCADE;

ALTER TABLE ONLY bucket_list.pins
    ADD CONSTRAINT pins_item_id_fkey FOREIGN KEY (item_id) REFERENCES bucket_list.items(id);

ALTER TABLE ONLY bucket_list.task_assignees
    ADD CONSTRAINT task_assignees_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY bucket_list.task_assignees
    ADD CONSTRAINT task_assignees_task_id_fkey FOREIGN KEY (task_id)
        REFERENCES bucket_list.tasks(id) ON DELETE CASCADE;

ALTER TABLE ONLY bucket_list.tasks
    ADD CONSTRAINT tasks_completed_by_fkey FOREIGN KEY (completed_by)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY bucket_list.tasks
    ADD CONSTRAINT tasks_goal_id_fkey FOREIGN KEY (goal_id) REFERENCES bucket_list.goals(id);

ALTER TABLE ONLY bucket_list.tasks
    ADD CONSTRAINT tasks_milestone_id_goal_id_fkey FOREIGN KEY (milestone_id, goal_id)
        REFERENCES bucket_list.milestones(id, goal_id);

ALTER TABLE ONLY bucket_list.trash_contents
    ADD CONSTRAINT trash_contents_item_id_fkey FOREIGN KEY (item_id)
        REFERENCES account_platform.trashed_items(id);
