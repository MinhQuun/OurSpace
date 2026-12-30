-- Special Moments / Indexes

CREATE INDEX m08_letters_due ON special_moments.love_letters USING btree (scheduled_at, id)
    WHERE (state = 'scheduled'::TEXT);

CREATE INDEX m08_letters_recipient ON special_moments.love_letters
    USING btree (recipient_id, state, delivered_at DESC);

CREATE INDEX m08_moments_date ON special_moments.moments USING btree (occurred_on DESC, id DESC);

CREATE INDEX m08_moments_timeline ON special_moments.moments USING btree (owner_id, occurred_on DESC,
    id DESC);

CREATE UNIQUE INDEX m08_one_pending_deletion ON special_moments.deletion_requests
    USING btree (requester_id, media_id) NULLS NOT DISTINCT WHERE (state <> ALL (ARRAY['rejected'::TEXT,
    'completed'::TEXT, 'failed'::TEXT]));

CREATE INDEX m08_recipient_due ON special_moments.time_capsules USING btree (recipient_id, unlock_at)
    WHERE ((revoked_at IS NULL) AND (cancelled_at IS NULL));

CREATE INDEX m08_secret_surprises_owner_state ON special_moments.secret_surprises
    USING btree (owner_id, state, reveal_at, id);

CREATE INDEX m08_secret_surprises_recipient_state ON special_moments.secret_surprises
    USING btree (recipient_id, state, reveal_at, id);
