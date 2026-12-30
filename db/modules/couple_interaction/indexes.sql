-- Couple Interaction / Indexes

CREATE INDEX activity_events_occurred ON couple_interaction.activity_events
    USING btree (occurred_at DESC, id DESC);

CREATE INDEX activity_events_target ON couple_interaction.activity_events
    USING btree (source_module, target_type, target_id, occurred_at DESC);

CREATE INDEX audit_events_entity ON couple_interaction.audit_events
    USING btree (entity_id, occurred_at DESC, id DESC);

CREATE INDEX audit_events_target ON couple_interaction.audit_events
    USING btree (source_module, target_type, target_id, occurred_at DESC, id DESC);

CREATE INDEX comments_author_active ON couple_interaction.comments
USING btree (author_id, created_at DESC, id DESC) WHERE (state = 'active'::TEXT);

CREATE INDEX comments_root_created ON couple_interaction.comments
USING btree (root_id, created_at, id);

CREATE INDEX comments_target_created ON couple_interaction.comments
USING btree (source_module, target_type, target_id, created_at, id);

CREATE INDEX notification_refs_recipient_target ON couple_interaction.notification_refs
    USING btree (recipient_id, source_module, target_type, target_id, actor_id);

CREATE UNIQUE INDEX reactions_one_active_per_actor_target ON couple_interaction.reactions
    USING btree (source_module, target_type, target_id, actor_id) WHERE is_active;

CREATE INDEX reactions_target_active ON couple_interaction.reactions
    USING btree (source_module, target_type, target_id) WHERE is_active;
