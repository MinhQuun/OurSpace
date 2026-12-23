import { describe, expect, it } from "vitest";
import { dateKey } from "../month-view/calendar-dates";
import {
  eventContinuesFromPreviousDay,
  eventContinuesNextDay,
  eventsForWeekDate,
  weekDates,
  weekRange,
} from "./week-dates";

describe("M05 Week View date and occurrence helpers", () => {
  it("builds a Monday-first week across month and year boundaries", () => {
    const dates = weekDates(new Date(2027, 0, 1));

    expect(dates).toHaveLength(7);
    expect(dates.map(dateKey)).toEqual([
      "2026-12-28",
      "2026-12-29",
      "2026-12-30",
      "2026-12-31",
      "2027-01-01",
      "2027-01-02",
      "2027-01-03",
    ]);
    expect(weekRange(dates[4])).toEqual({
      from: "2026-12-28",
      through: "2027-01-03",
    });
  });

  it("starts Sunday weeks on Sunday without changing their seven-day range", () => {
    const dates = weekDates(new Date(2027, 0, 1), "sunday");
    expect(dates.map(dateKey)).toEqual([
      "2026-12-27", "2026-12-28", "2026-12-29", "2026-12-30",
      "2026-12-31", "2027-01-01", "2027-01-02",
    ]);
    expect(weekRange(dates[4], "sunday")).toEqual({
      from: "2026-12-27", through: "2027-01-02",
    });
  });

  it("places all-day, timed, and overnight events on covered dates without hiding overlaps", () => {
    const events = [
      {
        id: "late",
        title: "Late return",
        category: "personal",
        status: "confirmed",
        is_all_day: false,
        start_date: "2028-03-04",
        end_date: null,
        start_local: "2028-03-04T23:00:00",
        start_at: "2028-03-04T23:00:00Z",
        end_local: "2028-03-05T01:00:00",
        end_at: "2028-03-05T01:00:00Z",
        time_zone: "UTC",
      },
      {
        id: "all-day",
        title: "Anniversary",
        category: "anniversary",
        status: "confirmed",
        is_all_day: true,
        start_date: "2028-03-05",
        end_date: null,
        start_local: null,
        start_at: null,
        end_local: null,
        end_at: null,
        time_zone: null,
      },
      {
        id: "overlap",
        title: "Dinner",
        category: "couple_date",
        status: "confirmed",
        is_all_day: false,
        start_date: "2028-03-05",
        end_date: null,
        start_local: "2028-03-05T00:30:00",
        start_at: "2028-03-05T00:30:00Z",
        end_local: null,
        end_at: null,
        time_zone: "UTC",
      },
    ];

    expect(
      eventsForWeekDate(events, "2028-03-05").map((event) => event.id),
    ).toEqual(["all-day", "late", "overlap"]);
    expect(eventContinuesFromPreviousDay(events[0], "2028-03-05")).toBe(true);
    expect(eventContinuesNextDay(events[0], "2028-03-04")).toBe(true);
    expect(eventContinuesNextDay(events[0], "2028-03-05")).toBe(false);
  });
});
