"use client";
import { useState } from "react";
import { displayAmount, type Choice } from "../model";
import {
  expenseStatusLabels,
  type ExpenseItem,
  type MoneyCategory,
  type MoneyContext,
} from "../expenses/expenses-panel";
import type {
  RefundItem,
  AdjustmentItem,
} from "../settlements/settlements-panel";
import { spending } from "./spending";
import styles from "../workspace.module.css";

export type RecoveryData = {
  permissions: {
    id: string;
    grant: string;
    revision: string | null;
    allowed: boolean;
  }[];
  trash: { id: string; title: string; expiresAt: string }[];
  exports: { id: string; scope: string; createdAt: string }[];
};
type Data = RecoveryData & {
  context: MoneyContext;
  trips: { id: string; title: string }[];
  categories: MoneyCategory[];
  expenses: ExpenseItem[];
  adjustments: AdjustmentItem[];
  refunds: RefundItem[];
  funds: Choice[];
  budgets: Choice[];
  recurring: Choice[];
};
const dateTime = (date: string) => new Date(date).toLocaleString("vi-VN");
export function ReportsPanel({
  data,
  save,
}: {
  data: Data;
  save: (input: Record<string, unknown>) => Promise<boolean>;
}) {
  const [search, setSearch] = useState("");
  const [category, setCategory] = useState("");
  const [trip, setTrip] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [currency, setCurrency] = useState("");
  const [status, setStatus] = useState("");
  const [scope, setScope] = useState("personal");
  const canExportShared = data.context.partner?.spaceState === "active";
  const unavailable = scope === "shared" && !canExportShared;
  const records = [
    ...data.funds,
    ...data.expenses,
    ...data.budgets,
    ...data.recurring,
  ];
  const matching = data.expenses.filter(
    (e) =>
      (!currency || currency === e.currency) &&
      (!status || status === e.status) &&
      (!category || category === e.categoryId) &&
      (!trip || e.tripIds.includes(trip)) &&
      [e.title, e.notes, e.categoryLabel].some((t) =>
        t
          ?.toLocaleLowerCase("vi")
          .includes(search.trim().toLocaleLowerCase("vi")),
      ),
  );
  const inPeriod = matching.filter(
    (e) => (!from || e.spentOn >= from) && (!to || e.spentOn <= to),
  );
  const totals = spending(matching, data.refunds, data.adjustments, from, to);
  return (
    <>
      <section className={styles.panel}>
        <h2>Chi tiêu theo kỳ</h2>
        <div className={styles.filters}>
          <label>
            Tìm khoản chi
            <input
              type="search"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </label>
          <label>
            Từ ngày
            <input
              type="date"
              value={from}
              onChange={(e) => setFrom(e.target.value)}
            />
          </label>
          <label>
            Đến ngày
            <input
              type="date"
              value={to}
              onChange={(e) => setTo(e.target.value)}
            />
          </label>
          <label>
            Danh mục
            <select
              value={category}
              onChange={(e) => setCategory(e.target.value)}
            >
              <option value="">Tất cả</option>
              {data.categories.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.label}
                </option>
              ))}
            </select>
          </label>
          <label>
            Chuyến đi
            <select value={trip} onChange={(e) => setTrip(e.target.value)}>
              <option value="">Tất cả</option>
              {data.trips.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.title}
                </option>
              ))}
            </select>
          </label>
          <label>
            Tiền tệ
            <select
              value={currency}
              onChange={(e) => setCurrency(e.target.value)}
            >
              <option value="">Tất cả</option>
              {Array.from(
                new Set(data.expenses.map((e) => e.currency)),
                (c) => (
                  <option key={c}>{c}</option>
                ),
              )}
            </select>
          </label>
          <label>
            Trạng thái
            <select value={status} onChange={(e) => setStatus(e.target.value)}>
              <option value="">Tất cả</option>
              {Object.entries(expenseStatusLabels)
                .filter(([k]) => k !== "approved")
                .map(([key, label]) => (
                  <option key={key} value={key}>
                    {label}
                  </option>
                ))}
            </select>
          </label>
        </div>
        {from && to && from > to ? (
          <p role="alert">Ngày kết thúc phải từ ngày bắt đầu trở đi.</p>
        ) : (
          <>
            <p>
              Tổng chỉ gồm khoản đã xác nhận. Điều chỉnh trong kỳ tính theo ngày
              điều chỉnh hoặc hoàn tiền, kể cả khi khoản gốc nằm ở kỳ trước.
            </p>
            {!totals.length && <p>Chưa có chi tiêu đã xác nhận trong kỳ.</p>}
            {totals.length > 1 && (
              <p>
                Các đồng tiền được thống kê riêng. Xem tỷ giá và phần thiếu ở
                mục FX.
              </p>
            )}
            {totals.map((t) => (
              <article key={t.currency}>
                <h3>
                  {t.currency} · {t.count} khoản đã xác nhận
                </h3>
                <p>Chi gốc trong kỳ · {displayAmount(t.original)}</p>
                <p>Điều chỉnh trong kỳ · {displayAmount(t.changes)}</p>
                <strong>
                  Giá trị hiện tại của các khoản gốc ·{" "}
                  {displayAmount(t.current)} {t.currency}
                </strong>
              </article>
            ))}
            <h3>Khoản chi trong kỳ ({inPeriod.length})</h3>
            {inPeriod.map((e) => (
              <details key={e.id}>
                <summary>
                  {e.spentOn} · {e.title} · {displayAmount(e.netAmount)}{" "}
                  {e.currency} · {expenseStatusLabels[e.status]}
                </summary>
                <p>
                  {e.categoryLabel ?? "Chưa phân loại"} · Gốc{" "}
                  {displayAmount(e.amount)} {e.currency}
                </p>
                {e.owner && (
                  <form
                    onSubmit={(event) => {
                      event.preventDefault();
                      void save({
                        op: "expense.trash",
                        id: e.id,
                        version: e.version,
                        reason: new FormData(event.currentTarget).get("reason"),
                      });
                    }}
                  >
                    <label>
                      Lý do xóa
                      <input name="reason" required maxLength={500} />
                    </label>
                    <button>Chuyển vào thùng rác</button>
                    <p>
                      Thao tác này thu hồi quyền chia sẻ. Với nghĩa vụ đã xác
                      nhận, hãy đối soát hoặc điều chỉnh.
                    </p>
                  </form>
                )}
              </details>
            ))}
          </>
        )}
      </section>
      <section className={styles.panel}>
        <h2>Thùng rác</h2>
        <p>
          Khôi phục trong 30 ngày. Khoản chi trở lại ở chế độ riêng tư và giữ
          các liên kết gốc.
        </p>
        {data.trash.map((t) => (
          <article key={t.id}>
            {t.title} · Đến {dateTime(t.expiresAt)}{" "}
            <button
              onClick={() => void save({ op: "expense.restore", id: t.id })}
            >
              Khôi phục {t.title}
            </button>
          </article>
        ))}
      </section>
      <section className={styles.panel}>
        <h2>Xuất dữ liệu</h2>
        <p>
          Xuất toàn bộ phạm vi đã chọn, không áp dụng bộ lọc phía trên. Tệp
          không kèm chứng từ. Nếu dữ liệu hoặc quyền thay đổi, hãy tạo yêu cầu
          mới.
        </p>
        {data.permissions.map((p) => {
          const item = records.find((i) => i.id === p.id);
          return (
            item && (
              <article key={p.id}>
                {item.title}{" "}
                <button
                  onClick={() =>
                    void save({
                      op: "export.permission",
                      ...p,
                      version: item.version,
                      allowed: !p.allowed,
                    })
                  }
                >
                  {p.allowed
                    ? "Thu hồi quyền xuất"
                    : "Cho người đồng hành xuất"}{" "}
                  · {item.title}
                </button>
              </article>
            )
          );
        })}
        <div className={styles.filters}>
          <label>
            Phạm vi xuất
            <select value={scope} onChange={(e) => setScope(e.target.value)}>
              <option value="personal">Dữ liệu riêng tư</option>
              <option value="shared" disabled={!canExportShared}>
                Dữ liệu chung được phép xuất
              </option>
            </select>
          </label>
          {unavailable && (
            <p role="status">
              Quyền xuất chung đã hết. Bạn vẫn có thể chọn dữ liệu riêng tư.
            </p>
          )}
          <button
            disabled={unavailable}
            onClick={() =>
              void save({ op: "export.create", scope, confirmed: true })
            }
          >
            Tạo bản xuất
          </button>
        </div>
        {data.exports.map((j) => (
          <article key={j.id}>
            {j.scope === "personal" ? "Riêng tư" : "Chung"} ·{" "}
            {dateTime(j.createdAt)}{" "}
            {["csv", "json"].map((format) => (
              <span key={format}>
                <a
                  download
                  href={
                    "/api/budget-savings?view=download&id=" +
                    j.id +
                    "&format=" +
                    format
                  }
                >
                  Tải {format.toUpperCase()}
                </a>{" "}
              </span>
            ))}
          </article>
        ))}
      </section>
    </>
  );
}
