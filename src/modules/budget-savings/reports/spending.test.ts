import { expect, it } from "vitest";
import { spending } from "./spending";
const a = {
  id: "a",
  currency: "VND",
  amount: "600000",
  netAmount: "500000",
  spentOn: "2026-12-31",
  status: "confirmed",
};
const refund = {
  expenseId: "a",
  amount: "100000",
  refundedOn: "2027-01-01",
  status: "confirmed",
};
it("keeps the expense in the original period and the refund in its own period", () => {
  expect(
    spending(
      [a, a, { ...a, id: "b", status: "pending" }],
      [refund],
      [],
      "",
      "2026-12-31",
    ),
  ).toEqual([
    {
      currency: "VND",
      count: 1,
      original: "600000",
      current: "500000",
      changes: "0",
    },
  ]);
  expect(
    spending(
      [a],
      [refund, { ...refund, status: "pending" }],
      [],
      "2027-01-01",
      "",
    ),
  ).toEqual([
    {
      currency: "VND",
      count: 0,
      original: "0",
      current: "0",
      changes: "-100000",
    },
  ]);
});
it("uses signed minor units and separates currencies and inaccessible rows", () => {
  const b = {
    ...a,
    id: "b",
    currency: "USD",
    amount: "9007199254740993.11",
    netAmount: "9007199254740993.10",
  };
  expect(
    spending(
      [a, b],
      [{ ...refund, expenseId: "hidden" }],
      [
        {
          expenseId: "b",
          deltaAmount: "-0.01",
          adjustedOn: a.spentOn,
          status: "confirmed",
        },
      ],
      "",
      "",
    ),
  ).toEqual([
    {
      currency: "VND",
      count: 1,
      original: a.amount,
      current: a.netAmount,
      changes: "0",
    },
    {
      currency: "USD",
      count: 1,
      original: b.amount,
      current: b.netAmount,
      changes: "-0.01",
    },
  ]);
});
