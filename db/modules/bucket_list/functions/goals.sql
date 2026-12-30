-- Bucket List / Goals

CREATE FUNCTION bucket_list.change_achievement(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    op TEXT := q->>'op';
    item_id_arg UUID := (q->>'id')::UUID;
    rev BIGINT := (q->>'version')::BIGINT;
    r account_platform.resources;
    src_goal bucket_list.goals;
    item bucket_list.items;
    ach bucket_list.achievements;
    achieved_text TEXT;
    achieved_val DATE;
    title_text TEXT;
    method_val TEXT;
    def_val INTEGER;
    condition_val JSONB := '{}'::JSONB;
BEGIN
    r := bucket_list.require_item_access(h, item_id_arg, 'edit');
    IF r.module <> 'M06' OR r.kind NOT IN ('goal', 'wish') THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF r.version IS DISTINCT FROM rev THEN
        RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO STRICT item FROM bucket_list.items WHERE id = item_id_arg;
    IF item.is_archived THEN
        RAISE EXCEPTION 'inactive' USING ERRCODE = '42501';
    END IF;
    IF op = 'achievement.create' THEN
        achieved_text := btrim(COALESCE(q->>'achievedOn', ''));
        IF achieved_text = '' OR achieved_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
            RAISE EXCEPTION 'invalid date' USING ERRCODE = '22023';
        END IF;
        achieved_val := achieved_text::DATE;
        title_text := COALESCE(NULLIF(btrim(COALESCE(q->>'title', '')), ''), item.title);
        IF r.kind = 'goal' THEN
            SELECT * INTO src_goal FROM bucket_list.goals WHERE id = item_id_arg;
            IF src_goal.state <> 'completed' THEN
                RAISE EXCEPTION 'invalid state' USING ERRCODE = '22023';
            END IF;
            method_val := src_goal.method;
            def_val := src_goal.completed_definition;
            condition_val := jsonb_build_object('definition', def_val,
                'method', src_goal.method, 'completedAt', src_goal.completed_at,
                'criteria', src_goal.criteria, 'current', src_goal.current_value, 'target', src_goal.target,
                'unit', src_goal.unit, 'checklist', bucket_list.goal_checklist(src_goal),
                'confirmations', bucket_list.goal_confirmations_json(src_goal));
        ELSE
            IF item.status IS DISTINCT FROM 'fulfilled' THEN
                RAISE EXCEPTION 'invalid state' USING ERRCODE = '22023';
            END IF;
            method_val := NULL;
            def_val := NULL;
        END IF;
        INSERT INTO bucket_list.achievements(owner_id, goal_id, wish_id, title, note,
            achieved_on, goal_definition, method, condition, created_by)
        VALUES (r.owner_id,
            CASE WHEN r.kind = 'goal' THEN item_id_arg END,
            CASE WHEN r.kind = 'wish' THEN item_id_arg END,
            title_text, COALESCE(q->>'note', ''), achieved_val, def_val, method_val,
            condition_val, actor) RETURNING * INTO ach;
        UPDATE account_platform.resources SET version = version+1 WHERE id = item_id_arg;
        UPDATE bucket_list.items SET updated_at = clock_timestamp()
            WHERE id = item_id_arg;
        INSERT INTO bucket_list.history(item_id, actor_id, action, details)
        VALUES (item_id_arg, actor, op, jsonb_build_object('achievementId', ach.id,
            'title', title_text, 'achievedOn', achieved_val, 'goalDefinition', def_val));
    ELSIF op = 'achievement.delete' THEN
        SELECT * INTO ach FROM bucket_list.achievements
        WHERE id = NULLIF(q->>'achievement', '')::UUID
            AND (goal_id = item_id_arg OR wish_id = item_id_arg);
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        DELETE FROM bucket_list.achievements WHERE id = ach.id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = item_id_arg;
        UPDATE bucket_list.items SET updated_at = clock_timestamp()
            WHERE id = item_id_arg;
        INSERT INTO bucket_list.history(item_id, actor_id, action, details)
        VALUES (item_id_arg, actor, op, jsonb_build_object('achievementId', ach.id,
            'title', ach.title, 'achievedOn', ach.achieved_on));
    ELSE
        RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
    END IF;
    RETURN item_id_arg;
END
$_$;

CREATE FUNCTION bucket_list.change_goal(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    op TEXT := q->>'op';
    target_id UUID := (q->>'id')::UUID;
    rev BIGINT := (q->>'version')::BIGINT;
    r account_platform.resources;
    old_goal bucket_list.goals;
    g bucket_list.goals;
    new_method TEXT := q->>'method';
    new_criteria TEXT := btrim(COALESCE(q->>'criteria', ''));
    new_target NUMERIC;
    new_unit TEXT;
    new_metric TEXT;
    new_from DATE;
    new_until DATE;
    new_participant TEXT := 'visible';
    new_confirmation_mode TEXT;
    new_deadline DATE;
    deadline_text TEXT := NULLIF(btrim(COALESCE(q->>'deadline', '')), '');
    from_text TEXT := NULLIF(btrim(COALESCE(q->>'from', '')), '');
    until_text TEXT := NULLIF(btrim(COALESCE(q->>'until', '')), '');
    old_source UUID;
    new_source UUID;
    changed BOOLEAN := FALSE;
BEGIN
    IF q ?| ARRAY['actor', 'actorId', 'confirmAs', 'confirmedBy'] THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF op = 'goal.create' THEN
        target_id := gen_random_uuid();
        new_confirmation_mode := COALESCE(NULLIF(btrim(COALESCE(q->>'confirmationMode', '')), ''),
            'owner');
        IF new_method IS NULL OR new_method NOT IN ('numeric', 'checklist', 'outcome', 'linked')
            THEN
            RAISE EXCEPTION 'invalid method' USING ERRCODE = '22023';
        END IF;
        IF new_confirmation_mode NOT IN ('owner', 'both') THEN
            RAISE EXCEPTION 'invalid confirmation mode' USING ERRCODE = '22023';
        END IF;
        INSERT INTO account_platform.resources(id, module, kind, owner_id)
        VALUES (target_id, 'M06', 'goal', actor);
        INSERT INTO bucket_list.items(id, title) VALUES (target_id, btrim(q->>'title'));
        INSERT INTO bucket_list.goals(id, method, state, confirmation_mode)
        VALUES (target_id, new_method, 'draft', new_confirmation_mode)
            RETURNING * INTO g;
    ELSE
        r := bucket_list.require_item_access(h, target_id,
            CASE WHEN op IN ('goal.pause', 'goal.resume', 'goal.cancel', 'goal.reopen') THEN 'owner'
            ELSE 'edit' END);
        IF r.kind <> 'goal' OR NOT EXISTS (
            SELECT FROM bucket_list.items WHERE id = target_id AND NOT is_archived)
        THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF r.version IS DISTINCT FROM rev THEN
            RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
        END IF;
        SELECT * INTO STRICT g FROM bucket_list.goals WHERE id = target_id;
        old_goal := g;
        IF g.state IN ('completed', 'cancelled') AND op <> 'goal.reopen' THEN
            RAISE EXCEPTION 'inactive' USING ERRCODE = '42501';
        END IF;
    END IF;

    IF op IN ('goal.create', 'goal.edit') THEN
        IF new_method IS NULL OR new_method NOT IN ('numeric', 'checklist', 'outcome', 'linked')
            THEN
            RAISE EXCEPTION 'invalid method' USING ERRCODE = '22023';
        END IF;
        new_confirmation_mode := COALESCE(
            NULLIF(btrim(COALESCE(q->>'confirmationMode', '')), ''),
            CASE WHEN old_goal.id IS NULL THEN 'owner' ELSE old_goal.confirmation_mode END);
        IF new_confirmation_mode NOT IN ('owner', 'both') THEN
            RAISE EXCEPTION 'invalid confirmation mode' USING ERRCODE = '22023';
        END IF;
        IF deadline_text IS NOT NULL AND deadline_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
            RAISE EXCEPTION 'invalid date' USING ERRCODE = '22023';
        END IF;
        IF from_text IS NOT NULL AND from_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
            RAISE EXCEPTION 'invalid date' USING ERRCODE = '22023';
        END IF;
        IF until_text IS NOT NULL AND until_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
            RAISE EXCEPTION 'invalid date' USING ERRCODE = '22023';
        END IF;
        IF new_method IN ('numeric', 'linked') AND q->>'target' IS NOT NULL
            AND jsonb_typeof(q->'target') <> 'number' THEN
            RAISE EXCEPTION 'invalid target' USING ERRCODE = '22023';
        END IF;
        IF q->>'current' IS NOT NULL AND jsonb_typeof(q->'current') <> 'number' THEN
            RAISE EXCEPTION 'invalid current' USING ERRCODE = '22023';
        END IF;
        new_deadline := deadline_text::DATE;
        new_target := CASE WHEN new_method IN ('numeric', 'linked')
        THEN (q->>'target')::NUMERIC END;
        new_unit := CASE WHEN new_method = 'numeric'
        THEN NULLIF(btrim(q->>'unit'), '') END;
        new_metric := CASE WHEN new_method = 'linked'
        THEN NULLIF(btrim(q->>'metric'), '') END;
        new_from := CASE WHEN new_method = 'linked' THEN from_text::DATE END;
        new_until := CASE WHEN new_method = 'linked' THEN until_text::DATE END;
        new_participant := CASE WHEN new_method = 'linked'
        THEN COALESCE(NULLIF(q->>'participant', ''), 'visible') ELSE 'visible' END;
        IF new_metric IS NOT NULL AND new_metric NOT IN ('places', 'visits', 'trip') THEN
            RAISE EXCEPTION 'invalid metric' USING ERRCODE = '22023';
        END IF;
        IF new_participant NOT IN ('visible', 'owner') THEN
            RAISE EXCEPTION 'invalid participant' USING ERRCODE = '22023';
        END IF;

        SELECT source_id INTO old_source FROM bucket_list.goal_sources
            WHERE goal_id = target_id;
        IF new_metric IS NOT NULL THEN
            new_source := CASE WHEN q ? 'sourceId' THEN (q->>'sourceId')::UUID
            WHEN new_metric = old_goal.metric THEN old_source END;
            IF new_metric = 'trip' THEN
                new_target := 1;
                new_from := NULL;
                new_until := NULL;
                new_participant := 'visible';
                IF new_source IS NULL AND (g.state <> 'draft' OR COALESCE((q->>'activate')::BOOLEAN,
                    FALSE)) THEN
                    RAISE EXCEPTION 'invalid source' USING ERRCODE = '22023';
                END IF;
            END IF;
            -- Omission preserves an opaque reference only for a metadata edit.
            -- A supplied UUID, activation or changed definition still needs read access.
            IF new_source IS NOT NULL AND (
                q ? 'sourceId' OR COALESCE((q->>'activate')::BOOLEAN, FALSE)
                OR
                (new_method, new_criteria, new_target, new_unit, new_metric, new_from, new_until,
                new_participant, new_confirmation_mode) IS DISTINCT
                FROM
                (old_goal.method, old_goal.criteria, old_goal.target, old_goal.unit, old_goal.metric,
                old_goal.from_date, old_goal.until_date, old_goal.participant, old_goal.confirmation_mode)
            ) THEN
                PERFORM 1 FROM account_platform.resources src WHERE src.id = new_source
                    AND src.deleted_at IS NULL
                    AND ((new_metric = 'trip' AND src.module = 'M04'
                    AND src.kind = 'trip'
                    AND EXISTS (SELECT FROM travel_planner.trips WHERE id = src.id))
                    OR (new_metric IN ('visits', 'places') AND src.module = 'M03'
                    AND src.kind = 'place'
                    AND EXISTS (SELECT FROM food_places.places WHERE id = src.id))) FOR SHARE;
                IF NOT FOUND OR NOT app_internal.can_read_resource(h, new_source) THEN
                    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
                END IF;
            END IF;
        END IF;
        IF new_source IS DISTINCT FROM old_source THEN
            DELETE FROM bucket_list.goal_sources WHERE goal_id = target_id;
            IF new_source IS NOT NULL THEN
                INSERT INTO bucket_list.goal_sources(goal_id, source_id)
                    VALUES (target_id, new_source);
            END IF;
        END IF;

        IF old_goal.id IS NOT NULL AND (
            new_method, new_criteria, new_target, new_unit, new_metric, new_from, new_until,
            new_participant, new_confirmation_mode, new_source
        ) IS DISTINCT FROM (
            old_goal.method, old_goal.criteria, old_goal.target, old_goal.unit, old_goal.metric,
            old_goal.from_date, old_goal.until_date, old_goal.participant, old_goal.confirmation_mode,
            old_source
        ) THEN
            IF old_goal.state <> 'draft'
                AND NOT COALESCE((q->>'acceptChange')::BOOLEAN, FALSE)
            THEN
                RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
            END IF;
            changed := TRUE;
        END IF;

        g.method := new_method;
        g.criteria := new_criteria;
        g.deadline_date := new_deadline;
        g.target := new_target;
        g.unit := new_unit;
        g.metric := new_metric;
        g.from_date := new_from;
        g.until_date := new_until;
        g.participant := new_participant;
        g.confirmation_mode := new_confirmation_mode;
        g.current_value := NULL;
        IF new_method = 'numeric' THEN
            IF old_goal.id IS NULL OR old_goal.state = 'draft'
                OR old_goal.method <> 'numeric'
                OR old_goal.unit IS DISTINCT FROM new_unit
            THEN
                g.current_value := CASE WHEN q->>'current' IS NOT NULL
                THEN (q->>'current')::NUMERIC END;
            ELSIF q->>'current' IS NOT NULL THEN
                g.current_value := (q->>'current')::NUMERIC;
            ELSE
                g.current_value := old_goal.current_value;
            END IF;
        END IF;
        IF COALESCE((q->>'activate')::BOOLEAN, FALSE) AND g.state = 'draft' THEN
            g.state := 'active';
        END IF;
        IF changed THEN
            g.definition := old_goal.definition+1;
            g.outcome_met := FALSE;
        END IF;
    ELSIF op = 'goal.progress' THEN
        IF g.state <> 'active' THEN
            RAISE EXCEPTION 'invalid state' USING ERRCODE = '22023';
        ELSIF g.method = 'numeric' THEN
            IF jsonb_typeof(q->'current') <> 'number' THEN
                RAISE EXCEPTION 'invalid current' USING ERRCODE = '22023';
            END IF;
            g.current_value := (q->>'current')::NUMERIC;
        ELSIF g.method = 'outcome' THEN
            IF jsonb_typeof(q->'met') IS DISTINCT FROM 'boolean' THEN
                RAISE EXCEPTION 'invalid outcome' USING ERRCODE = '22023';
            END IF;
            g.outcome_met := (q->>'met')::BOOLEAN;
        ELSE
            RAISE EXCEPTION 'invalid method' USING ERRCODE = '22023';
        END IF;
    ELSIF op = 'goal.pause' AND g.state = 'active' THEN
        g.state := 'paused';
    ELSIF op = 'goal.resume' AND g.state = 'paused' THEN
        g.state := 'active';
    ELSIF op = 'goal.cancel' AND g.state IN ('draft', 'active', 'paused') THEN
        g.state := 'cancelled';
    ELSIF op = 'goal.confirm' THEN
        IF g.state <> 'active' THEN
            RAISE EXCEPTION 'invalid state' USING ERRCODE = '22023';
        END IF;
        IF bucket_list.goal_ready(h, g) IS NOT TRUE THEN
            RAISE EXCEPTION 'invalid progress' USING ERRCODE = '22023';
        END IF;
        IF g.confirmation_mode = 'owner' THEN
            IF actor <> r.owner_id THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
        ELSE
            IF actor <> r.owner_id AND NOT EXISTS (
                SELECT FROM account_platform.resource_grants rg
                JOIN account_platform.couple_spaces s ON s.id = rg.space_id
                AND s.state = 'active'
                WHERE rg.resource_id = target_id AND rg.grantee_id = actor
                AND rg.revoked_at IS NULL AND rg.role = 'editor')
            THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            IF NOT EXISTS (
                SELECT FROM account_platform.resource_grants rg
                JOIN account_platform.couple_spaces s ON s.id = rg.space_id
                AND s.state = 'active'
                WHERE rg.resource_id = target_id AND rg.revoked_at IS NULL
                AND rg.role = 'editor')
            THEN
                RAISE EXCEPTION 'confirmation required' USING ERRCODE = '22023';
            END IF;
        END IF;
        IF EXISTS (SELECT FROM bucket_list.goal_confirmations c
            WHERE c.goal_id = target_id AND c.actor_id = actor AND c.definition = g.definition)
        THEN
            RETURN target_id;
        END IF;
        INSERT INTO bucket_list.goal_confirmations(goal_id, actor_id, definition)
        VALUES (target_id, actor, g.definition);
        IF g.confirmation_mode = 'owner' THEN
            g.state := 'completed';
            g.completed_at := clock_timestamp();
            g.completed_definition := g.definition;
            g.completion_actor := actor;
        ELSIF EXISTS (
            SELECT FROM account_platform.resource_grants rg
            JOIN account_platform.couple_spaces s ON s.id = rg.space_id
            AND s.state = 'active'
            WHERE rg.resource_id = target_id AND rg.revoked_at IS NULL
            AND rg.role = 'editor'
            AND NOT EXISTS (SELECT FROM bucket_list.goal_confirmations c
            WHERE c.goal_id = target_id AND c.actor_id = rg.grantee_id
            AND c.definition = g.definition))
            OR NOT EXISTS (SELECT FROM bucket_list.goal_confirmations c
            WHERE c.goal_id = target_id AND c.actor_id = r.owner_id
            AND c.definition = g.definition)
        THEN
            NULL;
        ELSE
            g.state := 'completed';
            g.completed_at := clock_timestamp();
            g.completed_definition := g.definition;
            g.completion_actor := actor;
        END IF;
    ELSIF op = 'goal.reopen' THEN
        IF g.state <> 'completed' THEN
            RAISE EXCEPTION 'invalid state' USING ERRCODE = '22023';
        END IF;
        IF actor <> r.owner_id THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF g.method IN ('numeric', 'linked') THEN
            IF q->>'target' IS NULL OR jsonb_typeof(q->'target') <> 'number' THEN
                RAISE EXCEPTION 'invalid target' USING ERRCODE = '22023';
            END IF;
            g.target := (q->>'target')::NUMERIC;
        ELSIF NULLIF(btrim(COALESCE(q->>'criteria', '')), '') IS NOT NULL THEN
            g.criteria := btrim(q->>'criteria');
        END IF;
        IF q ? 'deadline' THEN
            IF deadline_text IS NOT NULL AND deadline_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
                RAISE EXCEPTION 'invalid date' USING ERRCODE = '22023';
            END IF;
            g.deadline_date := deadline_text::DATE;
        END IF;
        IF q ? 'current' THEN
            IF jsonb_typeof(q->'current') <> 'number' THEN
                RAISE EXCEPTION 'invalid current' USING ERRCODE = '22023';
            END IF;
            g.current_value := (q->>'current')::NUMERIC;
        END IF;
        g.state := 'active';
        g.definition := old_goal.definition+1;
        g.completed_at := NULL;
        g.completed_definition := NULL;
        g.completion_actor := NULL;
        IF g.method = 'outcome' THEN
            g.outcome_met := FALSE;
        END IF;
    ELSE
        RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
    END IF;

    IF op IN ('goal.progress', 'goal.edit') AND NOT changed AND
    (old_goal.current_value, old_goal.outcome_met) IS DISTINCT FROM (g.current_value, g.outcome_met)
        AND EXISTS (SELECT FROM bucket_list.goal_confirmations WHERE goal_id = g.id
        AND definition = g.definition)
    THEN
        g.definition := g.definition+1;
    END IF;
    PERFORM bucket_list.validate_goal(g);
    IF op IN ('goal.create', 'goal.edit') THEN
        UPDATE bucket_list.items SET title = btrim(q->>'title'),
            description = COALESCE(q->>'description', ''),
            category = CASE WHEN q ? 'category' THEN btrim(COALESCE(q->>'category', ''))
        ELSE category END,
            priority = CASE WHEN q ? 'priority' THEN COALESCE(q->>'priority', '')
        ELSE priority END,
            tags = CASE WHEN q ? 'tags' THEN ARRAY(SELECT DISTINCT btrim(value)
            FROM jsonb_array_elements_text(q->'tags') WHERE btrim(value) <> '')
        ELSE tags END
        WHERE id = target_id;
    END IF;
    UPDATE bucket_list.goals SET state = g.state, method = g.method, criteria = g.criteria,
        definition = g.definition, target = g.target, unit = g.unit, current_value = g.current_value,
        deadline_date = g.deadline_date, metric = g.metric, from_date = g.from_date,
        until_date = g.until_date, participant = g.participant, outcome_met = g.outcome_met,
        confirmation_mode = g.confirmation_mode, completed_at = g.completed_at,
        completed_definition = g.completed_definition, completion_actor = g.completion_actor
    WHERE id = target_id;
    IF op <> 'goal.create' THEN
        UPDATE account_platform.resources SET version = version+1 WHERE id = target_id;
    END IF;
    UPDATE bucket_list.items SET updated_at = clock_timestamp() WHERE id = target_id;
    INSERT INTO bucket_list.history(item_id, actor_id, action, details)
    VALUES (target_id, actor, op, jsonb_build_object(
        'source', 'manual',
        'old', CASE WHEN old_goal.id IS NULL THEN NULL ELSE to_jsonb(old_goal) END,
        'new', to_jsonb(g),
        'reason', NULLIF(btrim(COALESCE(q->>'reason', '')), '')));
    IF op = 'goal.create' AND q->>'wish' IS NOT NULL THEN
        PERFORM bucket_list.attach_wish(h, actor, target_id, q);
    END IF;
    RETURN target_id;
END
$_$;

CREATE FUNCTION bucket_list.change_goal_work(h TEXT, actor UUID, q JSONB)
RETURNS UUID
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $_$
DECLARE
    op TEXT := q->>'op';
    item_id_arg UUID := (q->>'id')::UUID;
    r account_platform.resources;
    g bucket_list.goals;
    m bucket_list.milestones;
    t bucket_list.tasks;
    new_id UUID;
    can_edit BOOLEAN;
    title_text TEXT;
    criteria_text TEXT;
    due_text TEXT;
    due_val DATE;
    person UUID;
    people UUID[];
    p UUID;
    ids UUID[];
    cnt INT;
    distinct_cnt INT;
    idx INT;
    i INT;
    pos BIGINT;
    new_status TEXT;
    old_status TEXT;
    out_scope BOOLEAN;
    milestone_val UUID;
    task_action TEXT;
    affected INT;
    old_details JSONB;
    new_details JSONB;
BEGIN
    r := bucket_list.require_item_access(h, item_id_arg,
        CASE WHEN actor = (SELECT owner_id FROM account_platform.resources
        WHERE id = item_id_arg)
        THEN 'owner' ELSE 'read' END);
    IF r.kind <> 'goal' OR r.module <> 'M06' THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
    IF EXISTS (SELECT FROM bucket_list.items WHERE id = item_id_arg
        AND is_archived) THEN
        RAISE EXCEPTION 'inactive' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO STRICT g FROM bucket_list.goals WHERE id = item_id_arg;
    IF g.state IN ('completed', 'cancelled') THEN
        RAISE EXCEPTION 'inactive' USING ERRCODE = '42501';
    END IF;
    IF op NOT IN ('milestone.create', 'task.create')
        AND r.version IS DISTINCT FROM (q->>'version')::BIGINT THEN
        RAISE EXCEPTION 'conflict' USING ERRCODE = '40001';
    END IF;
    can_edit := actor = r.owner_id OR EXISTS (
        SELECT FROM account_platform.resource_grants rg
        JOIN account_platform.couple_spaces s ON s.id = rg.space_id
        AND s.state = 'active'
        WHERE rg.resource_id = item_id_arg AND rg.grantee_id = actor
        AND rg.revoked_at IS NULL AND rg.role = 'editor');

    IF g.method = 'checklist' AND op IN ('task.create', 'task.status', 'task.edit', 'task.delete',
        'milestone.delete')
        AND EXISTS (SELECT FROM bucket_list.goal_confirmations c WHERE c.goal_id = g.id
        AND c.definition = g.definition)
    THEN
        UPDATE bucket_list.goals SET definition = definition+1 WHERE id = g.id
            RETURNING * INTO g;
    END IF;
    IF op = 'milestone.create' THEN
        IF NOT can_edit THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        title_text := btrim(COALESCE(q->>'title', ''));
        IF title_text !~ '[^[:space:]]' THEN
            RAISE EXCEPTION 'invalid title' USING ERRCODE = '22023';
        END IF;
        due_text := NULLIF(btrim(COALESCE(q->>'due', '')), '');
        IF due_text IS NOT NULL AND due_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
            RAISE EXCEPTION 'invalid date' USING ERRCODE = '22023';
        END IF;
        person := NULLIF(q->>'owner', '')::UUID;
        PERFORM bucket_list.check_goal_person(item_id_arg, r.owner_id, person);
        SELECT COALESCE(max(position), 0)+1 INTO pos
        FROM bucket_list.milestones WHERE goal_id = item_id_arg;
        INSERT INTO bucket_list.milestones(goal_id, title, criteria, owner_id, due_date, position)
        VALUES (item_id_arg, title_text, btrim(COALESCE(q->>'criteria', '')), person,
            due_text::DATE, pos) RETURNING id INTO new_id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = item_id_arg;
        UPDATE bucket_list.items SET updated_at = clock_timestamp()
            WHERE id = item_id_arg;
        INSERT INTO bucket_list.history(item_id, actor_id, action, details)
        VALUES (item_id_arg, actor, op, jsonb_build_object('milestoneId', new_id,
            'title', title_text, 'criteria', btrim(COALESCE(q->>'criteria', '')),
            'due', due_text, 'position', pos));
    ELSIF op = 'milestone.edit' THEN
        IF NOT can_edit THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO m FROM bucket_list.milestones
        WHERE id = (q->>'milestone')::UUID AND goal_id = item_id_arg FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        title_text := CASE WHEN q ? 'title' THEN btrim(COALESCE(q->>'title', ''))
        ELSE m.title END;
        IF title_text !~ '[^[:space:]]' THEN
            RAISE EXCEPTION 'invalid title' USING ERRCODE = '22023';
        END IF;
        criteria_text := CASE WHEN q ? 'criteria' THEN btrim(COALESCE(q->>'criteria', ''))
        ELSE m.criteria END;
        due_val := m.due_date;
        IF q ? 'due' THEN
            due_text := NULLIF(btrim(COALESCE(q->>'due', '')), '');
            IF due_text IS NOT NULL AND due_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
                RAISE EXCEPTION 'invalid date' USING ERRCODE = '22023';
            END IF;
            due_val := due_text::DATE;
        END IF;
        IF q ? 'owner' THEN
            person := NULLIF(q->>'owner', '')::UUID;
            PERFORM bucket_list.check_goal_person(item_id_arg, r.owner_id, person);
        ELSE
            person := m.owner_id;
        END IF;
        new_status := CASE WHEN q ? 'status' THEN COALESCE(q->>'status', '')
        ELSE m.status END;
        IF new_status NOT IN ('not_started', 'in_progress', 'completed', 'skipped', 'cancelled')
            THEN
            RAISE EXCEPTION 'invalid status' USING ERRCODE = '22023';
        END IF;
        old_details := jsonb_build_object('id', m.id, 'title', m.title, 'status', m.status,
            'criteria', m.criteria, 'due', m.due_date, 'owner', m.owner_id);
        UPDATE bucket_list.milestones SET title = title_text, criteria = criteria_text,
            owner_id = person, due_date = due_val, status = new_status,
            completed_at = CASE WHEN new_status = 'completed'
        THEN COALESCE(m.completed_at, clock_timestamp()) ELSE NULL END,
            updated_at = clock_timestamp()
        WHERE id = m.id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = item_id_arg;
        UPDATE bucket_list.items SET updated_at = clock_timestamp()
            WHERE id = item_id_arg;
        INSERT INTO bucket_list.history(item_id, actor_id, action, details)
        VALUES (item_id_arg, actor, op, jsonb_build_object('milestoneId', m.id,
            'old', old_details, 'new', jsonb_build_object('title', title_text,
            'status', new_status, 'criteria', criteria_text, 'due', due_val, 'owner', person)));
    ELSIF op = 'milestone.delete' THEN
        IF NOT can_edit THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO m FROM bucket_list.milestones
        WHERE id = (q->>'milestone')::UUID AND goal_id = item_id_arg FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT count(*)::INT INTO affected
        FROM bucket_list.tasks WHERE milestone_id = m.id;
        IF affected > 0 THEN
            task_action := q->>'taskAction';
            IF task_action IS NULL OR task_action NOT IN ('detach', 'move', 'delete') THEN
                RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
            END IF;
            IF task_action = 'detach' THEN
                SELECT COALESCE(max(position), 0) INTO pos FROM bucket_list.tasks
                WHERE goal_id = item_id_arg AND milestone_id IS NULL;
                UPDATE bucket_list.tasks src SET milestone_id = NULL, position = pos+ordered.rn,
                    updated_at = clock_timestamp()
                FROM (SELECT id, row_number() OVER(ORDER BY position, created_at, id) rn
                    FROM bucket_list.tasks WHERE milestone_id = m.id) ordered
                WHERE src.id = ordered.id;
            ELSIF task_action = 'move' THEN
                milestone_val := NULLIF(q->>'moveTo', '')::UUID;
                IF milestone_val IS NULL OR milestone_val = m.id OR NOT EXISTS (
                    SELECT FROM bucket_list.milestones WHERE id = milestone_val
                    AND goal_id = item_id_arg)
                THEN
                    RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
                END IF;
                SELECT COALESCE(max(position), 0) INTO pos
                FROM bucket_list.tasks WHERE goal_id = item_id_arg
                    AND milestone_id = milestone_val;
                UPDATE bucket_list.tasks src SET milestone_id = milestone_val,
                    position = pos+ordered.rn, updated_at = clock_timestamp()
                FROM (SELECT id, row_number() OVER(ORDER BY position, created_at, id) rn
                    FROM bucket_list.tasks WHERE milestone_id = m.id) ordered
                WHERE src.id = ordered.id;
            ELSE
                DELETE FROM bucket_list.task_assignees
                WHERE task_id IN (SELECT id FROM bucket_list.tasks
                    WHERE milestone_id = m.id);
                DELETE FROM bucket_list.tasks WHERE milestone_id = m.id;
            END IF;
        END IF;
        DELETE FROM bucket_list.milestones WHERE id = m.id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = item_id_arg;
        UPDATE bucket_list.items SET updated_at = clock_timestamp()
            WHERE id = item_id_arg;
        INSERT INTO bucket_list.history(item_id, actor_id, action, details)
        VALUES (item_id_arg, actor, op, jsonb_build_object('milestoneId', m.id, 'title', m.title,
            'taskCount', affected, 'taskAction', task_action));
    ELSIF op = 'milestone.reorder' THEN
        IF NOT can_edit THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF q->'ids' IS NULL OR jsonb_typeof(q->'ids') <> 'array' THEN
            RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
        END IF;
        SELECT array_agg(x::UUID ORDER BY ord), count(*), count(DISTINCT x::UUID)
        INTO ids, cnt, distinct_cnt
        FROM jsonb_array_elements_text(q->'ids') WITH ORDINALITY AS input(x, ord);
        IF COALESCE(cnt, 0) <> COALESCE(distinct_cnt, 0)
            OR COALESCE(cnt, 0) <> (SELECT count(*) FROM bucket_list.milestones
            WHERE goal_id = item_id_arg)
            OR EXISTS (SELECT FROM unnest(COALESCE(ids, '{}'::UUID[])) x
            WHERE NOT EXISTS (SELECT FROM bucket_list.milestones
            WHERE id = x AND goal_id = item_id_arg))
        THEN
            RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
        END IF;
        FOR i IN 1..COALESCE(array_length(ids, 1), 0) LOOP
            UPDATE bucket_list.milestones SET position = i, updated_at = clock_timestamp()
            WHERE id = ids[i] AND goal_id = item_id_arg;
        END LOOP;
        UPDATE account_platform.resources SET version = version+1 WHERE id = item_id_arg;
        UPDATE bucket_list.items SET updated_at = clock_timestamp()
            WHERE id = item_id_arg;
        INSERT INTO bucket_list.history(item_id, actor_id, action, details)
        VALUES (item_id_arg, actor, op, jsonb_build_object('ids', to_jsonb(ids)));
    ELSIF op = 'task.create' THEN
        IF NOT can_edit THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        title_text := btrim(COALESCE(q->>'title', ''));
        IF title_text !~ '[^[:space:]]' THEN
            RAISE EXCEPTION 'invalid title' USING ERRCODE = '22023';
        END IF;
        milestone_val := NULLIF(q->>'milestone', '')::UUID;
        IF milestone_val IS NOT NULL AND NOT EXISTS (
            SELECT FROM bucket_list.milestones WHERE id = milestone_val
            AND goal_id = item_id_arg)
        THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        due_text := NULLIF(btrim(COALESCE(q->>'due', '')), '');
        IF due_text IS NOT NULL AND due_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
            RAISE EXCEPTION 'invalid date' USING ERRCODE = '22023';
        END IF;
        people := '{}'::UUID[];
        IF q ? 'assignees' THEN
            IF q->'assignees' IS NULL OR jsonb_typeof(q->'assignees') <> 'array' THEN
                RAISE EXCEPTION 'invalid assignees' USING ERRCODE = '22023';
            END IF;
            SELECT array_agg(DISTINCT x::UUID) INTO people
            FROM jsonb_array_elements_text(q->'assignees') x;
            IF COALESCE(array_length(people, 1), 0) > 2
                OR COALESCE(array_length(people, 1), 0)
            <> (SELECT count(*) FROM jsonb_array_elements_text(q->'assignees'))
            THEN
                RAISE EXCEPTION 'invalid assignees' USING ERRCODE = '22023';
            END IF;
            FOREACH p IN ARRAY COALESCE(people, '{}'::UUID[]) LOOP
                PERFORM bucket_list.check_goal_person(item_id_arg, r.owner_id, p);
            END LOOP;
        END IF;
        SELECT COALESCE(max(position), 0)+1 INTO pos
        FROM bucket_list.tasks WHERE goal_id = item_id_arg
            AND milestone_id IS NOT DISTINCT FROM milestone_val;
        INSERT INTO bucket_list.tasks(goal_id, milestone_id, title, description, notes,
            due_date, priority, position)
        VALUES (item_id_arg, milestone_val, title_text,
            COALESCE(q->>'description', ''), COALESCE(q->>'notes', ''),
            due_text::DATE, COALESCE(q->>'priority', ''), pos) RETURNING id INTO new_id;
        FOREACH p IN ARRAY COALESCE(people, '{}'::UUID[]) LOOP
            INSERT INTO bucket_list.task_assignees(task_id, account_id)
                VALUES (new_id, p);
        END LOOP;
        UPDATE account_platform.resources SET version = version+1 WHERE id = item_id_arg;
        UPDATE bucket_list.items SET updated_at = clock_timestamp()
            WHERE id = item_id_arg;
        INSERT INTO bucket_list.history(item_id, actor_id, action, details)
        VALUES (item_id_arg, actor, op, jsonb_build_object('definition', g.definition, 'taskId',
            new_id, 'title', title_text,
            'milestoneId', milestone_val, 'assignees', to_jsonb(people), 'position', pos));
    ELSIF op = 'task.edit' THEN
        IF NOT can_edit THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO t FROM bucket_list.tasks
        WHERE id = (q->>'task')::UUID AND goal_id = item_id_arg FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        title_text := CASE WHEN q ? 'title' THEN btrim(COALESCE(q->>'title', ''))
        ELSE t.title END;
        IF title_text !~ '[^[:space:]]' THEN
            RAISE EXCEPTION 'invalid title' USING ERRCODE = '22023';
        END IF;
        due_val := t.due_date;
        IF q ? 'due' THEN
            due_text := NULLIF(btrim(COALESCE(q->>'due', '')), '');
            IF due_text IS NOT NULL AND due_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
                RAISE EXCEPTION 'invalid date' USING ERRCODE = '22023';
            END IF;
            due_val := due_text::DATE;
        END IF;
        milestone_val := t.milestone_id;
        pos := t.position;
        IF q ? 'milestone' THEN
            milestone_val := NULLIF(q->>'milestone', '')::UUID;
            IF milestone_val IS NOT NULL AND NOT EXISTS (
                SELECT FROM bucket_list.milestones WHERE id = milestone_val
                AND goal_id = item_id_arg)
            THEN
                RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
            END IF;
            IF milestone_val IS DISTINCT FROM t.milestone_id THEN
                SELECT COALESCE(max(position), 0)+1 INTO pos
                FROM bucket_list.tasks WHERE goal_id = item_id_arg
                    AND milestone_id IS NOT DISTINCT FROM milestone_val;
            END IF;
        END IF;
        old_details := jsonb_build_object('title', t.title, 'notes', t.notes,
            'description', t.description, 'due', t.due_date, 'priority', t.priority,
            'milestoneId', t.milestone_id, 'assignees', COALESCE((
            SELECT to_jsonb(array_agg(account_id ORDER BY account_id))
            FROM bucket_list.task_assignees WHERE task_id = t.id), '[]'::JSONB));
        UPDATE bucket_list.tasks SET title = title_text,
            description = CASE WHEN q ? 'description' THEN COALESCE(q->>'description', '')
        ELSE description END,
            notes = CASE WHEN q ? 'notes' THEN COALESCE(q->>'notes', '')
            ELSE notes END,
            due_date = due_val,
            priority = CASE WHEN q ? 'priority' THEN COALESCE(q->>'priority', '')
        ELSE priority END,
            milestone_id = milestone_val, position = pos, updated_at = clock_timestamp()
        WHERE id = t.id;
        IF q ? 'assignees' THEN
            IF q->'assignees' IS NULL OR jsonb_typeof(q->'assignees') <> 'array' THEN
                RAISE EXCEPTION 'invalid assignees' USING ERRCODE = '22023';
            END IF;
            SELECT array_agg(DISTINCT x::UUID) INTO people
            FROM jsonb_array_elements_text(q->'assignees') x;
            IF COALESCE(array_length(people, 1), 0) > 2
                OR COALESCE(array_length(people, 1), 0)
            <> (SELECT count(*) FROM jsonb_array_elements_text(q->'assignees'))
            THEN
                RAISE EXCEPTION 'invalid assignees' USING ERRCODE = '22023';
            END IF;
            FOREACH p IN ARRAY COALESCE(people, '{}'::UUID[]) LOOP
                PERFORM bucket_list.check_goal_person(item_id_arg, r.owner_id, p);
            END LOOP;
            DELETE FROM bucket_list.task_assignees WHERE task_id = t.id;
            FOREACH p IN ARRAY COALESCE(people, '{}'::UUID[]) LOOP
                INSERT INTO bucket_list.task_assignees(task_id, account_id)
                    VALUES (t.id, p);
            END LOOP;
        END IF;
        UPDATE account_platform.resources SET version = version+1 WHERE id = item_id_arg;
        UPDATE bucket_list.items SET updated_at = clock_timestamp()
            WHERE id = item_id_arg;
        INSERT INTO bucket_list.history(item_id, actor_id, action, details)
        VALUES (item_id_arg, actor, op, jsonb_build_object('definition', g.definition, 'taskId', t.id,
            'old', old_details,
            'new', jsonb_build_object('title', title_text, 'milestoneId', milestone_val,
            'due', due_val, 'position', pos)));
    ELSIF op = 'task.status' THEN
        SELECT * INTO t FROM bucket_list.tasks
        WHERE id = (q->>'task')::UUID AND goal_id = item_id_arg FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF NOT can_edit AND NOT (
            EXISTS (SELECT FROM bucket_list.task_assignees WHERE task_id = t.id
            AND account_id = actor)
            AND EXISTS (
            SELECT FROM account_platform.resource_grants rg
            JOIN account_platform.couple_spaces s ON s.id = rg.space_id
            AND s.state = 'active'
            WHERE rg.resource_id = item_id_arg AND rg.grantee_id = actor
            AND rg.revoked_at IS NULL
            AND (rg.role = 'editor' OR bucket_list.contributor_grant(rg.resource_id, rg.grantee_id)))
        ) THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        new_status := COALESCE(q->>'status', '');
        IF new_status NOT IN ('todo', 'in_progress', 'done', 'skipped', 'cancelled') THEN
            RAISE EXCEPTION 'invalid status' USING ERRCODE = '22023';
        END IF;
        out_scope := CASE WHEN q ? 'outOfScope'
        THEN COALESCE((q->>'outOfScope')::BOOLEAN, FALSE) ELSE t.out_of_scope END;
        IF out_scope <> t.out_of_scope AND actor <> r.owner_id THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF out_scope AND new_status <> 'skipped' THEN
            RAISE EXCEPTION 'invalid status' USING ERRCODE = '22023';
        END IF;
        IF new_status <> 'skipped' THEN
            out_scope := FALSE;
        END IF;
        old_status := t.status;
        old_details := jsonb_build_object('status', t.status, 'outOfScope', t.out_of_scope,
            'completedAt', t.completed_at, 'completedBy', t.completed_by);
        UPDATE bucket_list.tasks SET status = new_status, out_of_scope = out_scope,
            completed_at = CASE WHEN new_status = 'done'
        THEN CASE WHEN t.status = 'done' THEN t.completed_at ELSE clock_timestamp() END
        ELSE NULL END,
            completed_by = CASE WHEN new_status = 'done'
        THEN CASE WHEN t.status = 'done' THEN t.completed_by ELSE actor END
        ELSE NULL END,
            updated_at = clock_timestamp()
        WHERE id = t.id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = item_id_arg;
        UPDATE bucket_list.items SET updated_at = clock_timestamp()
            WHERE id = item_id_arg;
        INSERT INTO bucket_list.history(item_id, actor_id, action, details)
        VALUES (item_id_arg, actor, op, jsonb_build_object('definition', g.definition, 'taskId', t.id,
            'old', old_details,
            'new', jsonb_build_object('status', new_status, 'outOfScope', out_scope,
            'completedBy', CASE WHEN new_status = 'done' THEN actor END),
            'reason', NULLIF(btrim(COALESCE(q->>'reason', '')), '')));
    ELSIF op = 'task.delete' THEN
        IF NOT can_edit THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO t FROM bucket_list.tasks
        WHERE id = (q->>'task')::UUID AND goal_id = item_id_arg FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        DELETE FROM bucket_list.task_assignees WHERE task_id = t.id;
        DELETE FROM bucket_list.tasks WHERE id = t.id;
        UPDATE account_platform.resources SET version = version+1 WHERE id = item_id_arg;
        UPDATE bucket_list.items SET updated_at = clock_timestamp()
            WHERE id = item_id_arg;
        INSERT INTO bucket_list.history(item_id, actor_id, action, details)
        VALUES (item_id_arg, actor, op, jsonb_build_object('definition', g.definition, 'taskId', t.id,
            'title', t.title,
            'milestoneId', t.milestone_id, 'status', t.status));
    ELSIF op = 'task.reorder' THEN
        IF NOT can_edit THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        IF q->'ids' IS NULL OR jsonb_typeof(q->'ids') <> 'array' THEN
            RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
        END IF;
        milestone_val := NULLIF(q->>'milestone', '')::UUID;
        IF milestone_val IS NOT NULL AND NOT EXISTS (
            SELECT FROM bucket_list.milestones WHERE id = milestone_val
            AND goal_id = item_id_arg)
        THEN
            RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
        END IF;
        SELECT array_agg(x::UUID ORDER BY ord), count(*), count(DISTINCT x::UUID)
        INTO ids, cnt, distinct_cnt
        FROM jsonb_array_elements_text(q->'ids') WITH ORDINALITY AS input(x, ord);
        IF COALESCE(cnt, 0) <> COALESCE(distinct_cnt, 0)
            OR COALESCE(cnt, 0) <> (SELECT count(*) FROM bucket_list.tasks
            WHERE goal_id = item_id_arg AND milestone_id IS NOT DISTINCT
            FROM milestone_val)
            OR EXISTS (SELECT FROM unnest(COALESCE(ids, '{}'::UUID[])) x
            WHERE NOT EXISTS (SELECT FROM bucket_list.tasks
            WHERE id = x AND goal_id = item_id_arg
            AND milestone_id IS NOT DISTINCT FROM milestone_val))
        THEN
            RAISE EXCEPTION 'invalid request' USING ERRCODE = '22023';
        END IF;
        FOR i IN 1..COALESCE(array_length(ids, 1), 0) LOOP
            UPDATE bucket_list.tasks SET position = i, updated_at = clock_timestamp()
            WHERE id = ids[i] AND goal_id = item_id_arg;
        END LOOP;
        UPDATE account_platform.resources SET version = version+1 WHERE id = item_id_arg;
        UPDATE bucket_list.items SET updated_at = clock_timestamp()
            WHERE id = item_id_arg;
        INSERT INTO bucket_list.history(item_id, actor_id, action, details)
        VALUES (item_id_arg, actor, op, jsonb_build_object('milestoneId', milestone_val,
            'ids', to_jsonb(ids)));
    ELSE
        RAISE EXCEPTION 'invalid operation' USING ERRCODE = '22023';
    END IF;
    RETURN item_id_arg;
END
$_$;

CREATE FUNCTION bucket_list.check_goal_person(target UUID, owner_id UUID, person UUID)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    IF person IS NULL THEN
        RETURN;
    END IF;
    IF NOT bucket_list.goal_person_allowed(target, owner_id, person) THEN
        RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
END
$$;

CREATE FUNCTION bucket_list.goal_checklist(g bucket_list.goals)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'total', s.total, 'eligible', s.eligible, 'done', s.done,
        'inProgress', s.in_progress, 'todo', s.todo, 'skipped', s.skipped,
        'cancelled', s.cancelled, 'outOfScope', s.out_of_scope,
        'percent', CASE WHEN s.eligible = 0 THEN NULL
        ELSE floor(100.0*s.done/s.eligible) END,
        'label', CASE WHEN s.eligible = 0 THEN NULL
        ELSE s.done::TEXT || '/' || s.eligible::TEXT END)
    FROM (
        SELECT count(*)::INT AS total,
        count(*) FILTER(WHERE status <> 'cancelled'
        AND NOT(status = 'skipped' AND out_of_scope))::INT AS eligible,
        count(*) FILTER(WHERE status = 'done')::INT AS done,
        count(*) FILTER(WHERE status = 'in_progress')::INT AS in_progress,
        count(*) FILTER(WHERE status = 'todo')::INT AS todo,
        count(*) FILTER(WHERE status = 'skipped')::INT AS skipped,
        count(*) FILTER(WHERE status = 'cancelled')::INT AS cancelled,
        count(*) FILTER(WHERE status = 'skipped' AND out_of_scope)::INT AS out_of_scope
        FROM bucket_list.tasks WHERE goal_id = g.id) s
$$;

CREATE FUNCTION bucket_list.goal_confirmations_json(g bucket_list.goals)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'actorId', c.actor_id,
        'role', CASE WHEN c.actor_id = r.owner_id THEN 'owner' ELSE 'partner' END,
        'definition', c.definition, 'confirmedAt', c.confirmed_at,
        'name', COALESCE(p.display_name, 'Người đồng hành')) ORDER BY c.confirmed_at), '[]'::JSONB)
    FROM bucket_list.goal_confirmations c
    JOIN account_platform.resources r ON r.id = c.goal_id
    LEFT JOIN account_platform.profiles p ON p.user_id = c.actor_id
    WHERE c.goal_id = g.id AND c.definition = g.definition
