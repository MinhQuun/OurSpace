-- Photobooks / Indexes

CREATE INDEX photobook_slot_changes_expiry ON app_internal.photobook_slot_changes
    USING btree (expires_at);

CREATE INDEX photobook_template_recovery_active_page_idx ON app_internal.photobook_template_recoveries
    USING btree (page_id, created_at DESC) WHERE (restored_at IS NULL);

CREATE INDEX diary_entries_owner_event_date ON photobooks.diary_entries
    USING btree (owner_id, event_date DESC, id DESC);

CREATE UNIQUE INDEX page_recoveries_one_active_page_idx ON photobooks.page_recoveries
    USING btree (page_id) WHERE (restored_at IS NULL);

CREATE INDEX photobook_collaboration_tickets_expiry_idx ON photobooks.photobook_collaboration_tickets
    USING btree (expires_at, token_hash) WHERE (revoked_at IS NULL);

CREATE INDEX photobook_collaboration_updates_page_order_idx ON photobooks.photobook_collaboration_updates
    USING btree (page_id, id);

CREATE INDEX photobook_element_edit_leases_expiry_idx ON photobooks.photobook_element_edit_leases
    USING btree (expires_at);

CREATE INDEX photobook_presence_tickets_expiry_idx ON photobooks.photobook_presence_tickets
    USING btree (expires_at, token_hash) WHERE (revoked_at IS NULL);
