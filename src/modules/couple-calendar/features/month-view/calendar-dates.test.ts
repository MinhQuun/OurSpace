import { describe, expect, it } from "vitest";
import {
  dateFromKey,
  dateKey,
  eventCoversDate,
  monthGridDates,
} from "./calendar-dates";

describe("M05 month calendar dates", () => {
  it("builds a Monday-first six-week grid spanning month boundaries", () => {
    const dates = monthGridDates(2026, 1);

    expect(dates).toHaveLength(42);
    expect(dates[0].getDay()).toBe(1);
    expect(dateKey(dates[0])).toBe("2026-01-26");
    expect(dateKey(dates[41])).toBe("2026-03-08");
  });

  it("builds the same month grid from Sunday when the account selects Sunday", () => {
    const dates = monthGridDates(2026, 1, "sunday");
    expect(dates).toHaveLength(42);
    expect(dates[0].getDay()).toBe(0);
    expect(dateKey(dates[0])).toBe("2026-02-01");
  });

  it("keeps leap-day dates valid and rejects impossible dates", () => {
    expect(dateKey(dateFromKey("2028-02-29")!)).toBe("2028-02-29");
    expect(dateFromKey("2027-02-29")).toBeNull();
  });

  it("includes only dates covered by a multi-day event range", () => {
    const event = {
      start_date: "2026-06-12",
      end_date: "2026-06-14",
      end_local: null,
      end_at: null,
      time_zone: null,
    };

    expect(eventCoversDate(event, "2026-06-11")).toBe(false);
    expect(eventCoversDate(event, "2026-06-13")).toBe(true);
    expect(eventCoversDate(event, "2026-06-15")).toBe(false);
  });
});
