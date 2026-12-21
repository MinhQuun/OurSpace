import { describe, expect, it } from "vitest";
import { anniversaryCounter, anniversaryOccurrence, anniversaryYears } from "./anniversary-date";

describe("M05 Anniversary calendar dates", () => {
  it("preserves leap day and applies each common-year occurrence policy", () => {
    const base = {
      original_date: "2024-02-29",
      local_today: "2025-02-27",
      yearly: true,
    } as const;
    expect(anniversaryOccurrence({ ...base, feb_29_policy: "feb_28" })).toBe("2025-02-28");
    expect(anniversaryOccurrence({ ...base, feb_29_policy: "mar_1" })).toBe("2025-03-01");
    expect(anniversaryOccurrence({ ...base, local_today: "2028-01-01", feb_29_policy: "mar_1" })).toBe("2028-02-29");
    expect(anniversaryOccurrence({ ...base, local_today: "2023-12-31", feb_29_policy: "feb_28" })).toBe("2024-02-29");
    expect(anniversaryYears({ ...base, feb_29_policy: "feb_28" })).toBe(0);
    expect(anniversaryYears({ ...base, local_today: "2025-03-01", feb_29_policy: "feb_28" })).toBe(1);
  });

  it("shows a future source as a countdown and supports elapsed and ordinal counts", () => {
    const future = { original_date: "2026-12-31", local_today: "2026-12-21" } as const;
    expect(anniversaryCounter({ ...future, yearly: false, feb_29_policy: "feb_28" }, "elapsed"))
      .toEqual({ future: true, days: 10 });
    expect(anniversaryYears({ ...future, yearly: true, feb_29_policy: "feb_28" })).toBeNull();
    const past = { original_date: "2024-02-29", local_today: "2025-03-01", yearly: false, feb_29_policy: "feb_28" } as const;
    expect(anniversaryCounter(past, "elapsed")).toEqual({ future: false, days: 366 });
    expect(anniversaryCounter(past, "ordinal")).toEqual({ future: false, days: 367 });
    const sourceDay = { original_date: "2026-12-21", local_today: "2026-12-21", yearly: false, feb_29_policy: "feb_28" } as const;
    const nextDay = { ...sourceDay, local_today: "2026-12-22" };
    expect(anniversaryCounter(sourceDay, "elapsed")).toEqual({ future: false, days: 0 });
    expect(anniversaryCounter(sourceDay, "ordinal")).toEqual({ future: false, days: 1 });
    expect(anniversaryCounter(nextDay, "elapsed")).toEqual({ future: false, days: 1 });
    expect(anniversaryCounter(nextDay, "ordinal")).toEqual({ future: false, days: 2 });
  });
});
