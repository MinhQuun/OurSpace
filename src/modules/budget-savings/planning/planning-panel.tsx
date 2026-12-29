"use client";

import Link from "next/link";
import { useState } from "react";
import { displayAmount } from "../model";
import type {
  ExpenseItem,
  MoneyCategory,
  MoneyContext,
} from "../expenses/expenses-panel";
import styles from "../workspace.module.css";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

export type BudgetItem = {
  shared: boolean;
  id: string;
  title: string;
  scope: string;
  owner: boolean;
  version: number;
  categoryId: string | null;
  tripId: string | null;
  timezone: string;
  alertThresholds: number[];
  closedSnapshot: { actualNet: string } | null;
  currency: string;
  limitAmount: string;
  actualNet: string;
  remaining: string;
  pendingAmount: string;
  usagePercent: string;
  alertState: string;
  expenseCount: number;
  expenseIds: string[];
  periodStart: string;
  periodEnd: string;
  status: string;
  rolloverEnabled: boolean;
};

export type RecurringRuleItem = {
  id: string;
  title: string;
  amount: string;
  currency: string;
  shared: boolean;
  cadence: string;
  intervalCount: number;
  version: number;
  owner: boolean;
  timezone: string;
  anchorDate: string;
  dayOfMonth: number | null;
  status: string;
  candidates: {
    id: string;
    shared: boolean;
    expenseStatus: string | null;
    periodKey: string;
    dueDate: string;
    amount: string;
    currency: string;
    status: string;
  }[];
};

export type FxSnapshotItem = {
  id: string;
  baseCurrency: string;
  quoteCurrency: string;
  rate: string;
  effectiveDate: string;
  sourceLabel: string;
  method: string;
};

export type MultiCurrencySummary = {
  originals: { currency: string; total: string; expenseCount: number }[];
  missingCurrencies: string[];
  residues: { currency: string; remainder: string }[];
  conversions: {
    currency: string;
    rate: string;
    exact: string;
    date: string;
  }[];
  fxIncomplete: boolean;
  convertedTotal: string | null;
  targetCurrency: string | null;
};

const alertLabels: Record<string, string> = {
  ok: "Trong hạn mức",
  at_100: "Đạt 100% hạn mức",
  over_100: "Vượt 100% hạn mức (chỉ cảnh báo)",
};

