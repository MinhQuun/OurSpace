"use client";

import Link from "next/link";
import { useCallback, useState } from "react";
import { readMoney, useMoney } from "./client";
import {
  displayAmount,
  percentage,
  progressBarValue,
  states,
  type Fund,
  type MoneySpace,
} from "./model";
import {
  ExpensesPanel,
  type ExpenseItem,
  type MoneyCategory,
  type MoneyContext,
} from "./expenses/expenses-panel";
import {
  SettlementsPanel,
  type AdjustmentItem,
  type CurrencyBalance,
  type RefundItem,
  type SettlementItem,
} from "./settlements/settlements-panel";
import {
  PlanningPanel,
  type BudgetItem,
  type FxSnapshotItem,
  type MultiCurrencySummary,
  type RecurringRuleItem,
} from "./planning/planning-panel";
import { ReportsPanel, type RecoveryData } from "./reports/reports-panel";
import type { LinkOptions } from "./expenses/expense-links";
import { ProgressSummary } from "./progress";
import styles from "./workspace.module.css";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

export function MoneyWorkspace() {
  const [targetCurrency, setTargetCurrency] = useState("VND");
  const load = useCallback(
    () =>
      readMoney<
        RecoveryData &
          LinkOptions & {
            funds: Fund[];
            spaces: MoneySpace[];
            context: MoneyContext;
            categories: MoneyCategory[];
            expenses: ExpenseItem[];
            balances: CurrencyBalance[];
            settlements: SettlementItem[];
            refunds: RefundItem[];
            adjustments: AdjustmentItem[];
            budgets: BudgetItem[];
            recurring: RecurringRuleItem[];
            fxSnapshots: FxSnapshotItem[];
            multiSummary: MultiCurrencySummary;
            trips: { id: string; title: string }[];
          }
      >("?view=workspace&targetCurrency=" + encodeURIComponent(targetCurrency)),
    [targetCurrency],
  );
  const { data, save, saved, busy, error, refresh } = useMoney(load);
  const [tab, setTab] = useState<
    "savings" | "expenses" | "settlements" | "planning" | "reports"
  >("savings");
  const [filter, setFilter] = useState("");
  const [scope, setScope] = useState("");
  const [spaceFilter, setSpaceFilter] = useState("");
  const funds = data?.funds.filter(
    (f) =>
      (!filter || f.state === filter) &&
      (!scope || (f.shared ? "shared" : "private") === scope) &&
      (!spaceFilter || f.spaceId === spaceFilter),
  );
  const ownSpaces =
    data?.spaces.filter((s) => s.owner && s.state === "active") ?? [];
  return (
    <main className={styles.workspace}>
      <Link href="/">← Our Space</Link>
      <header>
        <div>
          <p>OUR MONEY · TÀI CHÍNH</p>
          <h1>Ngân sách &amp; tiết kiệm</h1>
        </div>
        <button onClick={() => void refresh()} disabled={busy}>
          Cập nhật
        </button>
      </header>
      <nav aria-label="Điều hướng Our Money" className={styles.filters}>
        <button
          type="button"
          className={tab === "savings" ? styles.primary : undefined}
          onClick={() => setTab("savings")}
        >
          Quỹ tiết kiệm
        </button>
        <button
          type="button"
          className={tab === "expenses" ? styles.primary : undefined}
          onClick={() => setTab("expenses")}
        >
          Chi tiêu &amp; Chia tiền
        </button>
        <button
          type="button"
          className={tab === "settlements" ? styles.primary : undefined}
          onClick={() => setTab("settlements")}
        >
          Đối soát &amp; Hoàn tiền
        </button>
        <button
          type="button"
          className={tab === "planning" ? styles.primary : undefined}
          onClick={() => setTab("planning")}
        >
          Ngân sách, Định kỳ &amp; FX
        </button>
        <button
          type="button"
          className={tab === "reports" ? styles.primary : undefined}
          onClick={() => setTab("reports")}
        >
          Báo cáo &amp; Khôi phục
        </button>
      </nav>
      <p>
        Tiền do bạn khai báo, không phải số dư ngân hàng. Mỗi lần góp, rút hoặc
        điều chỉnh đều cần xác nhận. Ứng dụng không chuyển tiền.
      </p>
      {error && <p role="alert">{error}</p>}
      {saved && <p role="status">Đã lưu</p>}
      <fieldset disabled={busy || !data}>
        {tab === "reports" && data && <ReportsPanel data={data} save={save} />}
        {tab === "planning" && data && (
          <PlanningPanel
            categories={data.categories}
            budgets={data.budgets}
            expenses={data.expenses}
            recurring={data.recurring}
            fxSnapshots={data.fxSnapshots}
            multiSummary={data.multiSummary}
            targetCurrency={targetCurrency}
            setTargetCurrency={setTargetCurrency}
            trips={data.trips}
            context={data.context}
            busy={busy}
            save={save}
          />
        )}
        {tab === "settlements" && data && (
          <SettlementsPanel
            context={data.context}
            balances={data.balances}
            settlements={data.settlements}
            refunds={data.refunds}
            adjustments={data.adjustments}
            expenses={data.expenses}
            busy={busy}
            save={save}
          />
        )}
        {tab === "expenses" && data && (
          <ExpensesPanel
            options={data}
            context={data.context}
            categories={data.categories}
            expenses={data.expenses}
            spaces={data.spaces}
            busy={busy}
            save={save}
          />
        )}
        {tab === "savings" && (
          <>
            <section className={styles.panel} aria-label="Không gian tiền">
              <details>
                <summary>Không gian tiền ({data?.spaces.length ?? 0})</summary>
                <p>
                  Chia sẻ không gian tiền không tự chia sẻ quỹ hoặc khoản chi
                  riêng bên trong.
                </p>
                <form
                  onSubmit={async (event) => {
                    event.preventDefault();
                    const form = event.currentTarget;
                    if (
                      await save({
                        op: "space.create",
                        ...Object.fromEntries(new FormData(form)),
                      })
                    ) {
                      form.reset();
                    }
                  }}
                >
                  <label>
                    Tên không gian
                    <input name="title" required maxLength={160} />
                  </label>
                  <label>
                    Tiền tệ mặc định
                    <select name="defaultCurrency" defaultValue="VND">
                      {["VND", "JPY", "USD", "EUR"].map((c) => (
                        <option key={c}>{c}</option>
                      ))}
                    </select>
                  </label>
                  <button className={styles.primary}>
                    Tạo không gian riêng
                  </button>
                </form>
                {data?.spaces.map((s) => (
                  <div key={s.id} className={styles.spaceRow}>
                    <strong>{s.title}</strong> ·{" "}
                    {s.shared ? "Đã chia sẻ" : "Riêng tư"} · {s.defaultCurrency}
                    {s.owner && s.partner && (
                      <button
                        type="button"
                        onClick={() =>
                          void save({
                            op: "space.grant",
                            id: s.id,
                            version: s.version,
                            recipient: s.partner?.recipient,
                            space: s.partner?.space,
                            role: "viewer",
                          })
                        }
                      >
                        Chia sẻ không gian với {s.partner.name}
                      </button>
                    )}
                    {s.owner && s.grantId && (
                      <button
                        type="button"
                        onClick={() =>
                          void save({
                            op: "space.revoke",
                            id: s.id,
                            version: s.version,
                            grant: s.grantId,
                          })
                        }
                      >
                        Thu hồi không gian
                      </button>
                    )}
                  </div>
                ))}
              </details>
            </section>
            <details className={styles.create}>
              <summary>Tạo quỹ tiết kiệm</summary>
              <form
                onSubmit={async (event) => {
                  event.preventDefault();
                  const form = event.currentTarget;
                  const raw = Object.fromEntries(new FormData(form));
                  if (
                    await save({
                      op: "fund.create",
                      ...raw,
                      spaceId: raw.spaceId || undefined,
                    })
                  ) {
                    form.reset();
                    form.closest("details")?.removeAttribute("open");
                    setFilter("");
                    setScope("");
                    setSpaceFilter("");
                  }
                }}
              >
                <label>
                  Tên quỹ
                  <input name="title" required maxLength={160} />
                </label>
                <label>
                  Mục tiêu
                  <input name="target" inputMode="decimal" required />
                </label>
                <label>
                  Số dư ban đầu
                  <input
                    name="opening"
                    defaultValue="0"
                    inputMode="decimal"
                    required
                  />
                </label>
                <label>
                  Tiền tệ
                  <select name="currency">
                    {["VND", "JPY", "USD", "EUR"].map((c) => (
                      <option key={c}>{c}</option>
                    ))}
                  </select>
                </label>
                <label>
                  Không gian tiền
                  <select name="spaceId" defaultValue="">
                    <option value="">Mặc định (Riêng tư)</option>
                    {ownSpaces.map((s) => (
                      <option key={s.id} value={s.id}>
                        {s.title}
                      </option>
                    ))}
                  </select>
                </label>
                <label>
                  Hạn dự kiến
                  <input type="date" name="deadline" />
                </label>
                <label>
                  Trạng thái
                  <select name="state">
                    <option value="active">Đang tích lũy</option>
                    <option value="draft">Bản nháp</option>
                  </select>
                </label>
                <button className={styles.primary}>Tạo quỹ riêng tư</button>
              </form>
            </details>
            <div className={styles.filters}>
              <label>
                Không gian
                <select
                  value={scope}
                  onChange={(e) => setScope(e.target.value)}
                >
                  <option value="">Tất cả</option>
                  <option value="private">Riêng tư</option>
                  <option value="shared">Chia sẻ</option>
                </select>
              </label>
              <label>
                Lọc theo trạng thái
                <select
                  value={filter}
                  onChange={(e) => setFilter(e.target.value)}
                >
                  <option value="">Tất cả</option>
                  {[
                    "draft",
                    "active",
                    "reached",
                    "paused",
                    "completed",
                    "cancelled",
                    "archived",
                  ].map((s) => (
                    <option key={s} value={s}>
                      {states[s]}
                    </option>
                  ))}
                </select>
              </label>
              {data?.spaces.length ? (
                <label>
                  Nhóm không gian
                  <select
                    value={spaceFilter}
                    onChange={(e) => setSpaceFilter(e.target.value)}
                  >
                    <option value="">Tất cả</option>
                    {data.spaces.map((s) => (
                      <option key={s.id} value={s.id}>
                        {s.title}
                      </option>
                    ))}
                  </select>
                </label>
              ) : null}
            </div>
            {!funds && !error && <p>Đang kiểm tra quyền truy cập…</p>}
            {funds?.length === 0 && <p>Chưa có quỹ trong phạm vi này.</p>}
            {funds?.map((f) => (
              <FundCard key={f.id} fund={f} save={save} />
            ))}
          </>
        )}
      </fieldset>
    </main>
  );
}

