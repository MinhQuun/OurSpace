-- Bucket List / Indexes

CREATE INDEX achievements_by_goal ON bucket_list.achievements USING btree (goal_id, achieved_on DESC);

CREATE INDEX achievements_by_wish ON bucket_list.achievements USING btree (wish_id, achieved_on DESC);

CREATE INDEX confirmations_by_goal ON bucket_list.goal_confirmations
    USING btree (goal_id, definition);

CREATE INDEX export_requests_item ON bucket_list.export_requests USING btree (item_id);

CREATE INDEX goal_wishes_by_wish ON bucket_list.goal_wishes USING btree (wish_id);

CREATE INDEX history_by_item ON bucket_list.history USING btree (item_id, recorded_at DESC);

CREATE INDEX milestones_by_goal ON bucket_list.milestones USING btree (goal_id, "position");

CREATE UNIQUE INDEX pin_cover ON bucket_list.pins USING btree (item_id)
    WHERE cover;

CREATE UNIQUE INDEX pins_identity ON bucket_list.pins USING btree (item_id, COALESCE(evidence_for,
    item_id), kind, source_id);

CREATE INDEX pins_order ON bucket_list.pins USING btree (item_id, evidence_for, "position");

CREATE INDEX tasks_by_goal ON bucket_list.tasks USING btree (goal_id, milestone_id, "position");