export function PlanningPanel({
  categories,
  budgets,
  expenses,
  recurring,
  fxSnapshots,
  multiSummary,
  targetCurrency,
  setTargetCurrency,
  trips,
  context,
  busy,
  save,
}: {
  categories: MoneyCategory[];
  budgets: BudgetItem[];
  expenses: ExpenseItem[];
  recurring: RecurringRuleItem[];
  fxSnapshots: FxSnapshotItem[];
  multiSummary: MultiCurrencySummary;
  targetCurrency: string;
  setTargetCurrency: (value: string) => void;
  trips: { id: string; title: string }[];
  context: MoneyContext;
  busy: boolean;
  save: (fields: Record<string, unknown>) => Promise<boolean>;
}) {
  const [budgetStatus, setBudgetStatus] = useState("");
  const visibleBudgets = budgets.filter(
    (b) => !budgetStatus || b.status === budgetStatus,
  );
  const byId = new Map(expenses.map((e) => [e.id, e]));
  const [editBudget, setEditBudget] = useState<BudgetItem>();
  const [trip, setTrip] = useState("");
  const [thresholds, setThresholds] = useState("80,100");
  const [cadence, setCadence] = useState("monthly");
  const zone = Intl.DateTimeFormat().resolvedOptions().timeZone;
  const today = new Date().toLocaleDateString("sv-SE");
  const [bTitle, setBTitle] = useState("");
  const [bLimit, setBLimit] = useState("");
  const [bCurr, setBCurr] = useState("VND");
  const [bScope, setBScope] = useState("monthly");
  const [bCat, setBCat] = useState("");
  const [bStart, setBStart] = useState(today.slice(0, 8) + "01");
  const [bEnd, setBEnd] = useState(today);
  const monthEnd = new Date(
    Date.UTC(+bStart.slice(0, 4), +bStart.slice(5, 7), 0),
  );
  const end =
    bScope === "monthly" && bStart ? monthEnd.toISOString().slice(0, 10) : bEnd;
  const [rTitle, setRTitle] = useState("");
  const [rAmt, setRAmt] = useState("");
  const [rCurr, setRCurr] = useState("VND");
  const [rAnchor, setRAnchor] = useState(today);
  const [fxBase, setFxBase] = useState("JPY");
  const [fxQuote, setFxQuote] = useState("VND");
  const [fxRate, setFxRate] = useState("");
  const [fxSource, setFxSource] = useState("");

  return (
    <section aria-label="Ngân sách, định kỳ và đa tiền tệ">
      <h3>Tổng hợp đa tiền tệ</h3>
      <label>
        Đồng tiền báo cáo
        <select
          value={targetCurrency}
          onChange={(e) => setTargetCurrency(e.target.value)}
        >
          {["VND", "JPY", "EUR", "USD"].map((c) => (
            <option key={c}>{c}</option>
          ))}
        </select>
      </label>
      {multiSummary.convertedTotal !== null &&
        multiSummary.originals.length > 0 && (
          <p>
            Quy đổi theo tỷ giá đã xác nhận ·{" "}
            {displayAmount(multiSummary.convertedTotal)}{" "}
            {multiSummary.targetCurrency}
          </p>
        )}
      {multiSummary.conversions.map((c) => (
        <p key={c.currency}>
          1 {c.currency} = {c.rate} {multiSummary.targetCurrency} · {c.date} ·
          Kết quả chính xác {c.exact}
        </p>
      ))}
      {multiSummary.residues.map((r) => (
        <p role="alert" key={r.currency}>
          Còn dư {r.remainder} {multiSummary.targetCurrency} khi đổi từ{" "}
          {r.currency}. Chưa áp dụng làm tròn.
        </p>
      ))}
      {multiSummary.originals.length === 0 ? (
        <p>Chưa có khoản chi đã xác nhận.</p>
      ) : (
        <p>
          {multiSummary.originals
            .map(
              (o) =>
                `${displayAmount(o.total)} ${o.currency} (${o.expenseCount} khoản)`,
            )
            .join(" · ")}
        </p>
      )}
      {multiSummary.missingCurrencies.length > 0 && (
        <p role="alert">
          Thiếu tỷ giá cho: {multiSummary.missingCurrencies.join(", ")}. Không
          cộng gộp các đồng tiền khác nhau.
        </p>
      )}

      <details id="budget-editor" className={styles.create}>
        <summary>
          {editBudget ? "Chỉnh sửa ngân sách" : "Tạo ngân sách mới"}
        </summary>
        <form
          onSubmit={async (e) => {
            e.preventDefault();
            if (
              await save({
                op: editBudget ? "budget.edit" : "budget.create",
                id: editBudget?.id,
                version: editBudget?.version,
                timezone: editBudget?.timezone ?? zone,
                alertThresholds: thresholds.split(",").map((t) => t.trim()),
                tripId: bScope === "trip" ? trip : undefined,
                title: bTitle,
                scope: bScope,
                currency: bCurr,
                limitAmount: bLimit,
                periodStart: bStart,
                periodEnd: end,
                categoryId: bScope === "category" ? bCat : undefined,
              })
            ) {
              setEditBudget(undefined);
              setBTitle("");
              setBLimit("");
            }
          }}
        >
          <label>
            Tên ngân sách
            <input
              value={bTitle}
              onChange={(e) => setBTitle(e.target.value)}
              required
            />
          </label>
          <label>
            Phạm vi
            <select
              value={bScope}
              onChange={(e) => {
                setBScope(e.target.value);
                if (e.target.value === "monthly")
                  setBStart(bStart.slice(0, 8) + "01");
              }}
            >
              <option value="monthly">Tháng (Monthly)</option>
              <option value="category">Danh mục (Category)</option>
              <option value="trip">Chuyến đi (Trip)</option>
              <option value="custom">Tùy chỉnh (Custom)</option>
            </select>
          </label>
          <label>
            Hạn mức
            <input
              value={bLimit}
              onChange={(e) => setBLimit(e.target.value)}
              inputMode="decimal"
              required
            />
          </label>
          <label>
            Tiền tệ
            <select value={bCurr} onChange={(e) => setBCurr(e.target.value)}>
              {["VND", "JPY", "USD", "EUR"].map((c) => (
                <option key={c}>{c}</option>
              ))}
            </select>
          </label>
          {bScope === "category" && (
            <label>
              Danh mục
              <select
                required
                value={bCat}
                onChange={(e) => setBCat(e.target.value)}
              >
                <option value="">Chọn danh mục</option>
                {categories
                  .filter((c) => !c.isArchived)
                  .map((c) => (
                    <option key={c.id} value={c.id}>
                      {c.label}
                    </option>
                  ))}
              </select>
            </label>
          )}
          {bScope === "trip" && (
            <label>
              Chuyến đi
              <select
                required
                value={trip}
                onChange={(e) => setTrip(e.target.value)}
              >
                <option value="">Chọn chuyến đi</option>
                {trips.map((t) => (
                  <option key={t.id} value={t.id}>
                    {t.title}
                  </option>
                ))}
              </select>
            </label>
          )}
          <label>
            Ngưỡng cảnh báo (%)
            <input
              required
              value={thresholds}
              onChange={(e) => setThresholds(e.target.value)}
            />
          </label>
          {bScope === "monthly" ? (
            <label>
              Tháng ngân sách
              <input
                type="month"
                value={bStart.slice(0, 7)}
                required
                onChange={(e) =>
                  setBStart(e.target.value ? e.target.value + "-01" : "")
                }
              />
            </label>
          ) : (
            <label>
              Từ ngày
              <input
                type="date"
                value={bStart}
                required
                onChange={(e) => setBStart(e.target.value)}
              />
            </label>
          )}
          <label>
            Đến ngày
            <input
              type="date"
              value={end}
              readOnly={bScope === "monthly"}
              onChange={(e) => setBEnd(e.target.value)}
              required
            />
          </label>
          <button type="submit" className={styles.primary} disabled={busy}>
            {editBudget ? "Lưu ngân sách" : "Tạo ngân sách"}
          </button>
        </form>
      </details>

      <h3>Ngân sách ({visibleBudgets.length})</h3>
      <label>
        Trạng thái ngân sách
        <select
          value={budgetStatus}
          onChange={(event) => setBudgetStatus(event.target.value)}
        >
          <option value="">Tất cả</option>
          <option value="active">Đang theo dõi</option>
          <option value="closed">Đã chốt kỳ</option>
          <option value="archived">Đã lưu trữ</option>
        </select>
      </label>
      {visibleBudgets.map((b) => (
        <article key={b.id}>
          <header>
            <h2>{b.title}</h2>
            <span>
              {alertLabels[b.alertState] ??
                (b.alertState.startsWith("warning_")
                  ? `Cảnh báo ≥ ${b.alertState.replace("warning_", "")}%`
                  : b.alertState)}
            </span>
          </header>
          <p>
            Đã dùng {displayAmount(b.actualNet)} /{" "}
            {displayAmount(b.limitAmount)} {b.currency} ({b.usagePercent}%) ·
            Còn lại {displayAmount(b.remaining)} {b.currency} · {b.expenseCount}{" "}
            khoản
          </p>
          <p>
            Kỳ {b.periodStart} → {b.periodEnd} · Không rollover tự động · Trạng
            thái {b.status}
          </p>
          <p>
            Chờ duyệt {displayAmount(b.pendingAmount)} {b.currency} ·{" "}
            {b.timezone} · Ngưỡng {b.alertThresholds.join("% / ")}%
          </p>
          <p>
            {b.shared
              ? "Ngân sách chung chỉ tính các khoản chi đã chia sẻ với nhau."
              : "Ngân sách riêng tính các khoản bạn được xem."}
          </p>
          {b.owner && (
            <Link href={`/account/permissions/${b.id}`}>
              Quản lý quyền ngân sách
            </Link>
          )}
          {b.expenseCount > 0 && (
            <details>
              <summary>Khoản chi đã xác nhận ({b.expenseCount})</summary>
              {b.expenseIds.map((id) => {
                const expense = byId.get(id);
                return expense ? (
                  <p key={id}>
                    {expense.spentOn} · {expense.title} · Chi ròng{" "}
                    {displayAmount(expense.netAmount)} {expense.currency}
                  </p>
                ) : null;
              })}
            </details>
          )}
          {b.closedSnapshot && (
            <p>
              Khi chốt kỳ {displayAmount(b.closedSnapshot.actualNet)}{" "}
              {b.currency}
            </p>
          )}
          {b.owner && b.status === "active" && (
            <button
              type="button"
              onClick={() => {
                setEditBudget(b);
                setBTitle(b.title);
                setBCurr(b.currency);
                setBStart(b.periodStart);
                setBEnd(b.periodEnd);
                setBScope(b.scope);
                setBLimit(b.limitAmount);
                setThresholds(b.alertThresholds.join(","));
                setBCat(b.categoryId ?? "");
                setTrip(b.tripId ?? "");
                const form = document.getElementById("budget-editor");
                form?.setAttribute("open", "");
                form?.scrollIntoView();
              }}
            >
              Sửa ngân sách
            </button>
          )}
          {b.owner && b.status === "active" && (
            <button
              type="button"
              disabled={busy}
              onClick={() =>
                void save({ op: "budget.close", id: b.id, version: b.version })
              }
            >
              Chốt kỳ ngân sách
            </button>
          )}
          {b.owner && b.status === "closed" && (
            <button
              type="button"
              disabled={busy}
              onClick={() =>
                void save({
                  op: "budget.archive",
                  id: b.id,
                  version: b.version,
                })
              }
            >
              Lưu trữ ngân sách
            </button>
          )}
          <InteractionPanel
            key={`m09-budget-${b.id}`}
            sourceModule="M07"
            targetType="budget"
            targetId={b.id}
            defaultExpanded={false}
            disclaimer="Bình luận không thay đổi hạn mức hay giao dịch ngân sách."
          />
        </article>
      ))}

      <details className={styles.panel}>
        <summary>Chi phí định kỳ ({recurring.length})</summary>
        <p>Tạo bản ghi chờ (Pending), không tự đánh dấu đã trả.</p>
        <form
          onSubmit={async (e) => {
            e.preventDefault();
            if (
              await save({
                op: "recurring.create",
                title: rTitle,
                amount: rAmt,
                currency: rCurr,
                cadence,
                timezone: zone,
                intervalCount: new FormData(e.currentTarget).get("interval"),
                participants:
                  new FormData(e.currentTarget).get("shared") && context.partner
                    ? [
                        { accountId: context.actorId },
                        { accountId: context.partner.id },
                      ]
                    : undefined,
                anchorDate: rAnchor,
                dayOfMonth: Number(rAnchor.slice(8, 10)),
              })
            ) {
              setRTitle("");
              setRAmt("");
            }
          }}
        >
          <label>
            Tên chi định kỳ
            <input
              value={rTitle}
              onChange={(e) => setRTitle(e.target.value)}
              required
            />
          </label>
          <label>
            Số tiền
            <input
              value={rAmt}
              onChange={(e) => setRAmt(e.target.value)}
              inputMode="decimal"
              required
            />
          </label>
          <label>
            Tiền tệ
            <select value={rCurr} onChange={(e) => setRCurr(e.target.value)}>
              {["VND", "JPY", "USD", "EUR"].map((c) => (
                <option key={c}>{c}</option>
              ))}
            </select>
          </label>
          <label>
            Ngày bắt đầu
            <input
              type="date"
              value={rAnchor}
              onChange={(e) => setRAnchor(e.target.value)}
              required
            />
          </label>
          <label>
            Chu kỳ
            <select
              value={cadence}
              onChange={(e) => setCadence(e.target.value)}
            >
              <option value="daily">Ngày</option>
              <option value="weekly">Tuần</option>
              <option value="monthly">Tháng</option>
              <option value="yearly">Năm</option>
            </select>
          </label>
          <label>
            Lặp sau bao nhiêu chu kỳ
            <input
              type="number"
              min="1"
              max="365"
              name="interval"
              defaultValue="1"
              required
            />
          </label>
          {context.partner?.spaceState === "active" && (
            <label>
              <input name="shared" type="checkbox" />
              Bạn trả và chia đều với {context.partner.name}. Cần duyệt riêng.
            </label>
          )}
          <button type="submit" disabled={busy}>
            Tạo quy tắc định kỳ
          </button>
        </form>
        {recurring.map((rr) => (
          <div key={rr.id} className={styles.spaceRow}>
            <strong>{rr.title}</strong> · {displayAmount(rr.amount)}{" "}
            {rr.currency} · {rr.status}
            <p>
              {rr.timezone} · Mỗi {rr.intervalCount}{" "}
              {
                (
                  {
                    daily: "ngày",
                    weekly: "tuần",
                    monthly: "tháng",
                    yearly: "năm",
                  } as Record<string, string>
                )[rr.cadence]
              }
            </p>
            {rr.owner && rr.status !== "ended" && (
              <>
                <details>
                  <summary>Chỉnh sửa các kỳ sau</summary>
                  <form
                    key={rr.version}
                    onSubmit={(event) => {
                      event.preventDefault();
                      const input = new FormData(event.currentTarget);
                      void save({
                        op: "recurring.edit",
                        id: rr.id,
                        version: rr.version,
                        title: input.get("title"),
                        amount: input.get("amount"),
                        currency: rr.currency,
                        timezone: rr.timezone,
                        intervalCount: input.get("intervalCount"),
                        anchorDate: rr.anchorDate,
                        participants:
                          input.get("shared") && context.partner
                            ? [
                                { accountId: context.actorId },
                                { accountId: context.partner.id },
                              ]
                            : undefined,
                      });
                    }}
                  >
                    <label>
                      Tên mới
                      <input required name="title" defaultValue={rr.title} />
                    </label>
                    <label>
                      Số tiền kỳ sau ({rr.currency})
                      <input
                        required
                        name="amount"
                        inputMode="decimal"
                        defaultValue={rr.amount}
                      />
                    </label>
                    <label>
                      Khoảng lặp
                      <input
                        type="number"
                        name="intervalCount"
                        min="1"
                        max="365"
                        defaultValue={rr.intervalCount}
                        required
                      />
                    </label>
                    {context.partner?.spaceState === "active" && (
                      <label>
                        <input
                          name="shared"
                          type="checkbox"
                          defaultChecked={rr.shared}
                        />
                        Chia đều với {context.partner.name}, bạn trả
                      </label>
                    )}
                    <button>Lưu quy tắc</button>
                  </form>
                </details>
                {rr.status === "active" && (
                  <form
                    onSubmit={(e) => {
                      e.preventDefault();
                      void save({
                        op: "recurring.generate",
                        id: rr.id,
                        periodDate: new FormData(e.currentTarget).get("period"),
                      });
                    }}
                  >
                    <label>
                      Ngày trong kỳ
                      <input
                        name="period"
                        type="date"
                        defaultValue={rr.anchorDate}
                        required
                      />
                    </label>
                    <button>Sinh kỳ dự kiến</button>
                  </form>
                )}
                <button
                  type="button"
                  onClick={() =>
                    void save({
                      op:
                        rr.status === "active"
                          ? "recurring.pause"
                          : "recurring.resume",
                      id: rr.id,
                      version: rr.version,
                    })
                  }
                >
                  {rr.status === "active" ? "Tạm dừng" : "Tiếp tục"}
                </button>
                <button
                  type="button"
                  onClick={() =>
                    void save({
                      op: "recurring.end",
                      id: rr.id,
                      version: rr.version,
                    })
                  }
                >
                  Kết thúc quy tắc
                </button>
              </>
            )}
            {rr.candidates.map((c) => (
              <span key={c.id}>
                {c.periodKey} · {c.dueDate} · {displayAmount(c.amount)}{" "}
                {c.currency} · {c.status}
                {c.expenseStatus === "pending" && " · Khoản chi đang chờ duyệt"}
                {rr.owner && c.status === "pending" && (
                  <button
                    type="button"
                    onClick={() =>
                      void save({ op: "recurring.skip", id: c.id })
                    }
                  >
                    Bỏ qua kỳ
                  </button>
                )}
                {rr.owner && c.status === "pending" && (
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() =>
                      void save({ op: "recurring.confirm", id: c.id })
                    }
                  >
                    {c.shared ? "Tạo khoản chi chờ duyệt" : "Xác nhận đã chi"}
                  </button>
                )}
              </span>
            ))}
          </div>
        ))}
      </details>

      <details className={styles.panel}>
        <summary>Tỷ giá thủ công FX ({fxSnapshots.length})</summary>
        <form
          onSubmit={async (e) => {
            e.preventDefault();
            if (
              await save({
                op: "fx.save",
                baseCurrency: fxBase,
                quoteCurrency: fxQuote,
                rate: fxRate,
                sourceLabel: fxSource,
                effectiveDate: new FormData(e.currentTarget).get(
                  "effectiveDate",
                ),
              })
            ) {
              setFxRate("");
              setFxSource("");
            }
          }}
        >
          <label>
            Từ
            <select value={fxBase} onChange={(e) => setFxBase(e.target.value)}>
              {["JPY", "USD", "EUR", "VND"].map((c) => (
                <option key={c}>{c}</option>
              ))}
            </select>
          </label>
          <label>
            Sang
            <select
              value={fxQuote}
              onChange={(e) => setFxQuote(e.target.value)}
            >
              {["VND", "USD", "EUR", "JPY"].map((c) => (
                <option key={c}>{c}</option>
              ))}
            </select>
          </label>
          <label>
            Tỷ giá xác nhận
            <input
              value={fxRate}
              onChange={(e) => setFxRate(e.target.value)}
              inputMode="decimal"
              required
            />
          </label>
          <label>
            Nguồn tham chiếu
            <input
              value={fxSource}
              onChange={(e) => setFxSource(e.target.value)}
              required
            />
          </label>
          <label>
            Ngày hiệu lực
            <input
              type="date"
              required
              name="effectiveDate"
              defaultValue={today}
            />
          </label>
          <button type="submit" disabled={busy}>
            Lưu snapshot FX
          </button>
        </form>
        {fxSnapshots.map((f) => (
          <p key={f.id}>
            1 {f.baseCurrency} = {f.rate} {f.quoteCurrency} · {f.effectiveDate}{" "}
            · {f.sourceLabel}
          </p>
        ))}
      </details>
    </section>
  );
}
