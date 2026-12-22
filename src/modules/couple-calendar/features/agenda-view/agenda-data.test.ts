import { describe, expect, it } from "vitest";
import { dateKey } from "../month-view/calendar-dates";
import { type WeekEvent } from "../week-view/week-dates";
import { agendaDates, agendaDays, agendaRange } from "./agenda-data";

const overnight: WeekEvent = {
  id: "overnight",
  title: "Late return",
  category: "trip",
  status: "confirmed",
  is_all_day: false,
  start_date: "2028-03-09",
  end_date: "2028-03-10",
  start_local: "2028-03-09T23:30:00",
  start_at: "2028-03-10T04:30:00Z",
  end_local: "2028-03-10T01:00:00",
  end_at: "2028-03-10T06:00:00Z",
  time_zone: "America/New_York",
};

describe("M05 Agenda View data", () => {
  it("covers seven inclusive dates from leap day without spilling into the next page", () => {
    const anchor = new Date(2028, 1, 29);
    expect(agendaDates(anchor, 7)).toHaveLength(7);
    expect(agendaRange(anchor, 7)).toEqual({ from: "2028-02-29", through: "2028-03-06" });
  });

  it("builds a continuous 14-day local-date range across a DST boundary", () => {
    const start = new Date(2028, 2, 9);
    const dates = agendaDates(start);

    expect(dates).toHaveLength(14);
    expect(dates.map(dateKey)).toEqual([
      "2028-03-09",
      "2028-03-10",
      "2028-03-11",
      "2028-03-12",
      "2028-03-13",
      "2028-03-14",
      "2028-03-15",
      "2028-03-16",
      "2028-03-17",
      "2028-03-18",
      "2028-03-19",
      "2028-03-20",
      "2028-03-21",
      "2028-03-22",
    ]);
    expect(agendaRange(start)).toEqual({
      from: "2028-03-09",
      through: "2028-03-22",
    });
  });

  it("groups only authorized event dates and includes a multi-day event on each covered date", () => {
    const anniversary: WeekEvent = {
      ...overnight,
      id: "anniversary",
      title: "Anniversary",
      category: "anniversary",
      is_all_day: true,
      start_date: "2028-03-10",
      end_date: null,
      start_local: null,
      start_at: null,
      end_local: null,
      end_at: null,
      time_zone: null,
    };
    const overlap: WeekEvent = {
      ...overnight,
      id: "overlap",
      title: "Dinner",
      start_date: "2028-03-10",
      start_local: "2028-03-10T00:30:00",
      start_at: "2028-03-10T05:30:00Z",
      end_date: null,
      end_local: null,
      end_at: null,
    };
    const dates = agendaDates(new Date(2028, 2, 9), 3);
    const days = agendaDays([overnight, anniversary, overlap], dates);

    expect(days.map((day) => day.key)).toEqual(["2028-03-09", "2028-03-10"]);
    expect(days[0].timedEvents.map((event) => event.id)).toEqual(["overnight"]);
    expect(days[1].allDayEvents.map((event) => event.id)).toEqual([
      "anniversary",
    ]);
    expect(days[1].timedEvents.map((event) => event.id)).toEqual([
      "overnight",
      "overlap",
    ]);
  });
});
