import { describe, expect, it } from "vitest";
import { canRequestPurge } from "./eligibility";

describe("Trash Center manual purge", () => {
  it.each([
    ["M01", "photobook"],
    ["M02", "album"],
    ["M04", "trip"],
  ])("requires server expiry and 720h retention for %s %s", (source_module, source_type) => {
    const item = { source_module, source_type };
    expect(canRequestPurge({ ...item, is_expired: false, is_purgeable: false })).toBe(false);
    expect(canRequestPurge({ ...item, is_expired: false, is_purgeable: true })).toBe(false);
    expect(canRequestPurge({ ...item, is_expired: true, is_purgeable: false })).toBe(false);
    expect(canRequestPurge({ ...item, is_expired: true, is_purgeable: true })).toBe(true);
  });

  it.each([
    ["M02", "media"],
    ["M01", "trip"],
    ["M08", "time_capsule"],
    ["M07", "expense"],
  ])("does not offer manual deletion of %s %s", (source_module, source_type) => {
    expect(
      canRequestPurge({
        source_module,
        source_type,
        is_expired: true,
        is_purgeable: true,
      }),
    ).toBe(false);
  });
});