$$;

CREATE FUNCTION bucket_list.goal_person_allowed(target UUID, owner_id UUID, person UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT person = owner_id OR EXISTS (
        SELECT FROM account_platform.resource_grants rg
        JOIN account_platform.couple_spaces s ON s.id = rg.space_id
        AND s.state = 'active'
        WHERE rg.resource_id = target AND rg.grantee_id = person AND rg.revoked_at IS NULL
        AND (rg.role = 'editor' OR bucket_list.contributor_grant(rg.resource_id, rg.grantee_id)))
$$;

CREATE FUNCTION bucket_list.linked_progress(h TEXT, g bucket_list.goals)
RETURNS JSONB
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
DECLARE
    src UUID;
    details JSONB;
    unavailable JSONB := jsonb_build_object('unavailable', TRUE, 'checked', statement_timestamp(),
        'source', CASE WHEN g.metric = 'trip' THEN 'M04' ELSE 'M03' END);
BEGIN
    IF NOT app_internal.can_read_resource(h, g.id) THEN
        RETURN NULL;
    END IF;
    SELECT source_id INTO src FROM bucket_list.goal_sources WHERE goal_id = g.id;
    IF src IS NOT NULL AND NOT app_internal.can_read_resource(h, src) THEN
        RETURN unavailable;
    END IF;
    IF g.metric = 'trip' THEN
        SELECT jsonb_build_object('source', 'M04', 'id', t.id, 'name', t.title,
            'checked', statement_timestamp(), 'changed', t.status_changed_at,
            'status', CASE WHEN t.is_archived THEN 'archived' ELSE t.status END,
            'value', CASE WHEN t.status = 'completed' AND NOT t.is_archived THEN 1
            ELSE 0 END)
        INTO details FROM travel_planner.trips t WHERE t.id = src;
        RETURN COALESCE(details, unavailable);
    END IF;
    IF src IS NULL THEN
        RETURN food_places.goal_visits(h, g);
    END IF;
    SELECT jsonb_build_object('id', p.id, 'name', p.name) INTO details
    FROM food_places.places p WHERE p.id = src;
    IF details IS NULL THEN
        RETURN unavailable;
    END IF;
    RETURN details || food_places.goal_visits(h, g);
END
$$;

CREATE FUNCTION bucket_list.task_json(h TEXT, t bucket_list.tasks)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'id', t.id, 'goalId', t.goal_id, 'milestoneId', t.milestone_id,
        'title', t.title, 'description', t.description, 'notes', t.notes,
        'status', t.status, 'outOfScope', t.out_of_scope,
        'dueDate', t.due_date, 'priority', t.priority, 'position', t.position,
        'completedAt', t.completed_at, 'completedBy', t.completed_by,
        'updatedAt', t.updated_at,
        'assignedToMe', EXISTS (
        SELECT FROM bucket_list.task_assignees ta
        WHERE ta.task_id = t.id AND ta.account_id = app_internal.session_actor(h)),
        'assignees', COALESCE((
        SELECT jsonb_agg(jsonb_build_object('id', ta.account_id,
        'name', COALESCE(p.display_name, 'Người đồng hành')) ORDER BY ta.account_id)
        FROM bucket_list.task_assignees ta
        LEFT JOIN account_platform.profiles p ON p.user_id = ta.account_id
        WHERE ta.task_id = t.id), '[]'::JSONB))
