import { describe, expect, it } from "vitest";
import type { CalendarEvent } from "../../service.server";
import { upcomingEvents } from "./upcoming";

const now = new Date("2028-03-06T00:30:00Z");
const base = {
  id: "series", is_all_day: true, status: "tentative", title: "Day",
  start_date: "2028-03-06", end_date: null, start_at: null, end_at: null,
} as CalendarEvent;

describe("Upcoming calendar", () => {
  it("groups by the account date and omits completed, cancelled and past entries", () => {
    const result = upcomingEvents([
      { ...base, start_date: "2028-03-13" },
      { ...base, start_date: "2028-03-07", original_start_date: "2028-03-05" },
      { ...base, start_date: "2028-03-08" },
      { ...base, status: "cancelled" },
      { ...base, status: "completed" },
      { ...base, start_date: "2028-03-05" },
      { ...base, start_date: "2028-04-05" },
      base,
    ], now, "Asia/Ho_Chi_Minh");
    expect(result.map(({ group }) => group)).toEqual(["Hôm nay", "Ngày mai", "Tuần này", "Sắp tới"]);
    expect(result[1].original).toBe("2028-03-05");
    expect(upcomingEvents([base], now, "America/New_York")[0].group).toBe("Ngày mai");
  });

  it("keeps an ongoing overnight interval but omits a finished interval", () => {
    const span = {
      ...base, is_all_day: false, start_date: "2028-03-05", start_local: "2028-03-05 23:30",
      start_at: new Date("2028-03-05T23:30Z"), end_at: new Date("2028-03-06T01:00Z"),
    };
    expect(upcomingEvents([span, { ...span, end_at: now }], now, "UTC")).toMatchObject([
      { day: "2028-03-06", startDate: "2028-03-05", ongoing: true, occurrence: "2028-03-05", group: "Hôm nay" },
    ]);
  });
});
