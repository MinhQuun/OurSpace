-- Photobooks / Permissions

ALTER TABLE ONLY app_internal.photobook_canvas_element_recovery FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY app_internal.photobook_slot_changes FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY app_internal.photobook_template_recoveries FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY photobooks.canvas_text_documents FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY photobooks.diary_entries FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY photobooks.diary_entry_history FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY photobooks.diary_snapshot_provenance FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY photobooks.orientation_recoveries FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY photobooks.page_recoveries FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY photobooks.pages FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY photobooks.photobook_collaboration_archives FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY photobooks.photobook_draft_revisions FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY photobooks.photobook_element_edit_leases FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY photobooks.photobook_publications FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY photobooks.photobook_trash_recoveries FORCE ROW LEVEL SECURITY;

ALTER TABLE ONLY photobooks.photobooks FORCE ROW LEVEL SECURITY;

ALTER TABLE app_internal.photobook_canvas_element_recovery ENABLE ROW LEVEL SECURITY;

ALTER TABLE app_internal.photobook_slot_changes ENABLE ROW LEVEL SECURITY;

ALTER TABLE app_internal.photobook_template_recoveries ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.canvas_element_copies ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.canvas_text_documents ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.diary_entries ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.diary_entry_history ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.diary_snapshot_provenance ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.orientation_recoveries ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.page_recoveries ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.pages ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.photobook_collaboration_archives ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.photobook_draft_revisions ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.photobook_element_edit_leases ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.photobook_publications ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.photobook_trash_recoveries ENABLE ROW LEVEL SECURITY;

