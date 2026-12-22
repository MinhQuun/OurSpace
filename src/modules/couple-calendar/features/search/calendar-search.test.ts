import { describe, expect, it } from "vitest";
import { searchCalendar, validFilters, type SearchContext } from "./calendar-search";
import type { CalendarEvent, Anniversary } from "../../service.server";

const range = { from: "2027-02-28", through: "2028-02-29" };
const item = {
  id: "series", is_owner: false, shared: true, attendees: [], links: [],
  reminder_dates: ["2027-03-01"], recurrence_rule: { frequency: "daily", interval: 2 },
  series_start: "2027-02-27", exceptions: {},
} satisfies SearchContext;

describe("Calendar search and export", () => {
  it("rejects non-string, unknown and inherited filters", () => {
    expect(validFilters({ ...range, recurrence: "yes", status: "confirmed" })).toBe(true);
    for (const extra of [{ status: "toString" }, { shared: true }, { query: ["a"] }, { module: "unknown" }, { actorId: "b" }]) {
      expect(validFilters({ ...range, ...extra })).toBe(false);
    }
  });

  it("does not project a record without a current authorization context", () => {
    const event = { id: "redacted", title: "Hidden" } as CalendarEvent;
    expect(searchCalendar(range, [event], [], []).events).toEqual([]);
  });

  it("combines creator, calendar, reminder, title and status by original identity", () => {
    const event = { id: item.id, series_id: item.id, original_start_date: "2027-03-01",
      start_date: "2027-03-02", occurrence_id: "series:2027-03-01", title: "Hẹn hò",
      status: "confirmed", exceptions: { secret: true } } as unknown as CalendarEvent;
    const filters = { ...range, calendar: "shared", creator: "partner", reminder: "yes",
      status: "confirmed", query: "HẸN".normalize("NFD") };
    const result = searchCalendar(filters, [event], [], [item]);
    expect(result.events).toHaveLength(1);
    expect(result.events[0]).not.toHaveProperty("exceptions");
    expect(searchCalendar({ ...filters, reminder: "no" }, [event], [], [item]).events).toEqual([]);
  });

  it("returns both anniversaries inside the range without changing the source", () => {
    const date = { id: "a", name: "Leap", original_date: "2024-02-29", yearly: true,
      feb_29_policy: "mar_1" } as Anniversary;
    const result = searchCalendar(range, [], [date], [{ ...item, id: date.id }]);
    expect(result.anniversaries[0]).toMatchObject({
      original_date: "2024-02-29", occurrences: ["2027-03-01", "2028-02-29"],
    });
  });
});
