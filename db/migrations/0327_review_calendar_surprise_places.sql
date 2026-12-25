-- Compare both existing and incoming Place coordinates without changing display text.
CREATE FUNCTION food_places.coordinate_pair(raw text) RETURNS numeric[]
LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog,pg_temp AS $$
  SELECT CASE WHEN raw ~ '^-?[0-9]+(\.[0-9]+)?,\s*-?[0-9]+(\.[0-9]+)?$'
    THEN string_to_array(raw,',')::numeric[] END
$$;
REVOKE ALL ON FUNCTION food_places.coordinate_pair(text) FROM PUBLIC;

-- Match the original key, before applying moved or cancelled occurrences.
CREATE FUNCTION app_internal.calendar_root_matches(a date,r jsonb,d date)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE STRICT SET search_path=pg_catalog,pg_temp AS $$
DECLARE
  unit_name text := CASE r->>'frequency' WHEN 'custom' THEN r->>'unit'
    WHEN 'daily' THEN 'day' WHEN 'weekly' THEN 'week' WHEN 'monthly' THEN 'month' ELSE 'year' END;
  stride integer := (r->>'interval')::integer;
  remaining integer := (r->>'count')::integer;
  first_dow integer := extract(dow FROM a);
  target_dow integer := extract(dow FROM d);
  weekday integer := (r->'weekdays'->>0)::integer;
  nth integer := (r->>'weekOfMonth')::integer;
  distance integer; ordinal integer; first_day date; last_day date; candidate date;
BEGIN
  IF d<a OR d>(r->>'endDate')::date THEN RETURN false; END IF;
  IF unit_name='day' THEN
    RETURN (d-a)%stride=0 AND (remaining IS NULL OR (d-a)/stride<remaining);
  ELSIF unit_name='week' THEN
    distance:=(d-a+first_dow)/7;
    IF distance%stride<>0 THEN RETURN false; END IF;
    SELECT CASE WHEN bool_or(n=target_dow) THEN count(*)*(distance/stride)
      + count(*) FILTER(WHERE n<=target_dow) - count(*) FILTER(WHERE n<first_dow) END
    INTO ordinal FROM (SELECT DISTINCT value::integer AS n FROM
      jsonb_array_elements_text(coalesce(r->'weekdays',jsonb_build_array(first_dow)))) days;
    RETURN ordinal IS NOT NULL AND (remaining IS NULL OR ordinal<=remaining);
  END IF;
  IF unit_name='year' THEN stride:=stride*12; END IF;
  distance:=(extract(year FROM d)-extract(year FROM a))*12+extract(month FROM d)-extract(month FROM a);
  IF distance%stride<>0 THEN RETURN false; END IF;
  -- Only finite rules need earlier months to count missing fifth weekdays.
  FOR i IN (CASE WHEN remaining IS NULL THEN distance ELSE 0 END)..distance BY stride LOOP
    first_day:=date_trunc('month',a::timestamp)+make_interval(months=>i);
    last_day:=first_day+interval '1 month - 1 day';
    IF nth=-1 THEN
      candidate:=last_day-(extract(dow FROM last_day)::integer-weekday+7)%7;
    ELSIF nth IS NOT NULL THEN
      candidate:=first_day+(weekday-extract(dow FROM first_day)::integer+7)%7+7*(nth-1);
    ELSE
      candidate:=least(last_day,first_day+(coalesce((r->>'dayOfMonth')::integer,extract(day FROM a)::integer)-1));
    END IF;
    IF candidate<a OR candidate>last_day THEN CONTINUE; END IF;
    IF candidate=d THEN RETURN true; END IF;
    remaining:=remaining-1;
    IF remaining=0 THEN RETURN false; END IF;
  END LOOP;
  RETURN false;
END $$;
REVOKE ALL ON FUNCTION app_internal.calendar_root_matches(date,jsonb,date) FROM PUBLIC;

-- Preserve earlier lifecycle guards and grants. Fail closed if a function changed.
DO $migration$
DECLARE
  fn regprocedure; original text; revised text;
