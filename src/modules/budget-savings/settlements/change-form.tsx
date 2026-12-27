"use client";

import { useState } from "react";
import type { ExpenseItem, MoneyContext } from "../expenses/expenses-panel";
import { formatMinorUnits, parseMinorUnits } from "../expenses/split";
import { displayAmount } from "../model";
import styles from "../workspace.module.css";

type Save = (input: Record<string, unknown>) => Promise<boolean>;
type ChangeDetail = {
  netBefore: string | null;
  netAfter: string | null;
  moneyPartyMine: boolean | null;
  expenseVersion: number | null;
  shares: { mine: boolean; amount: string; decision: string }[];
};

function signed(value: string, currency: string) {
  const units = parseMinorUnits(value.replace(/^-/, ""), currency);
  return units === null ? null : value.startsWith("-") ? -units : units;
}

export function ChangeSummary({
  row,
  title,
}: {
  row: ChangeDetail;
  title?: string;
}) {
  if (!row.netBefore || !row.netAfter) return null;
  return (
    <>
      <p>
        {title} · Phiên bản {row.expenseVersion} ·{" "}
        {displayAmount(row.netBefore)} → {displayAmount(row.netAfter)}
      </p>
      <p>
        Người trả hoặc nhận tiền ·{" "}
        {row.moneyPartyMine ? "Bạn" : "Người đồng hành"}
      </p>
      {row.shares.map((s, i) => (
        <p key={i}>
          {s.mine ? "Bạn" : "Người đồng hành"} · {displayAmount(s.amount)} ·{" "}
          {s.decision === "pending"
            ? "Chờ duyệt"
            : s.decision === "approved"
              ? "Đã duyệt"
              : "Đã từ chối"}
        </p>
      ))}
    </>
  );
}

export type ChangeFields = ChangeDetail;
export function ChangeForm({
  expenses,
  context,
  save,
  refund,
}: {
  expenses: ExpenseItem[];
  context: MoneyContext;
  save: Save;
  refund: boolean;
}) {
  const [id, setId] = useState("");
  const selected = expenses.find((e) => e.id === id);
  return (
    <details className={styles.panel}>
      <summary>
        {refund
          ? "Ghi nhận hoàn tiền nhà cung cấp (Refund)"
          : "Đề xuất điều chỉnh khoản chi"}
      </summary>
      <p>
        Giữ nguyên khoản chi và các lần đối soát trước. Mỗi người liên quan cần
        duyệt phần thay đổi.
      </p>
      <label>
        {refund ? "Khoản chi gốc" : "Khoản chi cần điều chỉnh"}
        <select value={id} onChange={(e) => setId(e.target.value)}>
          <option value="">Chọn khoản chi</option>
          {expenses
            .filter((e) => e.editable)
            .map((e) => (
              <option key={e.id} value={e.id}>
                {e.title} · {displayAmount(e.netAmount)} {e.currency}
              </option>
            ))}
        </select>
      </label>
      {selected && (
        <ChangeInputs
          key={selected.id + "-" + selected.version + "-" + selected.netAmount}
          expense={selected}
          context={context}
          refund={refund}
          save={save}
          reset={() => setId("")}
        />
      )}
    </details>
  );
}

function ChangeInputs({
  expense,
  context,
  refund,
  save,
  reset,
}: {
  expense: ExpenseItem;
  context: MoneyContext;
  refund: boolean;
  save: Save;
  reset: () => void;
}) {
  const [amount, setAmount] = useState("");
  const [mine, setMine] = useState("");
  const [other, setOther] = useState("");
  const { currency } = expense;
  const partner = context.partner;
  const shared =
    partner &&
    expense.shared &&
    [...expense.allocations, ...expense.payments].some(
      (p) => p.accountId === partner.id,
    );
  const original = signed(expense.netAmount, currency);
  const delta = signed(amount, currency);
  const own = signed(shared ? mine || "0" : amount, currency);
  const theirs = signed(shared ? other || "0" : "0", currency);
  const after =
    original !== null && delta !== null
      ? original + (refund ? -delta : delta)
      : null;
  const valid =
    delta !== null &&
    delta !== 0n &&
    own !== null &&
    theirs !== null &&
    own + theirs === delta &&
    after !== null &&
    (refund
      ? after >= 0n && delta > 0n && own >= 0n && theirs >= 0n
      : after > 0n);
  return (
    <form
      onSubmit={async (e) => {
        e.preventDefault();
        if (!valid) return;
        const values = Object.fromEntries(new FormData(e.currentTarget));
        const parts = [
          { accountId: context.actorId, amount: shared ? mine || "0" : amount },
        ];
        if (shared && partner)
          parts.push({ accountId: partner.id, amount: other || "0" });
        if (
          await save({
            expenseId: expense.id,
            version: expense.version,
            reason: values.reason,
            date: values.date,
            ...(refund
              ? {
                  op: "refund.create",
                  amount,
                  refundedTo: values.party,
                  allocations: parts,
                }
              : {
                  op: "adjustment.create",
                  deltaAmount: amount,
                  paidBy: values.party,
                  allocationsDelta: parts,
                }),
          })
        )
          reset();
      }}
    >
      <label>
        {refund ? "Số tiền hoàn" : "Chênh lệch tăng hoặc giảm"}
        <input
          value={amount}
          onChange={(e) => setAmount(e.target.value)}
          inputMode={refund ? "decimal" : "text"}
          required
        />
      </label>
      <label>
        {refund ? "Người nhận hoàn" : "Người trả phần chênh lệch"}
        <select required name="party" defaultValue="">
          <option value="">Chọn người</option>
          <option value={context.actorId}>Bạn</option>
          {shared && partner && (
            <option value={partner.id}>{partner.name}</option>
          )}
        </select>
      </label>
      {shared && partner && (
        <>
          <label>
            {refund ? "Phần hoàn cho bạn" : "Điều chỉnh phần bạn"}
            <input value={mine} onChange={(e) => setMine(e.target.value)} />
          </label>
          <label>
            {refund ? "Phần hoàn cho " : "Điều chỉnh phần "}
            {partner.name}
            <input value={other} onChange={(e) => setOther(e.target.value)} />
          </label>
        </>
      )}
      <label>
        {refund ? "Ngày hoàn" : "Ngày điều chỉnh"}
        <input type="date" required name="date" />
      </label>
      <label>
        {refund ? "Lý do hoàn tiền" : "Lý do điều chỉnh"}
        <input required name="reason" maxLength={500} />
      </label>
      {valid && after !== null ? (
        <p>
          Giá trị ròng · {displayAmount(expense.netAmount)} →{" "}
          {displayAmount(formatMinorUnits(after, currency))} {currency}
        </p>
      ) : (
        <p>Kiểm tra tổng phân bổ và số còn lại.</p>
      )}
      <button disabled={!valid} className={styles.primary}>
        {refund ? "Gửi đề xuất hoàn tiền" : "Gửi đề xuất điều chỉnh"}
      </button>
    </form>
  );
}
