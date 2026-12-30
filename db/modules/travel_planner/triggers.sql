-- Travel Planner / Triggers

CREATE TRIGGER shift_activity_times AFTER UPDATE OF calendar_date ON travel_planner.trip_days FOR
    EACH ROW EXECUTE FUNCTION travel_planner.shift_day();
