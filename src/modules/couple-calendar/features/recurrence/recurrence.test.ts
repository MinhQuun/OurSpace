import { describe, expect, it } from "vitest";
import { expandRecurrence, validateRecurrenceRule, type RecurrenceRule } from "./recurrence";

const id = "11111111-1111-4111-8111-111111111111";

describe("M05 recurrence identities and bounded expansion", () => {
  it("expands a four-week weekly series with stable occurrence identities", () => {
    const rule: RecurrenceRule = { frequency: "weekly", interval: 1, weekdays: [6], count: 4 };
    const input = { seriesId: id, startDate: "2026-06-06", rule, from: "2026-06-01", through: "2026-06-30" };
    const rows = expandRecurrence(input);
    expect(rows.map((row) => row.startDate)).toEqual(["2026-06-06", "2026-06-13", "2026-06-20", "2026-06-27"]);
    expect(expandRecurrence(input).map((row) => row.identity)).toEqual(rows.map((row) => row.identity));
  });

  it("clamps day 31 in short months and returns to day 31 afterward", () => {
    const rows = expandRecurrence({ seriesId: id, startDate: "2026-01-31", rule: { frequency: "monthly", interval: 1, dayOfMonth: 31, count: 5 }, from: "2026-01-01", through: "2026-06-30" });
    expect(rows.map((row) => row.startDate)).toEqual(["2026-01-31", "2026-02-28", "2026-03-31", "2026-04-30", "2026-05-31"]);
  });

  it("skips a missing fifth weekday month without changing weekday order", () => {
    const rows = expandRecurrence({ seriesId: id, startDate: "2026-01-26", rule: { frequency: "monthly", interval: 1, weekdays: [1], weekOfMonth: 5, count: 5 }, from: "2026-01-01", through: "2026-08-31" });
    expect(rows.map((row) => row.startDate)).toEqual(["2026-03-30", "2026-06-29", "2026-08-31"]);
  });

  it("keeps the original occurrence identity when an exception moves or cancels a date", () => {
    const rows = expandRecurrence({ seriesId: id, startDate: "2026-06-06", rule: { frequency: "weekly", interval: 1, weekdays: [6], count: 4 }, from: "2026-06-01", through: "2026-06-30", exceptions: { "2026-06-13": { startDate: "2026-06-14" }, "2026-06-20": { startDate: "2026-06-20", cancelled: true } } });
    expect(rows.map((row) => [row.originalDate, row.startDate, row.identity])).toEqual([
      ["2026-06-06", "2026-06-06", `${id}:2026-06-06`],
      ["2026-06-13", "2026-06-14", `${id}:2026-06-13`],
      ["2026-06-27", "2026-06-27", `${id}:2026-06-27`],
    ]);
  });

  it("resolves distant moves before the series starts and ignores nonexistent identities", () => {
    const rows = expandRecurrence({
      seriesId: id, startDate: "2028-03-04",
      rule: { frequency: "weekly", interval: 1, count: 2 },
      from: "2026-03-03", through: "2026-03-03",
      exceptions: {
        "2028-03-11": { startDate: "2026-03-03" },
        "2028-03-18": { startDate: "2026-03-03" },
      },
    });
    expect(rows.map((row) => row.identity)).toEqual([`${id}:2028-03-11`]);
  });

  it("returns a future occurrence moved back into the requested range", () => {
    const rows = expandRecurrence({
      seriesId: id,
      startDate: "2026-06-01",
      rule: { frequency: "weekly", interval: 1, weekdays: [6] },
      from: "2026-06-01",
      through: "2026-06-30",
      exceptions: { "2026-07-04": { startDate: "2026-06-20" } },
    });
    expect(rows.some((row) => row.identity === `${id}:2026-07-04` && row.startDate === "2026-06-20")).toBe(true);
  });

  it("expands only the requested range for a long-running unbounded series", () => {
    const rows = expandRecurrence({ seriesId: id, startDate: "2000-01-01", rule: { frequency: "daily", interval: 1 }, from: "2026-06-01", through: "2026-06-03" });
    expect(rows.map((row) => row.startDate)).toEqual(["2026-06-01", "2026-06-02", "2026-06-03"]);
  });

  it("seeks distant dates and preserves count boundaries and moved identities", () => {
    const input = { seriesId: id, startDate: "1400-01-01", from: "2028-01-01", through: "2028-01-02" };
    const rule = { frequency: "daily", interval: 1 } as const;
    expect(expandRecurrence({ ...input, rule, exceptions: {
      "1400-01-02": { startDate: "2028-01-01" },
      "2028-01-02": { startDate: "2028-01-02", cancelled: true },
    }}).map(row => row.originalDate)).toEqual(["1400-01-02", "2028-01-01"]);
    expect(expandRecurrence({ ...input, rule: { ...rule, count: 1000 } })).toEqual([]);
    expect(expandRecurrence({ ...input, rule: { frequency: "weekly", interval: 1, weekdays: [0, 6] } })
      .map(row => row.startDate)).toEqual(["2028-01-01", "2028-01-02"]);
    expect(expandRecurrence({ ...input, rule: { frequency: "custom", unit: "month", interval: 2 } })
      .map(row => row.startDate)).toEqual(["2028-01-01"]);
  });

  it("does not count a monthly candidate before the series starts", () => {
    const rows = expandRecurrence({ seriesId: id, startDate: "2026-01-28",
      rule: { frequency: "monthly", interval: 1, dayOfMonth: 2, count: 1 },
      from: "2026-01-01", through: "2026-03-31" });
    expect(rows.map(row => row.startDate)).toEqual(["2026-02-02"]);
  });

  it("validates finite bounds and custom intervals", () => {
    expect(validateRecurrenceRule({ frequency: "custom", unit: "week", interval: 2, weekdays: [2, 4], endDate: "2026-12-31" })).toBe(true);
    expect(validateRecurrenceRule({ frequency: "weekly", interval: 0 })).toBe(false);
    expect(validateRecurrenceRule({ frequency: "daily", interval: 1, count: 8, endDate: "2026-12-31" })).toBe(false);
  });
});
