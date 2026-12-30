-- Schema / Triggers

CREATE TRIGGER binary_object_identity BEFORE UPDATE ON app_internal.binary_objects FOR EACH ROW
    EXECUTE FUNCTION app_internal.guard_binary_object_identity();

CREATE TRIGGER m08_enqueue_letter AFTER INSERT ON app_internal.command_receipts FOR EACH ROW
    WHEN (((new.module = 'M08'::TEXT) AND (new.action = ANY (ARRAY['letter.schedule'::TEXT,
    'letter.send'::TEXT, 'letter.retry'::TEXT, 'item.resume'::TEXT])))) EXECUTE FUNCTION
    app_internal.m08_enqueue_letter();

CREATE TRIGGER m08_enqueue_surprise AFTER INSERT ON app_internal.command_receipts FOR EACH ROW
    WHEN (((new.module = 'M08'::TEXT) AND (new.action = ANY (ARRAY['surprise.schedule'::TEXT,
    'surprise.plan'::TEXT, 'item.resume'::TEXT])))) EXECUTE FUNCTION app_internal.m08_enqueue_surprise
    ();

CREATE TRIGGER m08_schedule_capsule AFTER INSERT ON app_internal.command_receipts FOR EACH ROW
    WHEN (((new.module = 'M08'::TEXT) AND (new.action = ANY (ARRAY['capsule.seal'::TEXT,
    'capsule.seal.full'::TEXT, 'item.resume'::TEXT])))) EXECUTE FUNCTION app_internal.m08_schedule_capsule
    ();