function FundCard({
  fund: f,
  save,
}: {
  fund: Fund;
  save: (fields: Record<string, unknown>) => Promise<boolean>;
}) {
  const [role, setRole] = useState("viewer");
  const [kind, setKind] = useState("contribution");
  const [correctingId, setCorrectingId] = useState<string | null>(null);
  const [correctReason, setCorrectReason] = useState("");
  const active = ["active", "reached"].includes(f.state);
  const change = (op: string, fields: Record<string, unknown> = {}) =>
    save({ op: "fund." + op, id: f.id, version: f.version, ...fields });
  const partner = f.partner;
  return (
    <article>
      <header>
        <h2>{f.title}</h2>
        <span>{f.shared ? "Chia sẻ" : "Riêng tư"}</span>
      </header>
      <ProgressSummary value={f} />
      <progress
        aria-label={"Tiến độ " + f.title}
        max={100}
        value={progressBarValue(f)}
      />
      <p>
        Tiến độ thực: {percentage(f)} · Ban đầu {displayAmount(f.opening)}{" "}
        {f.currency}
        {f.deadline ? " · Hạn " + f.deadline : ""}
      </p>
      {f.contributorTotals.length > 0 && (
        <p>
          Đóng góp đã xác nhận:{" "}
          {f.contributorTotals
            .map(
              (c) =>
                `${c.mine ? "Bạn" : "Người đồng hành"} (+${displayAmount(c.contributed)} / -${displayAmount(c.withdrawn)}${c.adjusted !== "0" ? ` / điều chỉnh ${displayAmount(c.adjusted)}` : ""} ${f.currency})`,
            )
            .join(" · ")}
        </p>
      )}
      <p>
        Đóng góp không xác định quyền sở hữu. Rút quỹ không tự ghi chi tiêu.
      </p>
      {f.owner && (
        <details>
          <summary>Quyền và trạng thái</summary>
          {partner && (
            <>
              <p>
                Chia sẻ toàn bộ lịch sử quỹ với {partner.name}. Khi cùng quản
                lý, một người gửi đề xuất và người còn lại xác nhận.
              </p>
              <label>
                Quyền của {partner.name}
                <select value={role} onChange={(e) => setRole(e.target.value)}>
                  <option value="viewer">Chỉ xem</option>
                  <option value="editor">Cùng quản lý và xác nhận</option>
                </select>
              </label>
              <button
                onClick={() =>
                  void change("grant", {
                    recipient: partner.recipient,
                    space: partner.space,
                    role,
                  })
                }
              >
                Chia sẻ với {partner.name}
              </button>
            </>
          )}
          {f.grantId && (
            <button onClick={() => void change("revoke", { grant: f.grantId })}>
              Thu hồi quyền
            </button>
          )}
          {active && (
            <button onClick={() => void change("state", { state: "paused" })}>
              Tạm dừng
            </button>
          )}
          {["paused", "draft"].includes(f.state) && (
            <button onClick={() => void change("state", { state: "active" })}>
              Kích hoạt
            </button>
          )}
          {f.state === "reached" && (
            <button
              onClick={() => void change("state", { state: "completed" })}
            >
              Xác nhận hoàn thành
            </button>
          )}
          {["draft", "active", "paused", "reached"].includes(f.state) && (
            <button
              onClick={() => void change("state", { state: "cancelled" })}
            >
              Hủy quỹ
            </button>
          )}
          {f.state !== "archived" && (
            <button onClick={() => void change("state", { state: "archived" })}>
              Lưu trữ quỹ
            </button>
          )}
        </details>
      )}
      {f.editable && active && (
        <form
          key={f.version}
          onSubmit={(event) => {
            event.preventDefault();
            void change("propose", {
              currency: f.currency,
              ...Object.fromEntries(new FormData(event.currentTarget)),
            });
          }}
        >
          <label>
            Biến động
            <select
              name="kind"
              value={kind}
              onChange={(e) => setKind(e.target.value)}
            >
              {["contribution", "withdrawal", "adjustment", "target"].map(
                (s) => (
                  <option key={s} value={s}>
                    {states[s]}
                  </option>
                ),
              )}
            </select>
          </label>
          <label>
            {kind === "target" ? "Mục tiêu mới" : "Số tiền"} ({f.currency})
            <input required inputMode="decimal" name="amount" />
          </label>
          <label>
            Lý do
            <input
              name="reason"
              required={["adjustment", "target"].includes(kind)}
              maxLength={500}
            />
          </label>
          <button className={styles.primary}>Gửi đề xuất</button>
        </form>
      )}
      <h3>Biến động quỹ</h3>
      {!f.movements.length && <p>Chưa phát sinh giao dịch.</p>}
      {f.movements.map((m) => (
        <section key={m.id}>
          <strong>
            {states[m.kind]} · {displayAmount(m.amount)} {f.currency}
          </strong>{" "}
          · {states[m.decision]}
          <p>
            {m.mine ? "Bạn" : "Người đồng hành"} ·{" "}
            {new Date(m.at).toLocaleString("vi-VN")} {m.reason}
          </p>
          {m.reversesMovementId && <small>Điều chỉnh cho biến động cũ.</small>}
          {m.decision === "pending" && f.editable && (
            <>
              {m.canConfirm && (
                <>
                  {active && (
                    <button
                      onClick={() => void change("confirm", { movement: m.id })}
                    >
                      Xác nhận
                    </button>
                  )}
                  <button
                    onClick={() => void change("reject", { movement: m.id })}
                  >
                    Từ chối
                  </button>
                </>
              )}
              {m.mine && (
                <button
                  onClick={() => void change("cancel", { movement: m.id })}
                >
                  Hủy đề xuất
                </button>
              )}
            </>
          )}
          {m.decision === "confirmed" &&
            m.kind !== "target" &&
            f.editable &&
            active && (
              <>
                {correctingId === m.id ? (
                  <form
                    onSubmit={async (event) => {
                      event.preventDefault();
                      if (
                        await change("correct_movement", {
                          movement: m.id,
                          reason: correctReason,
                        })
                      ) {
                        setCorrectingId(null);
                        setCorrectReason("");
                      }
                    }}
                  >
                    <label>
                      Lý do đảo biến động
                      <input
                        required
                        maxLength={500}
                        value={correctReason}
                        onChange={(e) => setCorrectReason(e.target.value)}
                      />
                    </label>
                    <button type="submit">Gửi đảo biến động</button>
                    <button
                      type="button"
                      onClick={() => {
                        setCorrectingId(null);
                        setCorrectReason("");
                      }}
                    >
                      Đóng
                    </button>
                  </form>
                ) : (
                  <button type="button" onClick={() => setCorrectingId(m.id)}>
                    Điều chỉnh đảo
                  </button>
                )}
              </>
            )}
        </section>
      ))}
      <details>
        <summary>Lịch sử quỹ</summary>
        {f.history.map((h) => (
          <p key={h.commandId}>
            {new Date(h.at).toLocaleString("vi-VN")} ·{" "}
            {h.mine ? "Bạn" : "Người đồng hành"} ·{" "}
            {states[h.action] ?? h.action}{" "}
            {h.before && h.before !== h.after ? `${h.before} → ${h.after}` : ""}
          </p>
        ))}
      </details>
      <InteractionPanel
        key={`m09-fund-${f.id}`}
        sourceModule="M07"
        targetType="fund"
        targetId={f.id}
        defaultExpanded={false}
        disclaimer="Bình luận không phải phê duyệt góp/rút tiền hay thay đổi số dư quỹ."
      />
    </article>
  );
}
