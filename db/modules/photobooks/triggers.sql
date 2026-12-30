-- Photobooks / Triggers

CREATE TRIGGER diary_entries_retain_version BEFORE UPDATE ON photobooks.diary_entries FOR EACH ROW
    EXECUTE FUNCTION app_internal.retain_diary_entry_version();

CREATE TRIGGER enforce_active_photobook_publication_space BEFORE INSERT ON photobooks.photobook_publications
    FOR EACH ROW EXECUTE FUNCTION app_internal.enforce_active_photobook_publication_space();

CREATE TRIGGER invalidate_canvas_text AFTER UPDATE OF content, collaboration_generation ON
    photobooks.pages FOR EACH ROW EXECUTE FUNCTION app_internal.invalidate_canvas_text();

CREATE TRIGGER photobook_collaboration_archives_immutable BEFORE DELETE
    OR UPDATE ON photobooks.photobook_collaboration_archives FOR EACH ROW EXECUTE FUNCTION
    app_internal.reject_photobook_publication_mutation();

CREATE TRIGGER photobook_collaboration_generation_archive BEFORE UPDATE OF collaboration_generation
    ON photobooks.pages FOR EACH ROW WHEN ((old.collaboration_generation IS DISTINCT
    FROM new.collaboration_generation)) EXECUTE FUNCTION app_internal.archive_photobook_collaboration_generation
    ();

CREATE TRIGGER photobook_draft_revisions_immutable BEFORE DELETE OR UPDATE ON photobooks.photobook_draft_revisions
    FOR EACH ROW EXECUTE FUNCTION app_internal.reject_photobook_publication_mutation();

CREATE TRIGGER photobook_page_list_notify_insert AFTER INSERT ON photobooks.pages FOR EACH ROW
    EXECUTE FUNCTION app_internal.notify_photobook_page_list_changed();

CREATE TRIGGER photobook_page_list_notify_order AFTER UPDATE OF page_order ON photobooks.pages FOR
    EACH ROW EXECUTE FUNCTION app_internal.notify_photobook_page_list_changed();

CREATE TRIGGER photobook_pages_enforce_locked_elements BEFORE UPDATE OF content ON photobooks.pages
    FOR EACH ROW EXECUTE FUNCTION app_internal.enforce_photobook_locked_elements();

CREATE TRIGGER photobook_pages_notify_committed_change AFTER UPDATE OF title, content, page_order,
    version ON photobooks.pages FOR EACH ROW EXECUTE FUNCTION app_internal.notify_photobook_page_changed
    ();

CREATE TRIGGER photobook_presence_page_access_changed AFTER UPDATE OF access_mode ON photobooks.pages
    FOR EACH ROW WHEN ((old.access_mode IS DISTINCT FROM new.access_mode)) EXECUTE FUNCTION
    app_internal.notify_photobook_presence_access_changed();

CREATE TRIGGER photobook_publications_filter_hidden_layers BEFORE INSERT ON photobooks.photobook_publications
    FOR EACH ROW EXECUTE FUNCTION app_internal.filter_hidden_photobook_layers();

CREATE TRIGGER photobook_publications_immutable BEFORE DELETE OR UPDATE ON photobooks.photobook_publications
    FOR EACH ROW EXECUTE FUNCTION app_internal.reject_photobook_publication_mutation();

CREATE TRIGGER photobook_ticket_generation BEFORE INSERT ON photobooks.photobook_collaboration_tickets
    FOR EACH ROW EXECUTE FUNCTION app_internal.bind_photobook_ticket_generation();