BEGIN
  fn:='food_places.save_place(text,uuid,jsonb)'::regprocedure;
  original:=pg_get_functiondef(fn);
  revised:=replace(original,$old$nullif(info->>'coordinates','')=p.details->>'coordinates'$old$,$new$food_places.coordinate_pair(info->>'coordinates')=food_places.coordinate_pair(p.details->>'coordinates')$new$);
  IF revised=original THEN RAISE EXCEPTION 'Unexpected definition of %',fn; END IF;
  EXECUTE revised;

  fn:='app_internal.register_secret_surprise(text,uuid,uuid,uuid,uuid,text,text,timestamptz,text,text,text)'::regprocedure;
  original:=pg_get_functiondef(fn);
  revised:=replace(original,$old$IF target_space IS NULL THEN$old$,$new$IF target_space IS NULL OR app_internal.lock_active_space_write(p_session_hash,target_space) IS DISTINCT FROM actor
    OR app_internal.session_actor(p_session_hash) IS DISTINCT FROM actor
    OR (p_anniversary IS NOT NULL AND NOT app_internal.can_read_resource(p_session_hash,p_anniversary))
  THEN$new$);
  IF revised=original THEN RAISE EXCEPTION 'Unexpected definition of %',fn; END IF;
  EXECUTE revised;

  fn:='app_internal.edit_calendar_event(text,uuid,uuid,bigint,text,text,text,boolean,date,date,text,timestamp,timestamptz,smallint,timestamp,timestamptz,smallint,jsonb)'::regprocedure;
  original:=pg_get_functiondef(fn);
  revised:=replace(original,$old$  UPDATE couple_calendar.event_reminder_configs c SET
    occurrence_date=p_start_date,$old$,$new$  -- Reuse a destination row when present. The event trigger has disabled the
  -- old schedule. The existing processed_at guard prevents a second delivery.
  SELECT coalesce(array_agg(coalesce(dest.id,src.id)),'{}'::uuid[]) INTO reminder_ids
  FROM couple_calendar.event_reminder_configs src
  LEFT JOIN couple_calendar.event_reminder_configs dest ON dest.event_id=src.event_id
    AND dest.recipient_id=src.recipient_id AND dest.offset_minutes=src.offset_minutes
    AND dest.occurrence_date=p_start_date
  WHERE src.id=ANY(reminder_ids) AND src.processed_at IS NULL;

  UPDATE couple_calendar.event_reminder_configs c SET
    occurrence_date=p_start_date,$new$);
  IF revised=original THEN RAISE EXCEPTION 'Unexpected definition of %',fn; END IF;
  EXECUTE revised;

  fn:='app_internal.link_calendar_source(text,uuid,uuid,uuid,text,text,date,bigint,bigint)'::regprocedure;
  original:=pg_get_functiondef(fn);
  revised:=replace(original,$old$  SELECT id INTO link_id FROM couple_calendar.event_source_links$old$,$new$  IF p_scope='occurrence' AND NOT EXISTS (
    SELECT FROM couple_calendar.event_series s WHERE s.event_id=p_event AND e.status<>'cancelled'
      AND CASE WHEN EXISTS (
        SELECT FROM couple_calendar.event_occurrence_edits d WHERE d.series_event_id=p_event
          AND d.changes ? 'pattern' AND (d.scope='entire_series' OR d.original_date<=p_occurrence)
      ) THEN app_internal.calendar_matches_segment(p_event,p_occurrence)
        ELSE app_internal.calendar_root_matches(e.start_date,s.recurrence_rule,p_occurrence) END
      AND app_internal.calendar_pattern_slot_available(p_event,p_occurrence)
  ) THEN RAISE EXCEPTION 'calendar occurrence unavailable' USING ERRCODE='22023'; END IF;
  SELECT id INTO link_id FROM couple_calendar.event_source_links$new$);
  IF revised=original THEN RAISE EXCEPTION 'Unexpected definition of %',fn; END IF;
  EXECUTE revised;

END $migration$;
