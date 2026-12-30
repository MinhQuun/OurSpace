-- Couple Interaction / Foreign Keys

ALTER TABLE ONLY couple_interaction.activity_events
    ADD CONSTRAINT activity_events_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.activity_events
    ADD CONSTRAINT activity_events_comment_id_fkey FOREIGN KEY (comment_id)
        REFERENCES couple_interaction.comments
        (id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.activity_events
    ADD CONSTRAINT activity_events_reaction_id_fkey FOREIGN KEY (reaction_id)
        REFERENCES couple_interaction.reactions(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.activity_events
    ADD CONSTRAINT activity_events_reaction_type_fkey FOREIGN KEY (reaction_type)
        REFERENCES couple_interaction.reaction_types(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.audit_events
    ADD CONSTRAINT audit_events_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.backup_snapshots
    ADD CONSTRAINT backup_snapshots_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.comment_mentions
    ADD CONSTRAINT comment_mentions_comment_id_fkey FOREIGN KEY (comment_id)
        REFERENCES couple_interaction.comments
        (id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.comment_mentions
    ADD CONSTRAINT comment_mentions_mentioned_account_id_fkey FOREIGN KEY (mentioned_account_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.comment_revisions
    ADD CONSTRAINT comment_revisions_author_id_fkey FOREIGN KEY (author_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.comment_revisions
    ADD CONSTRAINT comment_revisions_comment_id_fkey FOREIGN KEY (comment_id)
        REFERENCES couple_interaction.comments
        (id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.comments
    ADD CONSTRAINT comments_author_id_fkey FOREIGN KEY (author_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.comments
    ADD CONSTRAINT comments_deleted_by_fkey FOREIGN KEY (deleted_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.comments
    ADD CONSTRAINT comments_reply_to_comment_id_fkey FOREIGN KEY (reply_to_comment_id)
        REFERENCES couple_interaction.comments
        (id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.comments
    ADD CONSTRAINT comments_root_id_fkey FOREIGN KEY (root_id) REFERENCES couple_interaction.comments
    (id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.export_requests
    ADD CONSTRAINT export_requests_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.notification_refs
    ADD CONSTRAINT notification_refs_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.notification_refs
    ADD CONSTRAINT notification_refs_comment_id_fkey FOREIGN KEY (comment_id)
        REFERENCES couple_interaction.comments
        (id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.notification_refs
    ADD CONSTRAINT notification_refs_notification_id_fkey FOREIGN KEY (notification_id)
        REFERENCES account_platform.notifications(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.notification_refs
    ADD CONSTRAINT notification_refs_reaction_type_fkey FOREIGN KEY (reaction_type)
        REFERENCES couple_interaction.reaction_types(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.notification_refs
    ADD CONSTRAINT notification_refs_recipient_id_fkey FOREIGN KEY (recipient_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.reactions
    ADD CONSTRAINT reactions_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES account_platform.accounts
        (id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.reactions
    ADD CONSTRAINT reactions_reaction_type_fkey FOREIGN KEY (reaction_type)
        REFERENCES couple_interaction.reaction_types(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.source_capabilities
    ADD CONSTRAINT source_capabilities_granted_by_fkey FOREIGN KEY (granted_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.source_capabilities
    ADD CONSTRAINT source_capabilities_grantee_id_fkey FOREIGN KEY (grantee_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY couple_interaction.target_settings
    ADD CONSTRAINT target_settings_updated_by_fkey FOREIGN KEY (updated_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;
