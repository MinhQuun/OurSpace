import { describe, expect, it } from "vitest";
import { dateKey } from "../month-view/calendar-dates";
import { eventsForWeekDate, type WeekEvent } from "../week-view/week-dates";
import {
  dayEventDescription,
  dayRange,
  formatDayEventTime,
} from "./day-view-data";

const overnight: WeekEvent = {
  id: "overnight",
  title: "Late return",
  category: "trip",
  status: "confirmed",
  is_all_day: false,
  start_date: "2028-02-28",
  end_date: "2028-02-29",
  start_local: "2028-02-28T23:30:00",
  start_at: "2028-02-28T23:30:00Z",
  end_local: "2028-02-29T01:00:00",
  end_at: "2028-02-29T01:00:00Z",
  time_zone: "UTC",
};

describe("M05 Day View data", () => {
  it("uses one local calendar date even on leap day", () => {
    const leapDay = new Date(2028, 1, 29);

    expect(dayRange(leapDay)).toEqual({
      from: "2028-02-29",
      through: "2028-02-29",
    });
    expect(dateKey(new Date(2028, 2, 1))).toBe("2028-03-01");
  });

  it("includes the authorized day's all-day and overnight occurrences without dropping overlaps", () => {
    const anniversary: WeekEvent = {
      ...overnight,
      id: "anniversary",
      title: "Anniversary",
      category: "anniversary",
      is_all_day: true,
      start_date: "2028-02-29",
      end_date: null,
      start_local: null,
      start_at: null,
      end_local: null,
      end_at: null,
      time_zone: null,
    };
    const overlap = {
      ...overnight,
      id: "overlap",
      title: "Dinner",
      start_date: "2028-02-29",
      start_local: "2028-02-29T00:30:00",
      start_at: "2028-02-29T00:30:00Z",
    };
    const visible = eventsForWeekDate(
      [overnight, anniversary, overlap],
      "2028-02-29",
    );

    expect(visible.map((event) => event.id)).toEqual([
      "anniversary",
      "overnight",
      "overlap",
    ]);
    expect(formatDayEventTime(anniversary, "2028-02-29")).toBe("Cả ngày");
    expect(formatDayEventTime(overnight, "2028-02-29")).toContain(
      "Tiếp diễn · đến",
    );
    expect(dayEventDescription(overnight, "2028-02-29")).toBe(
      "Sự kiện kéo dài qua ngày",
    );
    expect(
      dayEventDescription({ ...overnight, status: "cancelled" }, "2028-02-29"),
    ).toBe("Đã hủy");
  });

  it("formats event times in the event's saved timezone", () => {
    const event: WeekEvent = {
      ...overnight,
      start_date: "2028-02-29",
      start_at: "2028-02-29T17:30:00Z",
      end_date: null,
      end_local: null,
      end_at: null,
      time_zone: "Asia/Ho_Chi_Minh",
    };

    expect(formatDayEventTime(event, "2028-02-29")).toBe("00:30");
  });
});
