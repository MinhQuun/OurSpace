-- Bucket List / Triggers

CREATE TRIGGER bucket_assignment_notices AFTER INSERT ON bucket_list.history FOR EACH ROW
    WHEN ((new.action = ANY (ARRAY['task.create'::TEXT, 'task.edit'::TEXT, 'task.delete'::TEXT,
    'milestone.delete'::TEXT, 'trash'::TEXT]))) EXECUTE FUNCTION bucket_list.sync_assignment_notices
    ();