$$;

CREATE FUNCTION bucket_list.item_achievements(h TEXT, target UUID)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', a.id, 'title', a.title, 'note', a.note, 'achievedOn', a.achieved_on,
        'goalDefinition', a.goal_definition, 'method', a.method,
        'createdBy', a.created_by, 'createdAt', a.created_at, 'condition', a.condition)
        ORDER BY a.achieved_on DESC, a.created_at DESC), '[]'::JSONB)
    FROM bucket_list.achievements a
    WHERE (a.goal_id = target OR a.wish_id = target)
$$;

CREATE FUNCTION bucket_list.validate_goal(g bucket_list.goals)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
BEGIN
    -- Draft may be incomplete; Cancelled keeps whatever valid definition it had.
    IF g.state IN ('draft', 'cancelled') THEN
        RETURN;
    END IF;
    IF g.method = 'numeric' THEN
        IF g.target IS NULL OR g.target <= 0 OR g.target > 9007199254740991
            OR g.current_value IS NULL OR abs(g.current_value) > 9007199254740991
            OR NULLIF(btrim(COALESCE(g.unit, '')), '') IS NULL
        THEN
            RAISE EXCEPTION 'invalid definition' USING ERRCODE = '22023';
        END IF;
    ELSIF g.method = 'checklist' THEN
        IF g.criteria !~ '[^[:space:]]' THEN
            RAISE EXCEPTION 'invalid definition' USING ERRCODE = '22023';
        END IF;
    ELSIF g.method = 'outcome' THEN
        IF g.criteria !~ '[^[:space:]]' THEN
            RAISE EXCEPTION 'invalid definition' USING ERRCODE = '22023';
        END IF;
    ELSIF g.method = 'linked' THEN
        IF g.metric IS NULL OR g.metric NOT IN ('places', 'visits', 'trip')
            OR (g.metric = 'trip' AND g.target IS DISTINCT FROM 1)
            OR g.target IS NULL OR g.target <= 0 OR g.target > 9007199254740991
            OR trunc(g.target) <> g.target
            OR g.participant NOT IN ('visible', 'owner')
            OR (g.from_date IS NOT NULL AND g.until_date IS NOT NULL
            AND g.from_date > g.until_date)
        THEN
            RAISE EXCEPTION 'invalid definition' USING ERRCODE = '22023';
        END IF;
    ELSE
        RAISE EXCEPTION 'invalid definition' USING ERRCODE = '22023';
    END IF;
