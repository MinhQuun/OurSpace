import { expect, it } from "vitest";
import { moneyCsv } from "./csv";

it("escapes quoted fields and formulas without modifying signed amounts", () => {
  const csv = moneyCsv({
    schema: "v1",
    scope: "personal",
    exportedAt: "now",
    items: [
      { title: '\t=1,"2"\n', amount: "-0.01", history: [{ reason: "+1" }] },
    ],
  });
  expect(csv.startsWith('\uFEFF"schema"')).toBe(true);
  expect(csv).toContain('"\'\t=1,""2""\n"');
  expect(csv).toContain('"-0.01"');
  expect(csv).toContain('"[{""reason"":""+1""}]"');
});