ALTER TABLE photobooks.photobooks ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON FUNCTION app_internal.acquire_photobook_element_edit_lease(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID, p_element_id UUID, p_lease_token_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.acquire_photobook_element_edit_lease(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID, p_element_id UUID, p_lease_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.add_photobook_canvas_shape(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_shape TEXT,
    p_fill_color TEXT, p_border_color TEXT, p_border_width INTEGER, p_opacity DOUBLE PRECISION,
    p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.add_photobook_canvas_shape(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_shape TEXT,
    p_fill_color TEXT, p_border_color TEXT, p_border_width INTEGER, p_opacity DOUBLE PRECISION,
    p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.add_photobook_page_sticker(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_emoji TEXT,
    p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.add_photobook_page_sticker(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_emoji TEXT,
    p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.add_photobook_page_text_element(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_text
    TEXT, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.add_photobook_page_text_element(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_text
    TEXT, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.apply_diary_trash_transition()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.apply_photobook_collaboration_generation(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID, p_update_hash TEXT, p_update_bytes BYTEA, p_title TEXT, p_text
    TEXT, p_generation BIGINT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.apply_photobook_collaboration_generation(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID, p_update_hash TEXT, p_update_bytes BYTEA, p_title TEXT, p_text
    TEXT, p_generation BIGINT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.apply_photobook_collaboration_update(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID, p_update_hash TEXT, p_update_bytes BYTEA, p_title TEXT, p_text
    TEXT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.apply_photobook_template_to_page(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_book_version BIGINT, p_expected_page_version
    BIGINT, p_template_id TEXT, p_template_elements JSONB, p_confirmed BOOLEAN)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.apply_photobook_template_to_page(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_book_version BIGINT, p_expected_page_version
    BIGINT, p_template_id TEXT, p_template_elements JSONB, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.apply_photobook_trash_transition()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.archive_photobook_collaboration_generation()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.attach_diary_media(p_session_hash TEXT, p_command UUID,
    p_entry_id UUID, p_expected_version BIGINT, p_media_id UUID, p_variant_id UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.attach_diary_media(p_session_hash TEXT, p_command UUID,
    p_entry_id UUID, p_expected_version BIGINT, p_media_id UUID, p_variant_id UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.bind_photobook_ticket_generation()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.browse_diary(p_session_hash TEXT, p_filter JSONB)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.browse_diary(p_session_hash TEXT, p_filter JSONB) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.can_read_photobook_page(p_session_hash TEXT, p_book_id UUID,
    p_page_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.can_read_photobook_page(p_session_hash TEXT, p_book_id UUID,
    p_page_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.can_read_published_photobook_page(p_session_hash TEXT, p_book_id
    UUID, p_page_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.can_read_published_photobook_page(p_session_hash TEXT, p_book_id
    UUID, p_page_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.change_diary_access(p_session_hash TEXT, p_command UUID, p_entry
    UUID, p_expected BIGINT, p_action TEXT, p_space UUID, p_place TEXT, p_confirmed BOOLEAN)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.change_diary_access(p_session_hash TEXT, p_command UUID, p_entry
    UUID, p_expected BIGINT, p_action TEXT, p_space UUID, p_place TEXT, p_confirmed BOOLEAN) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.copy_photobook_canvas_element(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_source_book_id UUID, p_source_page_id UUID, p_source_element_id UUID,
    p_expected_source_version BIGINT, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.copy_photobook_canvas_element(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_source_book_id UUID, p_source_page_id UUID, p_source_element_id UUID,
    p_expected_source_version BIGINT, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.create_diary_entry(p_session_hash TEXT, p_command UUID,
    p_event_date DATE, p_title TEXT, p_body TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.create_diary_entry(p_session_hash TEXT, p_command UUID,
    p_event_date DATE, p_title TEXT, p_body TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.create_diary_entry_with_metadata(p_session_hash TEXT, p_command
    UUID, p_event_date DATE, p_title TEXT, p_body TEXT, p_mood TEXT, p_tags TEXT[])
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.create_diary_entry_with_metadata(p_session_hash TEXT, p_command
    UUID, p_event_date DATE, p_title TEXT, p_body TEXT, p_mood TEXT, p_tags TEXT[]) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.create_diary_photobook_snapshot(p_session_hash TEXT, p_command
    UUID, p_entry_id UUID, p_expected_entry_version BIGINT, p_book_id UUID, p_page_id UUID,
    p_expected_page_version BIGINT, p_media_usage_ids UUID[], p_confirm_shared_snapshot BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.create_photobook_page(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_expected_book_version BIGINT, p_source_page_id UUID, p_expected_page_version
    BIGINT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.create_photobook_page(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_expected_book_version BIGINT, p_source_page_id UUID, p_expected_page_version
    BIGINT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.create_photobook_page_from_template(p_session_hash TEXT,
    p_command UUID, p_book_id UUID, p_expected_book_version BIGINT, p_template_id TEXT,
    p_template_elements JSONB) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.create_photobook_page_from_template(p_session_hash TEXT,
    p_command UUID, p_book_id UUID, p_expected_book_version BIGINT, p_template_id TEXT,
    p_template_elements JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.delete_photobook_canvas_element(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.delete_photobook_canvas_element(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_confirmed BOOLEAN, p_lease_token_hash TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.delete_photobook_canvas_element(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_confirmed BOOLEAN, p_lease_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.delete_photobook_page(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_book_version BIGINT, p_expected_page_version BIGINT,
    p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.delete_photobook_page(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_book_version BIGINT, p_expected_page_version BIGINT,
    p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.duplicate_photobook(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_expected_version BIGINT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.duplicate_photobook(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_expected_version BIGINT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.edit_photobook_canvas_text(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_text TEXT,
    p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.edit_photobook_canvas_text(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_text TEXT,
    p_confirmed BOOLEAN, p_lease_token_hash TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.edit_photobook_canvas_text(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_text TEXT,
    p_confirmed BOOLEAN, p_lease_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.edit_photobook_canvas_typography(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_font_family TEXT, p_font_size INTEGER, p_color TEXT, p_text_align TEXT, p_confirmed BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.edit_photobook_canvas_typography(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_font_family TEXT, p_font_size INTEGER, p_color TEXT, p_text_align TEXT, p_confirmed BOOLEAN,
    p_lease_token_hash TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.edit_photobook_canvas_typography(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_font_family TEXT, p_font_size INTEGER, p_color TEXT, p_text_align TEXT, p_confirmed BOOLEAN,
    p_lease_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.edit_photobook_page_text(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_title TEXT,
    p_text TEXT, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.edit_photobook_page_text(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_title TEXT,
    p_text TEXT, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.enforce_active_photobook_publication_space()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.enforce_active_photobook_publish_space()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.enforce_photobook_locked_elements()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.filter_hidden_photobook_layers()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.guard_photobook_purge_contributions()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.insert_confirmed_diary_snapshot(p_session_hash TEXT, p_command
    UUID, p_entry UUID, p_book UUID, p_page UUID, p_media UUID[], p_confirmation TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.insert_confirmed_diary_snapshot(p_session_hash TEXT, p_command
    UUID, p_entry UUID, p_book UUID, p_page UUID, p_media UUID[], p_confirmation TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.invalidate_canvas_text() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.issue_photobook_collaboration_ticket(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID, p_ticket_hash TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.issue_photobook_collaboration_ticket(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID, p_ticket_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.issue_photobook_generation_ticket(TEXT, UUID, UUID, TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.issue_photobook_generation_ticket(TEXT, UUID, UUID, TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.issue_photobook_presence_ticket(p_session_hash TEXT, p_book_id
    UUID, p_ticket_hash TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.issue_photobook_presence_ticket(p_session_hash TEXT, p_book_id
    UUID, p_ticket_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.link_copied_photobook_slots(p_session_hash TEXT, p_book UUID,
    p_page UUID, p_content JSONB) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.list_calendar_linkable_diary_entries(p_hash TEXT, p_event UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_calendar_linkable_diary_entries(p_hash TEXT, p_event UUID)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_diary_entries(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_diary_entries(p_session_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_diary_entries_editor_page(p_session_hash TEXT,
    p_before_event_date DATE, p_before_id UUID, p_page_size INTEGER)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_diary_entries_editor_page(p_session_hash TEXT,
    p_before_event_date DATE, p_before_id UUID, p_page_size INTEGER) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_diary_entries_page(p_session_hash TEXT, p_before_event_date
    DATE, p_before_id UUID, p_page_size INTEGER) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_diary_entries_page(p_session_hash TEXT, p_before_event_date
    DATE, p_before_id UUID, p_page_size INTEGER) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_owned_photobook_draft_revisions(p_session_hash TEXT,
    p_book_id UUID, p_before_revision BIGINT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_owned_photobook_draft_revisions(p_session_hash TEXT,
    p_book_id UUID, p_before_revision BIGINT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_owned_photobook_publications(p_session_hash TEXT, p_book_id
    UUID, p_before_version BIGINT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_owned_photobook_publications(p_session_hash TEXT, p_book_id
    UUID, p_before_version BIGINT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_photobook_library(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_photobook_library(p_session_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_photobook_orientation_recoveries(p_session_hash TEXT,
    p_book_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_photobook_orientation_recoveries(p_session_hash TEXT,
    p_book_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.list_photobooks(p_session_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.list_photobooks(p_session_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.notify_photobook_page_changed()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.notify_photobook_page_list_changed()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.notify_photobook_presence_access_changed()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.open_canvas_text(p_session TEXT, p_book UUID, p_page UUID,
    p_generation BIGINT, p_element UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.open_canvas_text(p_session TEXT, p_book UUID, p_page UUID,
    p_generation BIGINT, p_element UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.photobook_actor_can_read_page(p_actor UUID, p_book_id UUID,
    p_page_id UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.photobook_collaboration_access(p_session_hash TEXT, p_book_id
    UUID, p_page_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.photobook_collaboration_access(p_session_hash TEXT, p_book_id
    UUID, p_page_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.photobook_has_partner_contribution(p_book_id UUID, p_owner_id
    UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.photobook_page_manager_state(p_session_hash TEXT, p_book_id UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.photobook_page_manager_state(p_session_hash TEXT, p_book_id UUID)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.photobook_presentation(p_session_hash TEXT, p_book UUID,
    p_source TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.photobook_presentation(p_session_hash TEXT, p_book UUID, p_source
    TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.place_photobook_page_media(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_media_id
    UUID, p_variant_id UUID, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.place_photobook_page_media(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_media_id
    UUID, p_variant_id UUID, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.preview_diary_snapshot(p_session_hash TEXT, p_entry UUID, p_book
    UUID, p_page UUID, p_media UUID[]) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.preview_diary_snapshot(p_session_hash TEXT, p_entry UUID, p_book
    UUID, p_page UUID, p_media UUID[]) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.publish_diary_entry(p_session_hash TEXT, p_command UUID,
    p_entry_id UUID, p_expected_version BIGINT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.publish_diary_entry(p_session_hash TEXT, p_command UUID,
    p_entry_id UUID, p_expected_version BIGINT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.publish_photobook(p_session_hash TEXT, p_command UUID, p_book_id
    UUID, p_expected_version BIGINT, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.publish_photobook(p_session_hash TEXT, p_command UUID, p_book_id
    UUID, p_expected_version BIGINT, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_diary_entry(p_session_hash TEXT, p_entry_id UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_diary_entry(p_session_hash TEXT, p_entry_id UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_diary_entry_editor(p_session_hash TEXT, p_entry_id UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_diary_entry_editor(p_session_hash TEXT, p_entry_id UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_diary_history(p_session_hash TEXT, p_entry UUID, p_before
    BIGINT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_diary_history(p_session_hash TEXT, p_entry UUID, p_before
    BIGINT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_diary_media_usage_links(p_session_hash TEXT, p_entry_id
    UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_diary_media_usage_links(p_session_hash TEXT, p_entry_id UUID)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_owned_photobook_draft_revision(p_session_hash TEXT,
    p_book_id UUID, p_revision_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_owned_photobook_draft_revision(p_session_hash TEXT,
    p_book_id UUID, p_revision_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_owned_photobook_publication(p_session_hash TEXT, p_book_id
    UUID, p_publication_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_owned_photobook_publication(p_session_hash TEXT, p_book_id
    UUID, p_publication_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_photobook(p_session_hash TEXT, p_book_id UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_photobook(p_session_hash TEXT, p_book_id UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_photobook_collaboration_document(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_photobook_collaboration_document(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_photobook_collaboration_generation(TEXT, UUID, UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_photobook_collaboration_generation(TEXT, UUID, UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_photobook_collaboration_updates(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_photobook_collaboration_updates(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_photobook_permission_history(p_session_hash TEXT, p_book_id
    UUID, p_limit INTEGER, p_offset INTEGER) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_photobook_permission_history(p_session_hash TEXT, p_book_id
    UUID, p_limit INTEGER, p_offset INTEGER) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_photobook_presence_projection(p_viewer_session_hash TEXT,
    p_target_session_hash TEXT, p_book_id UUID, p_page_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_photobook_presence_projection(p_viewer_session_hash TEXT,
    p_target_session_hash TEXT, p_book_id UUID, p_page_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_photobook_presence_selection(p_session_hash TEXT, p_book_id
    UUID, p_page_id UUID, p_element_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_photobook_presence_selection(p_session_hash TEXT, p_book_id
    UUID, p_page_id UUID, p_element_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_photobook_publish_grants(p_session_hash TEXT, p_book_id
    UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_photobook_publish_grants(p_session_hash TEXT, p_book_id UUID)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.read_photobook_source(p_session_hash TEXT, p_book_id UUID,
    p_source TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.read_photobook_source(p_session_hash TEXT, p_book_id UUID,
    p_source TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.rebind_photobook_slots(p_source JSONB, p_copy JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.register_photobook(p_session_hash TEXT, p_command UUID, p_title
    TEXT, p_description TEXT, p_orientation TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.register_photobook(p_session_hash TEXT, p_command UUID, p_title
    TEXT, p_description TEXT, p_orientation TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.register_photobook_presentation_base(p_session_hash TEXT,
    p_command UUID, p_title TEXT, p_description TEXT, p_orientation TEXT, p_theme TEXT,
    p_template_id TEXT, p_share_role TEXT, p_template_elements JSONB)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.register_photobook_with_presentation(p_session_hash TEXT,
    p_command UUID, p_title TEXT, p_description TEXT, p_orientation TEXT, p_theme TEXT,
    p_template_id TEXT, p_template_elements JSONB) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.register_photobook_with_presentation(p_session_hash TEXT,
    p_command UUID, p_title TEXT, p_description TEXT, p_orientation TEXT, p_theme TEXT,
    p_template_id TEXT, p_template_elements JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.register_photobook_with_presentation(TEXT, UUID, TEXT, TEXT,
    TEXT, TEXT, TEXT, TEXT, JSONB) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.register_photobook_with_presentation(TEXT, UUID, TEXT, TEXT, TEXT,
    TEXT, TEXT, TEXT, JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.register_photobook_with_presentation(p_session_hash TEXT,
    p_command UUID, p_title TEXT, p_description TEXT, p_orientation TEXT, p_theme TEXT,
    p_template_id TEXT, p_share_role TEXT, p_template_elements JSONB, p_cover UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.register_photobook_with_presentation(p_session_hash TEXT,
    p_command UUID, p_title TEXT, p_description TEXT, p_orientation TEXT, p_theme TEXT,
    p_template_id TEXT, p_share_role TEXT, p_template_elements JSONB, p_cover UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.register_photobook_with_theme(p_session_hash TEXT, p_command
    UUID, p_title TEXT, p_description TEXT, p_orientation TEXT, p_theme TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.register_photobook_with_theme(p_session_hash TEXT, p_command UUID,
    p_title TEXT, p_description TEXT, p_orientation TEXT, p_theme TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.reject_photobook_publication_mutation()
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.release_photobook_element_edit_lease(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID, p_element_id UUID, p_lease_token_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.release_photobook_element_edit_lease(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID, p_element_id UUID, p_lease_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.renew_photobook_element_edit_lease(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID, p_element_id UUID, p_lease_token_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.renew_photobook_element_edit_lease(p_session_hash TEXT, p_book_id
    UUID, p_page_id UUID, p_element_id UUID, p_lease_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.reorder_photobook_pages(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_expected_book_version BIGINT, p_pages JSONB)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.reorder_photobook_pages(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_expected_book_version BIGINT, p_pages JSONB) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.replace_photobook_page_sticker(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_emoji
    TEXT, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.replace_photobook_page_sticker(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_emoji
    TEXT, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.replace_photobook_slot_photo(p_session_hash TEXT, p_command UUID,
    p_book UUID, p_page UUID, p_version BIGINT, p_element UUID, p_media UUID, p_variant UUID,
    p_reverse UUID, p_confirmed BOOLEAN, p_lease_hash TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.replace_photobook_slot_photo(p_session_hash TEXT, p_command UUID,
    p_book UUID, p_page UUID, p_version BIGINT, p_element UUID, p_media UUID, p_variant UUID,
    p_reverse UUID, p_confirmed BOOLEAN, p_lease_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.resolve_photobook_collaboration_ticket(p_ticket_hash TEXT,
    p_book_id UUID, p_page_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.resolve_photobook_collaboration_ticket(p_ticket_hash TEXT,
    p_book_id UUID, p_page_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.resolve_photobook_presence_ticket(p_ticket_hash TEXT, p_book_id
    UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.resolve_photobook_presence_ticket(p_ticket_hash TEXT, p_book_id
    UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.resolve_photobook_ticket_generation(TEXT, UUID, UUID)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.resolve_photobook_ticket_generation(TEXT, UUID, UUID) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.restore_photobook_canvas_element(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_delete_command_id UUID,
    p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.restore_photobook_canvas_element(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_delete_command_id UUID,
    p_confirmed BOOLEAN, p_element_id UUID, p_lease_token_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.restore_photobook_canvas_element(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_delete_command_id UUID,
    p_confirmed BOOLEAN, p_element_id UUID, p_lease_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.restore_photobook_draft_revision(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_revision_id UUID, p_expected_book_version BIGINT, p_confirmed BOOLEAN)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.restore_photobook_draft_revision(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_revision_id UUID, p_expected_book_version BIGINT, p_confirmed BOOLEAN)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.restore_photobook_orientation(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_expected_version BIGINT, p_recovery_id UUID, p_confirmed BOOLEAN)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.restore_photobook_orientation(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_expected_version BIGINT, p_recovery_id UUID, p_confirmed BOOLEAN) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.restore_photobook_page(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_book_version BIGINT, p_expected_page_version BIGINT,
    p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.restore_photobook_page(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_book_version BIGINT, p_expected_page_version BIGINT,
    p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.restore_photobook_page_template(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_recovery_id UUID, p_expected_book_version BIGINT,
    p_expected_page_version BIGINT, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.restore_photobook_page_template(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_recovery_id UUID, p_expected_book_version BIGINT,
    p_expected_page_version BIGINT, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.restore_photobook_publication(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_publication_id UUID, p_expected_book_version BIGINT, p_confirmed BOOLEAN)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.restore_photobook_publication(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_publication_id UUID, p_expected_book_version BIGINT, p_confirmed BOOLEAN) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.retain_diary_entry_version() FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.save_canvas_text(p_session TEXT, p_book UUID, p_page UUID,
    p_generation BIGINT, p_element UUID, p_epoch UUID, p_revision BIGINT, p_state BYTEA, p_text TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.save_canvas_text(p_session TEXT, p_book UUID, p_page UUID,
    p_generation BIGINT, p_element UUID, p_epoch UUID, p_revision BIGINT, p_state BYTEA, p_text TEXT)
    TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.set_photobook_archive(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_expected_version BIGINT, p_action TEXT, p_confirmed BOOLEAN)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.set_photobook_archive(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_expected_version BIGINT, p_action TEXT, p_confirmed BOOLEAN) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.set_photobook_archive_0223(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_expected_version BIGINT, p_action TEXT, p_confirmed BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.set_photobook_canvas_image_style(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_opacity DOUBLE PRECISION, p_border_color TEXT, p_border_width INTEGER, p_confirmed BOOLEAN,
    p_lease_token_hash TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.set_photobook_canvas_image_style(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_opacity DOUBLE PRECISION, p_border_color TEXT, p_border_width INTEGER, p_confirmed BOOLEAN,
    p_lease_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.set_photobook_canvas_shape_style(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_fill_color TEXT, p_border_color TEXT, p_border_width INTEGER, p_opacity DOUBLE PRECISION,
    p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.set_photobook_canvas_shape_style(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_fill_color TEXT, p_border_color TEXT, p_border_width INTEGER, p_opacity DOUBLE PRECISION,
    p_confirmed BOOLEAN, p_lease_token_hash TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.set_photobook_canvas_shape_style(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_fill_color TEXT, p_border_color TEXT, p_border_width INTEGER, p_opacity DOUBLE PRECISION,
    p_confirmed BOOLEAN, p_lease_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.set_photobook_copy_presence(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_copy_command UUID,
    p_expected_history_version BIGINT, p_is_present BOOLEAN, p_confirmed BOOLEAN, p_lease_token_hash
    TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.set_photobook_copy_presence(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_copy_command UUID,
    p_expected_history_version BIGINT, p_is_present BOOLEAN, p_confirmed BOOLEAN, p_lease_token_hash
    TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.set_photobook_orientation(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_expected_version BIGINT, p_orientation TEXT, p_confirmed BOOLEAN)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.set_photobook_orientation(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_expected_version BIGINT, p_orientation TEXT, p_confirmed BOOLEAN) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.set_photobook_page_access_mode(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_access_mode TEXT,
    p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.set_photobook_page_access_mode(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_access_mode TEXT,
    p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.set_photobook_page_background(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_color TEXT, p_confirmed
    BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.set_photobook_page_background(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_color TEXT, p_confirmed
    BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.set_photobook_page_background_choice(p_session_hash TEXT,
    p_command UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_background
    JSONB, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.set_photobook_page_background_choice(p_session_hash TEXT,
    p_command UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_background
    JSONB, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.set_photobook_page_element_state(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_hidden BOOLEAN, p_locked BOOLEAN, p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.set_photobook_page_element_state(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_hidden BOOLEAN, p_locked BOOLEAN, p_confirmed BOOLEAN, p_lease_token_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.set_photobook_page_element_state(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID,
    p_hidden BOOLEAN, p_locked BOOLEAN, p_confirmed BOOLEAN, p_lease_token_hash TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.set_photobook_page_image_crop(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_crop
    JSONB, p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.set_photobook_page_image_crop(p_session_hash TEXT, p_command
    UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_crop
    JSONB, p_confirmed BOOLEAN, p_lease_token_hash TEXT) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.set_photobook_page_image_crop(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_crop JSONB,
    p_confirmed BOOLEAN, p_lease_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.set_photobook_publish_grant(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_grantee_id UUID, p_can_publish BOOLEAN, p_expected_version BIGINT, p_confirmed
    BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.set_photobook_publish_grant(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_grantee_id UUID, p_can_publish BOOLEAN, p_expected_version BIGINT, p_confirmed
    BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.share_and_place_photobook_page_media(p_session_hash TEXT,
    p_command UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id
    UUID, p_media_id UUID, p_variant_id UUID, p_share_mode TEXT, p_confirmed BOOLEAN)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.share_and_place_photobook_page_media(p_session_hash TEXT,
    p_command UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id
    UUID, p_media_id UUID, p_variant_id UUID, p_share_mode TEXT, p_confirmed BOOLEAN) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.store_photobook_collaboration_update(p_session_hash TEXT,
    p_book_id UUID, p_page_id UUID, p_update_hash TEXT, p_update_bytes BYTEA)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.trash_photobook(p_session_hash TEXT, p_command UUID, p_book_id
    UUID, p_expected_version BIGINT, p_confirmed BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.trash_photobook(p_session_hash TEXT, p_command UUID, p_book_id
    UUID, p_expected_version BIGINT, p_confirmed BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.trash_photobook_0223(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_expected_version BIGINT, p_confirmed BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.unlink_diary_media(p_session_hash TEXT, p_command UUID,
    p_entry_id UUID, p_expected_version BIGINT, p_usage_id UUID) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.unlink_diary_media(p_session_hash TEXT, p_command UUID,
    p_entry_id UUID, p_expected_version BIGINT, p_usage_id UUID) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.unlink_photobook_page_media(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_confirmed
    BOOLEAN) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.unlink_photobook_page_media(p_session_hash TEXT, p_command UUID,
    p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id UUID, p_confirmed
    BOOLEAN) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.update_diary_entry(p_session_hash TEXT, p_command UUID,
    p_entry_id UUID, p_expected_version BIGINT, p_event_date DATE, p_title TEXT, p_body TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.update_diary_entry(p_session_hash TEXT, p_command UUID,
    p_entry_id UUID, p_expected_version BIGINT, p_event_date DATE, p_title TEXT, p_body TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.update_diary_entry_with_metadata(p_session_hash TEXT, p_command
    UUID, p_entry_id UUID, p_expected_version BIGINT, p_event_date DATE, p_title TEXT, p_body TEXT,
    p_mood TEXT, p_tags TEXT[]) FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.update_diary_entry_with_metadata(p_session_hash TEXT, p_command
    UUID, p_entry_id UUID, p_expected_version BIGINT, p_event_date DATE, p_title TEXT, p_body TEXT,
    p_mood TEXT, p_tags TEXT[]) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.update_photobook_page_element_layout(p_session_hash TEXT,
    p_command UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id
    UUID, p_layout JSONB, p_confirmed BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_photobook_page_element_layout(p_session_hash TEXT,
    p_command UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id
    UUID, p_layout JSONB, p_confirmed BOOLEAN, p_lease_token_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.update_photobook_page_element_layout(p_session_hash TEXT,
    p_command UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id
    UUID, p_layout JSONB, p_confirmed BOOLEAN, p_lease_token_hash TEXT) TO ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.update_photobook_page_element_transform(p_session_hash TEXT,
    p_command UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id
    UUID, p_rotation NUMERIC, p_layer_action TEXT, p_confirmed BOOLEAN)
    FROM PUBLIC;

REVOKE ALL ON FUNCTION app_internal.update_photobook_page_element_transform(p_session_hash TEXT,
    p_command UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id
    UUID, p_rotation NUMERIC, p_layer_action TEXT, p_confirmed BOOLEAN, p_lease_token_hash TEXT)
    FROM PUBLIC;
GRANT ALL ON FUNCTION app_internal.update_photobook_page_element_transform(p_session_hash TEXT,
    p_command UUID, p_book_id UUID, p_page_id UUID, p_expected_page_version BIGINT, p_element_id
    UUID, p_rotation NUMERIC, p_layer_action TEXT, p_confirmed BOOLEAN, p_lease_token_hash TEXT) TO
    ourspace_runtime;

REVOKE ALL ON FUNCTION app_internal.with_photobook_template_slots(p_content JSONB)
    FROM PUBLIC;
