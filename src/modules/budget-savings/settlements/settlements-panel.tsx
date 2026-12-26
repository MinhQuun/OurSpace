"use client";

import { useState } from "react";
import { displayAmount } from "../model";
import type { ExpenseItem, MoneyContext } from "../expenses/expenses-panel";
import styles from "../workspace.module.css";

export type BalanceLine = {
  expenseId: string;
  title: string;
  spentOn: string;
  direction: "partner_owes_me" | "i_owe_partner";
  amount: string;
  netExpense: string;
};

export type CurrencyBalance = {
  currency: string;
  obligationsIn: string;
  obligationsOut: string;
  settlementsConfirmedIn: string;
  settlementsConfirmedOut: string;
  settlementsPendingIn: string;
  settlementsPendingOut: string;
  net: string;
  direction: "partner_owes_me" | "i_owe_partner" | "settled";
  lines: BalanceLine[];
};

export type SettlementItem = {
  id: string;
  senderMine: boolean;
  receiverMine: boolean;
  senderId: string;
  receiverId: string;
  amount: string;
  currency: string;
  settledOn: string;
  method: string;
  note: string;
  status: string;
  version: number;
  expenseId: string | null;
  reversesSettlementId: string | null;
  correctionReason: string;
  createdAt: string;
  decidedAt: string | null;
  receivedAmount?: string | null;
  receivedCurrency?: string | null;
  fxRate?: string | null;
  fxFee?: string | null;
  fxRemainder?: string | null;
  fxSource?: string | null;
  fxEffectiveDate?: string | null;
};

export type RefundItem = {
  id: string;
  expenseId: string;
  amount: string;
  currency: string;
  refundedOn: string;
  reason: string;
  status: string;
  refundedToMine: boolean;
  myPendingApproval: boolean;
};

export type AdjustmentItem = {
  id: string;
  expenseId: string;
  deltaAmount: string;
  currency: string;
  adjustedOn: string;
  reason: string;
  status: string;
  myPendingApproval: boolean;
};

const settlementStatusLabels: Record<string, string> = {
  pending: "Chờ người nhận xác nhận",
  confirmed: "Đã xác nhận nhận tiền",
  rejected: "Đã từ chối",
  disputed: "Đang tranh chấp",
  cancelled: "Đã hủy",
  reversed: "Đã đảo giao dịch",
};

