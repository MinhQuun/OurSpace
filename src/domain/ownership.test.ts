import { describe, expect, it } from "vitest";
import {
  assertCanonicalWriter,
  canonicalOwner,
  type ResourceRef,
} from "./ownership";

describe("canonical domain boundaries", () => {
  it("routes linked finance and calendar writes to the source domain", () => {
    expect(() =>
      assertCanonicalWriter("M04", { type: "expense", id: "expense-id" }),
    ).toThrow();
    expect(() =>
      assertCanonicalWriter("M03", { type: "calendar_event", id: "event-id" }),
    ).toThrow();
    expect(() =>
      assertCanonicalWriter("M07", { type: "expense", id: "expense-id" }),
    ).not.toThrow();
  });
  it("keeps interaction separate from source business commands", () => {
    expect(() =>
      assertCanonicalWriter("M09", { type: "settlement", id: "id" }),
    ).toThrow();
    expect(() =>
      assertCanonicalWriter("M09", { type: "capsule", id: "id" }),
    ).toThrow();
  });
  it("distinguishes place wishlist from bucket wish and rejects unknown types", () => {
    expect(canonicalOwner({ type: "place_wishlist", id: "id" })).toBe("M03");
    expect(canonicalOwner({ type: "wish", id: "id" })).toBe("M06");
    expect(() =>
      canonicalOwner({ type: "toString", id: "id" } as unknown as ResourceRef),
    ).toThrow();
  });
  it("keeps M06 goals/tasks, M09 interaction and M10 identity out of M05 ownership", () => {
    for (const type of ["wish", "goal", "task", "milestone"] as const) {
      expect(() => assertCanonicalWriter("M06", { type, id: "id" })).not.toThrow();
      expect(() => assertCanonicalWriter("M05", { type, id: "id" })).toThrow();
      expect(() => assertCanonicalWriter("M09", { type, id: "id" })).toThrow();
    }
    for (const type of ["calendar_event", "anniversary"] as const) {
      expect(() => assertCanonicalWriter("M05", { type, id: "id" })).not.toThrow();
      expect(() => assertCanonicalWriter("M06", { type, id: "id" })).toThrow();
      expect(() => assertCanonicalWriter("M09", { type, id: "id" })).toThrow();
      expect(() => assertCanonicalWriter("M10", { type, id: "id" })).toThrow();
    }
    for (const type of ["comment", "reaction"] as const) {
      expect(() => assertCanonicalWriter("M09", { type, id: "id" })).not.toThrow();
      expect(() => assertCanonicalWriter("M05", { type, id: "id" })).toThrow();
      expect(() => assertCanonicalWriter("M06", { type, id: "id" })).toThrow();
    }
    for (const type of ["account", "profile", "space", "permission", "notification"] as const) {
      expect(() => assertCanonicalWriter("M10", { type, id: "id" })).not.toThrow();
      expect(() => assertCanonicalWriter("M05", { type, id: "id" })).toThrow();
      expect(() => assertCanonicalWriter("M06", { type, id: "id" })).toThrow();
    }
  });
  it("keeps M08 Reveal/Opened ownership separate from M05 Anniversary and RSVP", () => {
    for (const type of ["moment", "letter", "surprise", "capsule"] as const) {
      expect(canonicalOwner({ type, id: "id" })).toBe("M08");
      expect(() => assertCanonicalWriter("M08", { type, id: "id" })).not.toThrow();
      expect(() => assertCanonicalWriter("M05", { type, id: "id" })).toThrow();
      expect(() => assertCanonicalWriter("M09", { type, id: "id" })).toThrow();
    }
    expect(canonicalOwner({ type: "anniversary", id: "id" })).toBe("M05");
    expect(() =>
      assertCanonicalWriter("M08", { type: "anniversary", id: "id" }),
    ).toThrow();
  });
});
