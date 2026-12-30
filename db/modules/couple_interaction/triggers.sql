-- Couple Interaction / Triggers

CREATE TRIGGER audit_events_append_only BEFORE DELETE OR UPDATE ON couple_interaction.audit_events
    FOR EACH ROW EXECUTE FUNCTION app_internal.m09_guard_append_only();

CREATE TRIGGER comment_revisions_append_only BEFORE DELETE OR UPDATE ON couple_interaction.comment_revisions
    FOR EACH ROW EXECUTE FUNCTION app_internal.m09_guard_append_only();

CREATE TRIGGER reaction_types_immutable BEFORE INSERT OR DELETE OR UPDATE ON couple_interaction.reaction_types
    FOR EACH ROW EXECUTE FUNCTION app_internal.m09_guard_reaction_types();
