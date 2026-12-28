import { expect, it } from "vitest";
import { deliveryInstant } from "./delivery-time";

const zone = "America/New_York";
it("rejects missing hours and offset mismatches", () => {
  expect(deliveryInstant("2030-03-10T02:15", zone)).toBeNull();
  expect(deliveryInstant("2030-03-10T02:15:00-05:00", zone)).toBeNull();
  expect(deliveryInstant("2030-07-01T12:00:00-05:00", zone)).toBeNull();
});
it("requires a choice between repeated hours", () => {
  const wall = "2030-11-03T01:15";
  expect(deliveryInstant(wall, zone)).toBeNull();
  expect(deliveryInstant(wall, zone, -240)).toBe("2030-11-03T05:15:00.000Z");
  expect(deliveryInstant(wall, zone, -300)).toBe("2030-11-03T06:15:00.000Z");
});
it("keeps UTC precision and rejects invalid dates or zones", () => {
  const now = "2030-01-01T00:10:01.123456Z";
  expect(deliveryInstant(now, zone)).toBe(now);
  expect(deliveryInstant("2030-02-30T01:00Z", zone)).toBeNull();
  expect(deliveryInstant(now, "")).toBeNull();
  expect(deliveryInstant(now, "Unknown/City")).toBeNull();
  expect(deliveryInstant("2030-01-01T07:00", "Asia/Ho_Chi_Minh")).toBe(
    "2030-01-01T00:00:00.000Z",
  );
});
