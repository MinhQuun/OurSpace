import { describe, expect, it } from "vitest";
import { displayClock, displayDate, displayRange } from "./display";
import { calendarIsVisible, defaultCalendarPreferences } from "./use-calendar-display";

describe("Calendar account display timezone", () => {
  const local = {
    is_all_day: false, time_zone: "Asia/Tokyo",
    start_date: "2028-03-06", end_date: null,
    start_at: "2028-03-05T16:00:00.000Z", end_at: "2028-03-05T17:00:00.000Z",
    original_start_date: "2028-03-06",
  };
  it("moves a Monday into Sunday in the visible week without changing the instant or identity", () => {
    const rows = displayRange([local], "2028-02-28", "2028-03-05", "UTC");
    expect(rows).toEqual([{ ...local, time_zone: "UTC", start_date: "2028-03-05", end_date: "2028-03-05" }]);
    expect(displayRange([local], "2028-03-06", "2028-03-12", "UTC")).toEqual([]);
    expect(local.start_date).toBe("2028-03-06");
    expect(displayClock(local.start_at, "UTC", "h12")).toMatch(/04:00/);
    expect(displayClock(local.start_at, "UTC", "h23")).toBe("16:00");
  });

  it("preserves all-day dates and excludes the midnight endpoint", () => {
    const day = { ...local, is_all_day: true, start_at: null, end_at: null, time_zone: null };
    const midnight = { ...local, end_at: "2028-03-06T00:00:00.000Z" };
    expect(displayRange([day, midnight], "2028-03-06", "2028-03-06", "UTC")).toEqual([day]);
    expect(displayRange([day], "2028-03-06", "2028-03-06", "Pacific/Honolulu")).toEqual([day]);
  });

  it("projects both dates of an overnight event through the spring DST change", () => {
    const zone = "America/New_York";
    const span = { ...local, start_at: "2028-03-12T04:30:00Z", end_at: "2028-03-12T07:30:00Z" };
    expect(displayDate(span.start_at, zone)).toBe("2028-03-11");
    expect(displayRange([span], "2028-03-12", "2028-03-12", zone)[0]).toMatchObject({
      start_date: "2028-03-11", end_date: "2028-03-12",
    });
    expect(displayClock(span.start_at, zone)).toBe("23:30");
    expect(displayClock(span.end_at, zone)).toBe("03:30");
  });

  it("filters already-authorized calendars without changing the event ACL", () => {
    const preferences = { ...defaultCalendarPreferences, show_personal: false, show_shared: true };
    expect(calendarIsVisible(false, preferences)).toBe(false);
    expect(calendarIsVisible(true, preferences)).toBe(true);
    expect(calendarIsVisible(undefined, preferences)).toBe(false);
  });
});
