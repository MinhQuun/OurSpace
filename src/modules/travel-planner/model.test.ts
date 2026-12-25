import { describe, expect, it } from "vitest";
import {
  buildDirectionsUrl,
  canEditTrip,
  formatDurationMinutes,
  formatTripDateLabel,
  tripDateProblem,
  tripDraftProblem,
} from "./model";

describe("travel-planner model", () => {
  it("accepts Dreaming trip with no dates and rejects end before start", () => {
    expect(
      tripDraftProblem({
        op: "trip.create",
        title: "Thụy Sĩ mơ ước",
        dateCertainty: "unknown",
      }),
    ).toBeNull();
    expect(
      tripDateProblem({
        dateCertainty: "confirmed",
        startDate: "2027-05-10",
        endDate: "2027-05-09",
      }),
    ).toContain("trước ngày bắt đầu");
    expect(
      tripDateProblem({
        dateCertainty: "confirmed",
        startDate: "2027-05-10",
        endDate: "2027-05-10",
      }),
    ).toBeNull();
  });

  it("rejects whitespace-only title and invalid timezone or currency", () => {
    expect(tripDraftProblem({ op: "trip.create", title: "   " })).toBeTruthy();
    expect(
      tripDraftProblem({
        op: "trip.create",
        title: "Tokyo",
        timeZone: "Not/A_Zone",
      }),
    ).toBeTruthy();
    expect(
      tripDraftProblem({
        op: "trip.create",
        title: "Tokyo",
        mainCurrency: "vn",
      }),
    ).toBeTruthy();
  });

  it("formats tentative and unscheduled trip dates without fake 01/01", () => {
    expect(
      formatTripDateLabel({
        dateCertainty: "unknown",
        tentativePeriod: "",
        startDate: null,
        endDate: null,
      }),
    ).toBe("Chưa chốt ngày");
    expect(
      formatTripDateLabel({
        dateCertainty: "tentative",
        tentativePeriod: "Tháng 4/2027",
        startDate: null,
        endDate: null,
      }),
    ).toBe("Dự kiến: Tháng 4/2027");
    expect(
      formatTripDateLabel({
        dateCertainty: "confirmed",
        tentativePeriod: "",
        startDate: "2027-05-01",
        endDate: "2027-05-01",
      }),
    ).toBe("2027-05-01 (Trong ngày)");
  });

  it("blocks edit permission for commenter, viewer and frozen spaces", () => {
    expect(canEditTrip({ role: "owner", frozen: false })).toBe(true);
    expect(canEditTrip({ role: "editor", frozen: false })).toBe(true);
    expect(canEditTrip({ role: "commenter", frozen: false })).toBe(false);
    expect(canEditTrip({ role: "viewer", frozen: false })).toBe(false);
    expect(canEditTrip({ role: "owner", frozen: true })).toBe(false);
  });

  it("builds directions only from valid coordinates or address and computes real instant duration", () => {
    expect(buildDirectionsUrl({})).toBeNull();
    expect(buildDirectionsUrl({ coordinates: "999,200" })).toBeNull();
    expect(buildDirectionsUrl({ coordinates: "10.77, 106.70" })).toContain(
      "destination=10.77%2C106.7",
    );
    expect(buildDirectionsUrl({ address: "123 Lê Lợi, Q1" })).toContain(
      "google.com/maps/dir",
    );
    expect(
      formatDurationMinutes(
        "2027-04-01T16:00:00.000Z",
        "2027-04-01T22:30:00.000Z",
      ),
    ).toBe("6 giờ 30 phút");
  });
});
