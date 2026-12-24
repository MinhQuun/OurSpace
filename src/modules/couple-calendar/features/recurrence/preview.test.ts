import { describe, expect, it } from "vitest";
import { previewSeries, projectTime } from "./preview";

describe("Calendar recurrence preview and conflict windows", () => {
  const zone = "America/New_York";
  const weekly = { frequency: "weekly", interval: 1, count: 2 } as const;

  it("keeps the local endpoints of a weekly overnight event across DST", () => {
    const result = previewSeries("2028-03-04T23:30", "2028-03-05T03:30", zone, weekly);
    expect(result.map((row) => row.interval)).toEqual([
      { start: "2028-03-05T04:30:00.000Z", end: "2028-03-05T08:30:00.000Z" },
      { start: "2028-03-12T04:30:00.000Z", end: "2028-03-12T07:30:00.000Z" },
    ]);
  });

  it("omits nonexistent local starts and resolves a selected repeated hour", () => {
    const result = previewSeries("2028-03-05T02:30", "2028-03-05T04:30", zone, weekly);
    expect(result).toHaveLength(1);
    const moved = projectTime("2026-11-01", "2026-10-25T01:30", "2026-10-25T02:30", zone, {
      ...weekly, dstFoldPolicy: "later",
    });
    expect(moved?.start.instant).toBe("2026-11-01T06:30:00.000Z");
  });

  it("moves both endpoints by the DST gap and retains the selected first fold", () => {
    const moved = previewSeries("2026-03-01T02:30", "2026-03-01T03:30", zone,
      { ...weekly, dstGapPolicy: "shift_forward" });
    expect(moved[1].interval).toEqual({
      start: "2026-03-08T07:30:00.000Z", end: "2026-03-08T08:30:00.000Z",
    });
    const repeated = previewSeries("2026-11-01T01:30", "2026-11-01T02:30", zone,
      { ...weekly, dstFoldPolicy: "earlier" }, { start: -300, end: -300 });
    expect(repeated[0].interval?.start).toBe("2026-11-01T06:30:00.000Z");
    expect(repeated[1].interval?.start).toBe("2026-11-08T06:30:00.000Z");
  });

  it("bounds an open series and does not create busy windows for date-only events", () => {
    const result = previewSeries("2028-01-31", "", "", { frequency: "monthly", interval: 1 });
    expect(result).toHaveLength(12);
    expect(result[1]).toEqual({ label: "2028-02-29", interval: null });
    expect(result[2].label).toBe("2028-03-31");
  });
});
