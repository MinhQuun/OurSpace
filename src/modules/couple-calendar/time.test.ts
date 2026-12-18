import { describe, expect, it } from "vitest";
import {
  InvalidCalendarTimeError,
  possibleOffsetMinutes,
  resolveLocalDateTime,
} from "./time";

describe("M05 local date-time resolution", () => {
  it("converts a unique local time using the IANA zone offset", () => {
    expect(
      resolveLocalDateTime("2026-01-15T19:30", "Asia/Ho_Chi_Minh"),
    ).toEqual({
      local: "2026-01-15T19:30:00",
      timeZone: "Asia/Ho_Chi_Minh",
      offsetMinutes: 420,
      instant: "2026-01-15T12:30:00.000Z",
    });
  });

  it("rejects nonexistent local time during a DST gap", () => {
    expect(() =>
      resolveLocalDateTime("2025-03-09T02:30", "America/New_York"),
    ).toThrow(InvalidCalendarTimeError);
  });

  it("requires explicit offset choice for a repeated local time", () => {
    expect(() =>
      resolveLocalDateTime("2025-11-02T01:30", "America/New_York"),
    ).toThrow(InvalidCalendarTimeError);
    expect(
      resolveLocalDateTime("2025-11-02T01:30", "America/New_York", -240)
        .instant,
    ).toBe("2025-11-02T05:30:00.000Z");
    expect(
      resolveLocalDateTime("2025-11-02T01:30", "America/New_York", -300)
        .instant,
    ).toBe("2025-11-02T06:30:00.000Z");
  });

  it("offers no offset for a DST gap and both ordered offsets for an overlap", () => {
    expect(
      possibleOffsetMinutes("2025-03-09T02:30", "America/New_York"),
    ).toEqual([]);
    expect(
      possibleOffsetMinutes("2025-11-02T01:30", "America/New_York"),
    ).toEqual([-240, -300]);
    expect(
      possibleOffsetMinutes("2026-01-15T19:30", "Asia/Ho_Chi_Minh"),
    ).toEqual([420]);
  });

  it("rejects invalid calendar dates and time zones", () => {
    expect(() => resolveLocalDateTime("2026-02-30T09:00", "UTC")).toThrow(
      InvalidCalendarTimeError,
    );
    expect(() =>
      resolveLocalDateTime("2026-03-01T09:00", "not/a-time-zone"),
    ).toThrow(InvalidCalendarTimeError);
  });
});