export function SettlementsPanel({
  context,
  balances,
  settlements,
  refunds,
  adjustments,
  expenses,
  busy,
  save,
}: {
  context: MoneyContext;
  balances: CurrencyBalance[];
  settlements: SettlementItem[];
  refunds: RefundItem[];
  adjustments: AdjustmentItem[];
  expenses: ExpenseItem[];
  busy: boolean;
  save: (fields: Record<string, unknown>) => Promise<boolean>;
}) {
  const [cross, setCross] = useState(false);
  const [amount, setAmount] = useState("");
  const [currency, setCurrency] = useState("VND");
  const [note, setNote] = useState("");
  const [expenseRef, setExpenseRef] = useState("");
  const [reverseReasons, setReverseReasons] = useState<Record<string, string>>(
    {},
  );
  const [refundExp, setRefundExp] = useState("");
  const [refundAmt, setRefundAmt] = useState("");
  const [refundReason, setRefundReason] = useState("");
  const [refundMyShare, setRefundMyShare] = useState("");
  const [refundPartnerShare, setRefundPartnerShare] = useState("");

  const partner = context.partner;
  const confirmedExpenses = expenses.filter((e) => e.status === "confirmed");

  return (
    <section aria-label="Đối soát và hoàn tiền">
      <h3>Số dư chung theo tiền tệ (FN-06)</h3>
      <p>
        Không cộng chéo ngoại tệ. Giao dịch chờ xác nhận không làm giảm số nợ
        chính thức.
      </p>
      {balances.length === 0 && (
        <p>Chưa có nghĩa vụ chung nào được xác nhận.</p>
      )}
      {balances.map((b) => (
        <article key={b.currency}>
          <header>
            <h2>{b.currency}</h2>
            <span>
              {b.direction === "settled"
                ? "Đã cân bằng"
                : b.direction === "partner_owes_me"
                  ? `${partner?.name ?? "Người đồng hành"} cần hoàn bạn ${displayAmount(b.net)} ${b.currency}`
                  : `Bạn cần hoàn ${partner?.name ?? "Người đồng hành"} ${displayAmount(b.net.replace(/^-/, ""))} ${b.currency}`}
            </span>
          </header>
          <p>
            Nghĩa vụ đã duyệt: +{displayAmount(b.obligationsIn)} / -
            {displayAmount(b.obligationsOut)} {b.currency} · Đã đối soát:{" "}
            {displayAmount(b.settlementsConfirmedIn)} nhận /{" "}
            {displayAmount(b.settlementsConfirmedOut)} trả
          </p>
          {(b.settlementsPendingIn !== "0" ||
            b.settlementsPendingOut !== "0") && (
            <p role="note">
              Đang chờ người nhận xác nhận (chưa trừ nợ):{" "}
              {displayAmount(b.settlementsPendingIn)} nhận /{" "}
              {displayAmount(b.settlementsPendingOut)} trả {b.currency}
            </p>
          )}
          <details>
            <summary>Chi tiết từng dòng ({b.lines.length})</summary>
            {b.lines.map((l) => (
              <p key={l.expenseId}>
                {l.spentOn} · {l.title} (chi ròng {displayAmount(l.netExpense)}{" "}
                {b.currency}) ·{" "}
                {l.direction === "partner_owes_me"
                  ? `${partner?.name ?? "Partner"} → Bạn`
                  : `Bạn → ${partner?.name ?? "Partner"}`}{" "}
                {displayAmount(l.amount)} {b.currency}
              </p>
            ))}
          </details>
        </article>
      ))}

      {partner && (
        <details className={styles.create}>
          <summary>Ghi nhận thanh toán đối soát (Settlement)</summary>
          <p>
            Việc đánh dấu đã chuyển chỉ tạo trạng thái chờ; số nợ chỉ giảm khi
            người nhận xác nhận đã nhận tiền. Không làm tăng chi tiêu.
          </p>
          <form
            onSubmit={async (e) => {
              e.preventDefault();
              if (
                await save({
                  op: cross
                    ? "settlement.create_cross_currency"
                    : "settlement.create",
                  ...(cross
                    ? {
                        ...Object.fromEntries(new FormData(e.currentTarget)),
                        acceptFx: true,
                      }
                    : {}),
                  receiverId: partner.id,
                  amount,
                  currency,
                  settledOn: new Date().toISOString().slice(0, 10),
                  note,
                  expenseId: cross ? undefined : expenseRef || undefined,
                })
              ) {
                setAmount("");
                setNote("");
                setExpenseRef("");
              }
            }}
          >
            <label>
              Số tiền đã chuyển
              <input
                value={amount}
                onChange={(e) => setAmount(e.target.value)}
                inputMode="decimal"
                required
              />
            </label>
            <label>
              Tiền tệ
              <select
                value={currency}
                onChange={(e) => setCurrency(e.target.value)}
              >
                {["VND", "JPY", "USD", "EUR"].map((c) => (
                  <option key={c}>{c}</option>
                ))}
              </select>
            </label>
            <label>
              <input
                type="checkbox"
                checked={cross}
                onChange={(e) => setCross(e.target.checked)}
              />
              Người nhận nhận ngoại tệ khác
            </label>
            {cross ? (
              <fieldset>
                <legend>Đối soát khác tiền tệ</legend>
                <p>
                  Thực trả theo đồng tiền nợ · {amount} {currency}. Số tiền nhận
                  cộng phí phải bằng số tiền trả nhân tỷ giá. Không làm tròn tự
                  động.
                </p>
                <label>
                  Tiền nhận
                  <select name="receivedCurrency">
                    {["VND", "JPY", "USD", "EUR"]
                      .filter((c) => c !== currency)
                      .map((c) => (
                        <option key={c}>{c}</option>
                      ))}
                  </select>
                </label>
                <label>
                  Thực nhận
                  <input name="receivedAmount" inputMode="decimal" />
                </label>
                <label>
                  Tỷ giá đã thống nhất
                  <input name="fxRate" inputMode="decimal" />
                </label>
                <label>
                  Ngày tỷ giá
                  <input name="fxEffectiveDate" type="date" />
                </label>
                <label>
                  Nguồn tỷ giá
                  <input name="fxSource" />
                </label>
                <label>
                  Phí theo tiền nhận
                  <input name="fxFee" inputMode="decimal" />
                </label>
                <label>
                  Phần dư theo tiền nhận
                  <input name="fxRemainder" inputMode="decimal" />
                </label>
                <label>
                  <input type="checkbox" required />
                  Tôi đồng ý với thông tin trên. Thiếu dữ liệu hoặc còn phần dư
                  sẽ giữ trạng thái chờ.
                </label>
              </fieldset>
            ) : (
              <label>
                Gắn khoản chi (tùy chọn)
                <select
                  value={expenseRef}
                  onChange={(e) => setExpenseRef(e.target.value)}
                >
                  <option value="">Đối soát chung</option>
                  {confirmedExpenses.map((ex) => (
                    <option key={ex.id} value={ex.id}>
                      {ex.title} ({displayAmount(ex.amount)} {ex.currency})
                    </option>
                  ))}
                </select>
              </label>
            )}
            <label>
              Ghi chú
              <input
                value={note}
                onChange={(e) => setNote(e.target.value)}
                maxLength={1000}
              />
            </label>
            <button type="submit" className={styles.primary} disabled={busy}>
              Gửi ghi nhận hoàn trả
            </button>
          </form>
        </details>
      )}

      <h3>Lịch sử hoàn trả nội bộ ({settlements.length})</h3>
      {settlements.length === 0 && <p>Chưa có giao dịch đối soát nào.</p>}
      {settlements.map((s) => (
        <article key={s.id}>
          <header>
            <strong>
              {s.senderMine ? "Bạn" : (partner?.name ?? "Partner")} →{" "}
              {s.receiverMine ? "Bạn" : (partner?.name ?? "Partner")} ·{" "}
              {displayAmount(s.amount)} {s.currency}
            </strong>
            <span>{settlementStatusLabels[s.status] ?? s.status}</span>
          </header>
          <p>
            Ngày {s.settledOn} · {s.method} {s.note ? `· ${s.note}` : ""}
          </p>
          {s.method === "cross_currency" && (
            <p>
              Nghĩa vụ đề nghị thanh toán và thực trả {s.amount} {s.currency} ·
              Thực nhận {s.receivedAmount ?? "chưa rõ"} {s.receivedCurrency} ·
              Tỷ giá {s.fxRate ?? "chưa có"} ({s.fxSource ?? "chưa rõ nguồn"},{" "}
              {s.fxEffectiveDate ?? "chưa có ngày"}) · Phí{" "}
              {s.fxFee ?? "chưa rõ"} {s.receivedCurrency} · Dư{" "}
              {s.fxRemainder ?? "chưa rõ"} {s.receivedCurrency}
            </p>
          )}
          {s.status === "pending" && s.receiverMine && (
            <div>
              <button
                type="button"
                className={styles.primary}
                disabled={busy}
                onClick={() =>
                  void save({
                    op: "settlement.confirm",
                    acceptFx: s.method === "cross_currency",
                    id: s.id,
                    version: s.version,
                  })
                }
              >
                {s.method === "cross_currency"
                  ? "Đồng ý tỷ giá, phí và xác nhận đã nhận"
                  : "Xác nhận đã nhận"}
              </button>
              <button
                type="button"
                disabled={busy}
                onClick={() =>
                  void save({
                    op: "settlement.dispute",
                    id: s.id,
                    version: s.version,
                    reason: "Chưa nhận được tiền",
                  })
                }
              >
                Báo tranh chấp
              </button>
              <button
                type="button"
                disabled={busy}
                onClick={() =>
                  void save({
                    op: "settlement.reject",
                    id: s.id,
                    version: s.version,
                    reason: "Từ chối xác nhận",
                  })
                }
              >
                Từ chối
              </button>
            </div>
          )}
          {s.status === "pending" && s.senderMine && (
            <button
              type="button"
              disabled={busy}
              onClick={() =>
                void save({
                  op: "settlement.cancel",
                  id: s.id,
                  version: s.version,
                })
              }
            >
              Hủy ghi nhận chờ
            </button>
          )}
          {s.status === "confirmed" && (
            <form
              onSubmit={async (e) => {
                e.preventDefault();
                if (
                  await save({
                    op: "settlement.reverse",
                    id: s.id,
                    version: s.version,
                    reason: reverseReasons[s.id] ?? "",
                  })
                ) {
                  setReverseReasons((prev) => ({ ...prev, [s.id]: "" }));
                }
              }}
            >
              <input
                aria-label="Lý do đảo giao dịch"
                placeholder="Lý do đảo/chỉnh sửa"
                required
                value={reverseReasons[s.id] ?? ""}
                onChange={(e) =>
                  setReverseReasons((prev) => ({
                    ...prev,
                    [s.id]: e.target.value,
                  }))
                }
              />
              <button type="submit" disabled={busy}>
                Đảo giao dịch có lịch sử
              </button>
            </form>
          )}
        </article>
      ))}

      {confirmedExpenses.length > 0 && partner && (
        <details className={styles.panel}>
          <summary>Ghi nhận hoàn tiền nhà cung cấp (Refund)</summary>
          <p>
            Giữ nguyên khoản chi gốc và lịch sử đối soát cũ; phân bổ hoàn tiền
            cần bên bị ảnh hưởng chấp thuận.
          </p>
          <form
            onSubmit={async (e) => {
              e.preventDefault();
              const allocs = [];
              if (!/^0+([.]0+)?$/.test(refundMyShare.trim() || "0")) {
                allocs.push({
                  accountId: context.actorId,
                  amount: refundMyShare,
                });
              }
              if (!/^0+([.]0+)?$/.test(refundPartnerShare.trim() || "0")) {
                allocs.push({
                  accountId: partner.id,
                  amount: refundPartnerShare,
                });
              }
              if (
                await save({
                  op: "refund.create",
                  expenseId: refundExp,
                  amount: refundAmt,
                  reason: refundReason,
                  refundedTo: context.actorId,
                  allocations: allocs,
                })
              ) {
                setRefundAmt("");
                setRefundReason("");
                setRefundMyShare("");
                setRefundPartnerShare("");
              }
            }}
          >
            <label>
              Khoản chi gốc
              <select
                value={refundExp}
                onChange={(e) => setRefundExp(e.target.value)}
                required
              >
                <option value="">Chọn khoản chi</option>
                {confirmedExpenses.map((ex) => (
                  <option key={ex.id} value={ex.id}>
                    {ex.title} ({displayAmount(ex.amount)} {ex.currency})
                  </option>
                ))}
              </select>
            </label>
            <label>
              Số tiền hoàn
              <input
                value={refundAmt}
                onChange={(e) => setRefundAmt(e.target.value)}
                inputMode="decimal"
                required
              />
            </label>
            <label>
              Phần hoàn cho bạn
              <input
                value={refundMyShare}
                onChange={(e) => setRefundMyShare(e.target.value)}
                inputMode="decimal"
              />
            </label>
            <label>
              Phần hoàn cho {partner.name}
              <input
                value={refundPartnerShare}
                onChange={(e) => setRefundPartnerShare(e.target.value)}
                inputMode="decimal"
              />
            </label>
            <label>
              Lý do hoàn tiền
              <input
                value={refundReason}
                onChange={(e) => setRefundReason(e.target.value)}
                required
                maxLength={500}
              />
            </label>
            <button type="submit" className={styles.primary} disabled={busy}>
              Gửi đề xuất hoàn tiền
            </button>
          </form>
        </details>
      )}

      {refunds.length > 0 && (
        <>
          <h3>Hoàn tiền nhà cung cấp ({refunds.length})</h3>
          {refunds.map((rf) => (
            <article key={rf.id}>
              <strong>
                Hoàn {displayAmount(rf.amount)} {rf.currency} · {rf.status}
              </strong>
              <p>
                Ngày {rf.refundedOn} · {rf.reason}
              </p>
              {rf.myPendingApproval && (
                <div>
                  <button
                    type="button"
                    className={styles.primary}
                    disabled={busy}
                    onClick={() =>
                      void save({ op: "refund.approve", id: rf.id })
                    }
                  >
                    Duyệt phân bổ hoàn tiền
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() =>
                      void save({
                        op: "refund.reject",
                        id: rf.id,
                        reason: "Không đồng ý phân bổ hoàn tiền",
                      })
                    }
                  >
                    Từ chối hoàn tiền
                  </button>
                </div>
              )}
            </article>
          ))}
        </>
      )}

      {adjustments.length > 0 && (
        <>
          <h3>Điều chỉnh khoản chi ({adjustments.length})</h3>
          {adjustments.map((adj) => (
            <article key={adj.id}>
              <strong>
                Điều chỉnh {displayAmount(adj.deltaAmount)} {adj.currency} ·{" "}
                {adj.status}
              </strong>
              <p>
                Ngày {adj.adjustedOn} · {adj.reason}
              </p>
              {adj.myPendingApproval && (
                <button
                  type="button"
                  className={styles.primary}
                  disabled={busy}
                  onClick={() =>
                    void save({ op: "adjustment.approve", id: adj.id })
                  }
                >
                  Duyệt điều chỉnh
                </button>
              )}
            </article>
          ))}
        </>
      )}
    </section>
  );
}