END
$$;

CREATE FUNCTION bucket_list.goal_ready(h TEXT, g bucket_list.goals)
RETURNS BOOLEAN
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT CASE g.method
    WHEN 'numeric' THEN g.current_value IS NOT NULL AND g.target IS NOT NULL
        AND g.target > 0 AND g.current_value >= g.target
    WHEN 'outcome' THEN g.outcome_met
    WHEN 'checklist' THEN (bucket_list.goal_checklist(g)->>'eligible')::INT > 0
        AND (bucket_list.goal_checklist(g)->>'done')::INT
    = (bucket_list.goal_checklist(g)->>'eligible')::INT
    WHEN 'linked' THEN g.target IS NOT NULL AND g.metric IS NOT NULL
        AND COALESCE((bucket_list.linked_progress(h, g)->>'value')::NUMERIC >= g.target, FALSE)
    ELSE FALSE END
$$;

CREATE FUNCTION bucket_list.goal_view(h TEXT, g bucket_list.goals)
RETURNS JSONB
LANGUAGE sql STABLE
SET search_path TO 'pg_catalog', 'pg_temp'
AS $$
    SELECT to_jsonb(g) || jsonb_build_object(
        'linked', CASE WHEN g.method = 'linked' AND g.metric IS NOT NULL
        THEN bucket_list.linked_progress(h, g) END,
        'checklist', bucket_list.goal_checklist(g),
        'ready', bucket_list.goal_ready(h, g),
        'confirmations', bucket_list.goal_confirmations_json(g),
        'milestones', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
        'id', m.id, 'goalId', m.goal_id, 'title', m.title, 'criteria', m.criteria,
        'ownerId', m.owner_id, 'dueDate', m.due_date, 'status', m.status,
        'position', m.position, 'completedAt', m.completed_at, 'updatedAt', m.updated_at)
        ORDER BY m.position, m.created_at, m.id)
        FROM bucket_list.milestones m WHERE m.goal_id = g.id), '[]'::JSONB),
        'tasks', COALESCE((
        SELECT jsonb_agg(bucket_list.task_json(h, t)
        ORDER BY t.milestone_id NULLS FIRST, t.position, t.created_at, t.id)
        FROM bucket_list.tasks t WHERE t.goal_id = g.id), '[]'::JSONB))
$$;
