import { currencyScale, formatMinorUnits } from "../expenses/split";
import type { ExpenseItem } from "../expenses/expenses-panel";
import type {
  AdjustmentItem,
  RefundItem,
} from "../settlements/settlements-panel";

type Entry = Pick<
  ExpenseItem,
  "id" | "currency" | "amount" | "netAmount" | "spentOn" | "status"
>;
type Change = Pick<
  AdjustmentItem,
  "expenseId" | "deltaAmount" | "adjustedOn" | "status"
>;
type Refund = Pick<
  RefundItem,
  "expenseId" | "amount" | "refundedOn" | "status"
>;

// All amounts come from the server in currency precision, including signed deltas.
function units(value: string, currency: string) {
  const [integer, decimal = ""] = value.split(".");
  const scale = currencyScale(currency);
  if (!/^-?\d+(?:\.\d+)?$/.test(value) || decimal.length > scale)
    throw new Error("Sai đơn vị tiền");
  return BigInt(integer + decimal.padEnd(scale, "0"));
}

export function spending(
  entries: Entry[],
  refunds: Refund[],
  changes: Change[],
  from: string,
  to: string,
) {
  const during = (date: string) =>
    (!from || date >= from) && (!to || date <= to);
  const sums = new Map<
    string,
    { original: bigint; current: bigint; changes: bigint; count: number }
  >();
  const byId = new Map(
    entries.filter((e) => e.status === "confirmed").map((e) => [e.id, e]),
  );
  function bucket(currency: string) {
    const row = sums.get(currency) ?? {
      original: 0n,
      current: 0n,
      changes: 0n,
      count: 0,
    };
    sums.set(currency, row);
    return row;
  }
  for (const e of byId.values()) {
    if (!during(e.spentOn)) continue;
    const row = bucket(e.currency);
    row.original += units(e.amount, e.currency);
    row.current += units(e.netAmount, e.currency);
    row.count++;
  }
  for (const c of changes) {
    const e = byId.get(c.expenseId);
    if (e && c.status === "confirmed" && during(c.adjustedOn))
      bucket(e.currency).changes += units(c.deltaAmount, e.currency);
  }
  for (const r of refunds) {
    const e = byId.get(r.expenseId);
    if (e && r.status === "confirmed" && during(r.refundedOn))
      bucket(e.currency).changes -= units(r.amount, e.currency);
  }
  return Array.from(sums, ([currency, b]) => ({
    currency,
    count: b.count,
    original: formatMinorUnits(b.original, currency),
    current: formatMinorUnits(b.current, currency),
    changes: formatMinorUnits(b.changes, currency),
  }));
}
