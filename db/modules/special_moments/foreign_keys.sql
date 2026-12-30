-- Special Moments / Foreign Keys

ALTER TABLE ONLY special_moments.backup_snapshots
    ADD CONSTRAINT backup_snapshots_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.collection_memberships
    ADD CONSTRAINT collection_memberships_added_by_fkey FOREIGN KEY (added_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.collection_memberships
    ADD CONSTRAINT collection_memberships_collection_id_fkey FOREIGN KEY (collection_id)
        REFERENCES special_moments.collections(id) ON DELETE CASCADE;

ALTER TABLE ONLY special_moments.collection_memberships
    ADD CONSTRAINT collection_memberships_moment_id_fkey FOREIGN KEY (moment_id)
        REFERENCES special_moments.moments(id) ON DELETE CASCADE;

ALTER TABLE ONLY special_moments.collections
    ADD CONSTRAINT collections_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id) ON
        DELETE RESTRICT;

ALTER TABLE ONLY special_moments.collections
    ADD CONSTRAINT collections_id_owner_id_fkey FOREIGN KEY (id, owner_id)
        REFERENCES account_platform.resources(id, owner_id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.collections
    ADD CONSTRAINT collections_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.collections
    ADD CONSTRAINT collections_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.deletion_requests
    ADD CONSTRAINT deletion_requests_requester_id_fkey FOREIGN KEY (requester_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.export_requests
    ADD CONSTRAINT export_requests_account_id_fkey FOREIGN KEY (account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.export_requests
    ADD CONSTRAINT export_requests_job_id_fkey FOREIGN KEY (job_id)
        REFERENCES account_platform.export_jobs(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.letter_recipient_state
    ADD CONSTRAINT letter_recipient_state_letter_id_fkey FOREIGN KEY (letter_id)
        REFERENCES special_moments.love_letters(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.letter_recipient_state
    ADD CONSTRAINT letter_recipient_state_recipient_id_fkey FOREIGN KEY (recipient_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.letter_revisions
    ADD CONSTRAINT letter_revisions_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.letter_revisions
    ADD CONSTRAINT letter_revisions_letter_id_fkey FOREIGN KEY (letter_id)
        REFERENCES special_moments.love_letters(id) ON DELETE CASCADE;

ALTER TABLE ONLY special_moments.love_letters
    ADD CONSTRAINT love_letters_author_id_fkey FOREIGN KEY (author_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.love_letters
    ADD CONSTRAINT love_letters_id_author_id_fkey FOREIGN KEY (id, author_id)
        REFERENCES account_platform.resources(id, owner_id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.love_letters
    ADD CONSTRAINT love_letters_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id)
        ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.love_letters
    ADD CONSTRAINT love_letters_previous_id_fkey FOREIGN KEY (previous_id)
        REFERENCES special_moments.love_letters(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.love_letters
    ADD CONSTRAINT love_letters_recipient_id_fkey FOREIGN KEY (recipient_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.love_letters
    ADD CONSTRAINT love_letters_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.milestones
    ADD CONSTRAINT milestones_anniversary_id_fkey FOREIGN KEY (anniversary_id)
        REFERENCES couple_calendar.anniversaries(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.milestones
    ADD CONSTRAINT milestones_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id) ON
        DELETE RESTRICT;

ALTER TABLE ONLY special_moments.milestones
    ADD CONSTRAINT milestones_id_owner_id_fkey FOREIGN KEY (id, owner_id)
        REFERENCES account_platform.resources(id, owner_id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.milestones
    ADD CONSTRAINT milestones_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.milestones
    ADD CONSTRAINT milestones_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.moment_perspectives
    ADD CONSTRAINT moment_perspectives_author_id_fkey FOREIGN KEY (author_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.moment_perspectives
    ADD CONSTRAINT moment_perspectives_moment_id_fkey FOREIGN KEY (moment_id)
        REFERENCES special_moments.moments(id) ON DELETE CASCADE;

ALTER TABLE ONLY special_moments.moments
    ADD CONSTRAINT moments_id_fkey FOREIGN KEY (id) REFERENCES account_platform.resources(id) ON
        DELETE RESTRICT;

ALTER TABLE ONLY special_moments.moments
    ADD CONSTRAINT moments_id_owner_id_fkey FOREIGN KEY (id, owner_id)
        REFERENCES account_platform.resources(id, owner_id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.moments
    ADD CONSTRAINT moments_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES account_platform.accounts
        (id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.moments
    ADD CONSTRAINT moments_space_id_fkey FOREIGN KEY (space_id) REFERENCES account_platform.couple_spaces
        (id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.reconnect_consents
    ADD CONSTRAINT reconnect_consents_resource_id_fkey FOREIGN KEY (resource_id)
        REFERENCES account_platform.resources(id);

ALTER TABLE ONLY special_moments.reconnect_consents
    ADD CONSTRAINT reconnect_consents_space_id_account_id_fkey FOREIGN KEY (space_id, account_id)
        REFERENCES account_platform.couple_memberships(space_id, account_id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.reconnect_consents
    ADD CONSTRAINT reconnect_consents_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.secret_surprises
    ADD CONSTRAINT secret_surprises_anniversary_id_fkey FOREIGN KEY (anniversary_id)
        REFERENCES couple_calendar.anniversaries(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.secret_surprises
    ADD CONSTRAINT secret_surprises_id_owner_id_fkey FOREIGN KEY (id, owner_id)
        REFERENCES account_platform.resources(id, owner_id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.secret_surprises
    ADD CONSTRAINT secret_surprises_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.secret_surprises
    ADD CONSTRAINT secret_surprises_recipient_id_fkey FOREIGN KEY (recipient_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.secret_surprises
    ADD CONSTRAINT secret_surprises_space_id_fkey FOREIGN KEY (space_id)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.story_links
    ADD CONSTRAINT story_links_story_id_fkey FOREIGN KEY (story_id)
        REFERENCES account_platform.resources(id);

ALTER TABLE ONLY special_moments.time_capsule_cancel_confirmations
    ADD CONSTRAINT time_capsule_cancel_confirmations_capsule_id_fkey FOREIGN KEY (capsule_id)
        REFERENCES special_moments.time_capsules(id) ON DELETE CASCADE;

ALTER TABLE ONLY special_moments.time_capsule_cancel_confirmations
    ADD CONSTRAINT time_capsule_cancel_confirmations_collaborator_id_fkey FOREIGN KEY (
        collaborator_id) REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.time_capsule_cancel_confirmations
    ADD CONSTRAINT time_capsule_cancel_confirmations_consent_space_fkey FOREIGN KEY (consent_space)
        REFERENCES account_platform.couple_spaces(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.time_capsule_collaborators
    ADD CONSTRAINT time_capsule_collaborators_capsule_id_fkey FOREIGN KEY (capsule_id)
        REFERENCES special_moments.time_capsules(id) ON DELETE CASCADE;

ALTER TABLE ONLY special_moments.time_capsule_collaborators
    ADD CONSTRAINT time_capsule_collaborators_collaborator_id_fkey FOREIGN KEY (collaborator_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.time_capsule_confirmations
    ADD CONSTRAINT time_capsule_confirmations_capsule_id_fkey FOREIGN KEY (capsule_id)
        REFERENCES special_moments.time_capsules(id) ON DELETE CASCADE;

ALTER TABLE ONLY special_moments.time_capsule_confirmations
    ADD CONSTRAINT time_capsule_confirmations_collaborator_id_fkey FOREIGN KEY (collaborator_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.time_capsule_items
    ADD CONSTRAINT time_capsule_items_capsule_id_fkey FOREIGN KEY (capsule_id)
        REFERENCES special_moments.time_capsules(id) ON DELETE CASCADE;

ALTER TABLE ONLY special_moments.time_capsule_items
    ADD CONSTRAINT time_capsule_items_media_resource_id_fkey FOREIGN KEY (media_resource_id)
        REFERENCES account_platform.resources(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.time_capsule_recipients
    ADD CONSTRAINT time_capsule_recipients_capsule_id_fkey FOREIGN KEY (capsule_id)
        REFERENCES special_moments.time_capsules(id) ON DELETE CASCADE;

ALTER TABLE ONLY special_moments.time_capsule_recipients
    ADD CONSTRAINT time_capsule_recipients_recipient_id_fkey FOREIGN KEY (recipient_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.time_capsule_snapshots
    ADD CONSTRAINT time_capsule_snapshots_capsule_id_fkey FOREIGN KEY (capsule_id)
        REFERENCES special_moments.time_capsules(id) ON DELETE RESTRICT;

ALTER TABLE ONLY special_moments.time_capsules
    ADD CONSTRAINT time_capsules_anniversary_id_fkey FOREIGN KEY (anniversary_id)
        REFERENCES couple_calendar.anniversaries(id);

ALTER TABLE ONLY special_moments.time_capsules
    ADD CONSTRAINT time_capsules_id_owner_id_fkey FOREIGN KEY (id, owner_id)
        REFERENCES account_platform.resources(id, owner_id);

ALTER TABLE ONLY special_moments.time_capsules
    ADD CONSTRAINT time_capsules_space_id_owner_id_fkey FOREIGN KEY (space_id, owner_id)
        REFERENCES account_platform.couple_memberships(space_id, account_id);

ALTER TABLE ONLY special_moments.time_capsules
    ADD CONSTRAINT time_capsules_space_id_recipient_id_fkey FOREIGN KEY (space_id, recipient_id)
        REFERENCES account_platform.couple_memberships(space_id, account_id);
