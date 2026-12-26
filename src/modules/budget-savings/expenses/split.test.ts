import { describe, expect, it } from "vitest";
import { computeExactSplit, formatMinorUnits, parseMinorUnits } from "./split";

const A = "10000000-0000-4000-8000-000000000001";
const B = "10000000-0000-4000-8000-000000000002";

describe("M07 exact split calculator (GS-01, GS-07, OP-04)", () => {
  it("GS-01: equal 600000 VND splits 300000 / 300000 with zero remainder", () => {
    const res = computeExactSplit("600000", "VND", "equal", [
      { accountId: A, label: "A" },
      { accountId: B, label: "B" },
    ]);
    expect(res.error).toBeUndefined();
    expect(res.needsRemainderChoice).toBe(false);
    expect(res.remainder).toBe("0");
    expect(res.shares).toEqual([
      { accountId: A, amount: "300000" },
      { accountId: B, amount: "300000" },
    ]);
  });

  it("GS-07 / OP-04: 101001 VND / 2 requires explicit remainder choice and preserves total", () => {
    const preview = computeExactSplit("101001", "VND", "equal", [
      { accountId: A, label: "A" },
      { accountId: B, label: "B" },
    ]);
    expect(preview.needsRemainderChoice).toBe(true);
    expect(preview.remainder).toBe("1");
    expect(preview.remainderAssignee).toBeUndefined();
    expect(preview.shares).toEqual([
      { accountId: A, amount: "50500" },
      { accountId: B, amount: "50500" },
    ]);

    const chosen = computeExactSplit(
      "101001",
      "VND",
      "equal",
      [
        { accountId: A, label: "A" },
        { accountId: B, label: "B" },
      ],
      A,
    );
    expect(chosen.needsRemainderChoice).toBe(false);
    expect(chosen.shares).toEqual([
      { accountId: A, amount: "50501" },
      { accountId: B, amount: "50500" },
    ]);
  });

  it("supports fixed, percentage and weighted exact splits", () => {
    const fixed = computeExactSplit("1000000", "VND", "fixed", [
      { accountId: A, label: "A", value: "700000" },
      { accountId: B, label: "B", value: "300000" },
    ]);
    expect(fixed.error).toBeUndefined();
    expect(fixed.shares[0].amount).toBe("700000");

    const badFixed = computeExactSplit("1000000", "VND", "fixed", [
      { accountId: A, label: "A", value: "600000" },
      { accountId: B, label: "B", value: "300000" },
    ]);
    expect(badFixed.error).toContain("chưa khớp");

    const pct = computeExactSplit("1000000", "VND", "percentage", [
      { accountId: A, label: "A", value: "70" },
      { accountId: B, label: "B", value: "30" },
    ]);
    expect(pct.shares).toEqual([
      { accountId: A, amount: "700000" },
      { accountId: B, amount: "300000" },
    ]);

    const badPct = computeExactSplit("1000000", "VND", "percentage", [
      { accountId: A, label: "A", value: "60" },
      { accountId: B, label: "B", value: "30" },
    ]);
    expect(badPct.error).toContain("100%");

    const weighted = computeExactSplit("1000000", "VND", "weighted", [
      { accountId: A, label: "A", value: "7" },
      { accountId: B, label: "B", value: "3" },
    ]);
    expect(weighted.shares).toEqual([
      { accountId: A, amount: "700000" },
      { accountId: B, amount: "300000" },
    ]);
  });

  it("handles USD cents and rejects fractional VND", () => {
    expect(parseMinorUnits("10.5", "VND")).toBeNull();
    expect(parseMinorUnits("10.50", "USD")).toBe(1050n);
    expect(formatMinorUnits(1050n, "USD")).toBe("10.50");
    const res = computeExactSplit(
      "10.01",
      "USD",
      "equal",
      [
        { accountId: A, label: "A" },
        { accountId: B, label: "B" },
      ],
      B,
    );
    expect(res.remainder).toBe("0.01");
    expect(res.shares).toEqual([
      { accountId: A, amount: "5.00" },
      { accountId: B, amount: "5.01" },
    ]);
  });
});
