-- Photobooks / Foreign Keys

ALTER TABLE ONLY app_internal.photobook_canvas_element_recovery
    ADD CONSTRAINT photobook_canvas_element_recovery_book_id_fkey FOREIGN KEY (book_id)
        REFERENCES photobooks.photobooks(id) ON DELETE CASCADE;

ALTER TABLE ONLY app_internal.photobook_canvas_element_recovery
    ADD CONSTRAINT photobook_canvas_element_recovery_page_id_fkey FOREIGN KEY (page_id)
        REFERENCES photobooks.pages(id) ON DELETE CASCADE;

ALTER TABLE ONLY app_internal.photobook_slot_changes
    ADD CONSTRAINT photobook_slot_changes_page_id_fkey FOREIGN KEY (page_id)
        REFERENCES photobooks.pages(id) ON DELETE CASCADE;

ALTER TABLE ONLY app_internal.photobook_template_recoveries
    ADD CONSTRAINT photobook_template_recoveries_applied_by_fkey FOREIGN KEY (applied_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY app_internal.photobook_template_recoveries
    ADD CONSTRAINT photobook_template_recoveries_book_id_fkey FOREIGN KEY (book_id)
        REFERENCES photobooks.photobooks(id) ON DELETE RESTRICT;

ALTER TABLE ONLY app_internal.photobook_template_recoveries
    ADD CONSTRAINT photobook_template_recoveries_page_id_fkey FOREIGN KEY (page_id)
        REFERENCES photobooks.pages(id) ON DELETE RESTRICT;

ALTER TABLE ONLY app_internal.photobook_template_recoveries
    ADD CONSTRAINT photobook_template_recoveries_restored_by_fkey FOREIGN KEY (restored_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.canvas_element_copies
    ADD CONSTRAINT canvas_element_copies_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id);

ALTER TABLE ONLY photobooks.canvas_element_copies
    ADD CONSTRAINT canvas_element_copies_book_id_fkey FOREIGN KEY (book_id)
        REFERENCES photobooks.photobooks(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.canvas_element_copies
    ADD CONSTRAINT canvas_element_copies_page_id_fkey FOREIGN KEY (page_id)
        REFERENCES photobooks.pages(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.canvas_text_documents
    ADD CONSTRAINT canvas_text_documents_page_id_fkey FOREIGN KEY (page_id)
        REFERENCES photobooks.pages(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.diary_entries
    ADD CONSTRAINT diary_entries_id_owner_id_fkey FOREIGN KEY (id, owner_id)
        REFERENCES account_platform.resources(id, owner_id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.diary_entries
    ADD CONSTRAINT diary_entries_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.diary_entry_history
    ADD CONSTRAINT diary_entry_history_entry_id_fkey FOREIGN KEY (entry_id)
        REFERENCES photobooks.diary_entries(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.diary_snapshot_provenance
    ADD CONSTRAINT diary_snapshot_provenance_page_id_fkey FOREIGN KEY (page_id)
        REFERENCES photobooks.pages(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.diary_snapshot_provenance
    ADD CONSTRAINT diary_snapshot_provenance_snapshot_by_fkey FOREIGN KEY (snapshot_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.diary_snapshot_provenance
    ADD CONSTRAINT diary_snapshot_provenance_source_entry_id_fkey FOREIGN KEY (source_entry_id)
        REFERENCES photobooks.diary_entries(id) ON DELETE SET NULL;

ALTER TABLE ONLY photobooks.orientation_recoveries
    ADD CONSTRAINT orientation_recoveries_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.orientation_recoveries
    ADD CONSTRAINT orientation_recoveries_book_id_fkey FOREIGN KEY (book_id)
        REFERENCES photobooks.photobooks(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.page_recoveries
    ADD CONSTRAINT page_recoveries_book_id_fkey FOREIGN KEY (book_id)
        REFERENCES photobooks.photobooks(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.page_recoveries
    ADD CONSTRAINT page_recoveries_deleted_by_fkey FOREIGN KEY (deleted_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.page_recoveries
    ADD CONSTRAINT page_recoveries_page_id_fkey FOREIGN KEY (page_id)
        REFERENCES photobooks.pages(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.page_recoveries
    ADD CONSTRAINT page_recoveries_restored_by_fkey FOREIGN KEY (restored_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.pages
    ADD CONSTRAINT pages_book_id_fkey FOREIGN KEY (book_id) REFERENCES photobooks.photobooks(id) ON
        DELETE RESTRICT;

ALTER TABLE ONLY photobooks.pages
    ADD CONSTRAINT pages_id_owner_id_fkey FOREIGN KEY (id, owner_id)
        REFERENCES account_platform.resources(id, owner_id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.pages
    ADD CONSTRAINT pages_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES account_platform.accounts(
        id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.photobook_collaboration_archives
    ADD CONSTRAINT photobook_collaboration_archives_page_id_fkey FOREIGN KEY (page_id)
        REFERENCES photobooks.pages(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.photobook_collaboration_documents
    ADD CONSTRAINT photobook_collaboration_documents_book_id_fkey FOREIGN KEY (book_id)
        REFERENCES photobooks.photobooks(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.photobook_collaboration_documents
    ADD CONSTRAINT photobook_collaboration_documents_page_id_fkey FOREIGN KEY (page_id)
        REFERENCES photobooks.pages(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.photobook_collaboration_tickets
    ADD CONSTRAINT photobook_collaboration_tickets_book_id_fkey FOREIGN KEY (book_id)
        REFERENCES photobooks.photobooks(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.photobook_collaboration_tickets
    ADD CONSTRAINT photobook_collaboration_tickets_page_id_fkey FOREIGN KEY (page_id)
        REFERENCES photobooks.pages(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.photobook_collaboration_updates
    ADD CONSTRAINT photobook_collaboration_updates_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.photobook_collaboration_updates
    ADD CONSTRAINT photobook_collaboration_updates_book_id_fkey FOREIGN KEY (book_id)
        REFERENCES photobooks.photobooks(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.photobook_collaboration_updates
    ADD CONSTRAINT photobook_collaboration_updates_page_id_fkey FOREIGN KEY (page_id)
        REFERENCES photobooks.pages(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.photobook_draft_revisions
    ADD CONSTRAINT photobook_draft_revisions_book_id_fkey FOREIGN KEY (book_id)
        REFERENCES photobooks.photobooks(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.photobook_draft_revisions
    ADD CONSTRAINT photobook_draft_revisions_created_by_fkey FOREIGN KEY (created_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.photobook_draft_revisions
    ADD CONSTRAINT photobook_draft_revisions_source_publication_id_book_id_fkey FOREIGN KEY (
        source_publication_id, book_id) REFERENCES photobooks.photobook_publications(id, book_id) ON
        DELETE RESTRICT;

ALTER TABLE ONLY photobooks.photobook_element_edit_leases
    ADD CONSTRAINT photobook_element_edit_leases_actor_id_fkey FOREIGN KEY (actor_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.photobook_element_edit_leases
    ADD CONSTRAINT photobook_element_edit_leases_page_id_fkey FOREIGN KEY (page_id)
        REFERENCES photobooks.pages(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.photobook_element_edit_leases
    ADD CONSTRAINT photobook_element_edit_leases_session_id_fkey FOREIGN KEY (session_id)
        REFERENCES account_platform.sessions(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.photobook_presence_tickets
    ADD CONSTRAINT photobook_presence_tickets_book_id_fkey FOREIGN KEY (book_id)
        REFERENCES photobooks.photobooks(id) ON DELETE CASCADE;

ALTER TABLE ONLY photobooks.photobook_publications
    ADD CONSTRAINT photobook_publications_book_id_fkey FOREIGN KEY (book_id)
        REFERENCES photobooks.photobooks(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.photobook_publications
    ADD CONSTRAINT photobook_publications_published_by_fkey FOREIGN KEY (published_by)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.photobook_trash_recoveries
    ADD CONSTRAINT photobook_trash_recoveries_book_id_fkey FOREIGN KEY (book_id)
        REFERENCES photobooks.photobooks(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.photobook_trash_recoveries
    ADD CONSTRAINT photobook_trash_recoveries_trash_item_id_fkey FOREIGN KEY (trash_item_id)
        REFERENCES account_platform.trashed_items(id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.photobooks
    ADD CONSTRAINT photobooks_current_publication_fk FOREIGN KEY (published_publication_id, id)
        REFERENCES photobooks.photobook_publications(id, book_id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.photobooks
    ADD CONSTRAINT photobooks_id_owner_id_fkey FOREIGN KEY (id, owner_id)
        REFERENCES account_platform.resources(id, owner_id) ON DELETE RESTRICT;

ALTER TABLE ONLY photobooks.photobooks
    ADD CONSTRAINT photobooks_owner_id_fkey FOREIGN KEY (owner_id)
        REFERENCES account_platform.accounts(id) ON DELETE RESTRICT;
