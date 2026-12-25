import styles from "../travel.module.css";
import type { PanelProps } from "./preparation-panel";

export function Budget({ data, tripId, editable, save }: PanelProps) {
  const { planned, actual, totals } = data.budget;
  const source = (
    <label className={styles.field}>
      Nguồn chi
      <select name="source" defaultValue={tripId}>
        {data.targets.map((t) => (
          <option key={t.id} value={t.id}>
            {t.title}
          </option>
        ))}
      </select>
    </label>
  );
  function submit(op: string) {
    return (e: React.FormEvent<HTMLFormElement>) => {
      e.preventDefault();
      const form = e.currentTarget;
      const fields = Object.fromEntries(new FormData(form));
      if (
        op === "expense.create" &&
        !window.confirm(
          "Xác nhận khoản này do chính bạn đã trả, không chia nợ?",
        )
      )
        return;
      void save({ ...fields, op, payer: "self", confirmed: true }, form);
    };
  }
  const money = (
    <>
      <label className={styles.field}>
        Số tiền
        <input required name="amount" type="number" min="0" step="0.01" />
      </label>
      <label className={styles.field}>
        Tiền tệ
        <input required name="currency" pattern="[A-Z]{3}" placeholder="VND" />
      </label>
    </>
  );
  return (
    <>
      <p>
        Chỉ tính chi phí bạn được phép xem. Mỗi khoản được tính một lần trong
        chuyến đi. Các loại tiền được tổng hợp riêng.
      </p>
      {totals.length === 0 && <p>Chưa có số liệu.</p>}
      {totals.map((t) => (
        <p className={styles.notice} key={t.currency}>
          {t.currency} · Dự kiến {t.planned} · Đã chi {t.spent} · Còn lại{" "}
          {t.remaining}
        </p>
      ))}
      <div className={styles.twoCol}>
        <section className={styles.card}>
          <h3>Dự toán theo danh mục</h3>
          {planned.map((p) => (
            <form
              className={styles.actions}
              key={p.id + ":" + p.version}
              onSubmit={(e) => {
                e.preventDefault();
                void save({
                  op: "budget.save",
                  id: p.id,
                  version: p.version,
                  title: p.category,
                  amount: new FormData(e.currentTarget).get("amount"),
                });
              }}
            >
              <label className={styles.field}>
                {p.category} · {p.currency}
                <input
                  name="amount"
                  type="number"
                  step="0.01"
                  min="0"
                  required
                  defaultValue={p.amount}
                  disabled={!editable}
                />
              </label>
              {editable && (
                <button className={styles.btn}>Cập nhật dự toán</button>
              )}
            </form>
          ))}
          {editable && (
            <form onSubmit={submit("budget.save")}>
              <label className={styles.field}>
                Danh mục
                <input
                  required
                  name="title"
                  placeholder="Di chuyển, lưu trú, ăn uống…"
                />
              </label>
              {money}
              <button className={styles.btn}>Thêm dự toán</button>
            </form>
          )}
        </section>
        <section className={styles.card}>
          <h3>Chi thực tế · M07</h3>
          {actual.map((a) => (
            <article key={a.id} className={styles.listItem}>
              <strong>
                {a.title} · {a.amount} {a.currency}
              </strong>
              <p>{a.spent_on}</p>
              {a.sources.map((id) => (
                <div key={id}>
                  {data.targets.find((t) => t.id === id)?.title ??
                    "Liên kết nguồn"}
                  {editable &&
                    a.mine &&
                    data.targets.some((t) => t.id === id) && (
                      <button
                        className={styles.btn}
                        onClick={() => {
                          if (
                            window.confirm(
                              "Gỡ liên kết và giữ nguyên khoản chi?",
                            )
                          )
                            void save({
                              op: "expense.unlink",
                              expense: a.id,
                              source: id,
                              confirmed: true,
                            });
                        }}
                      >
                        Gỡ liên kết
                      </button>
                    )}
                </div>
              ))}
            </article>
          ))}
          {editable && (
            <>
              <form onSubmit={submit("expense.create")}>
                <label className={styles.field}>
                  Tên khoản chi riêng tư
                  <input name="title" required />
                </label>
                <label className={styles.field}>
                  Ngày chi
                  <input required type="date" name="date" />
                </label>
                {money}
                {source}
                <button className={styles.btn}>Ghi khoản đã tự trả</button>
              </form>
              {!!data.expenses.length && (
                <form onSubmit={submit("expense.link")}>
                  <label className={styles.field}>
                    Khoản chi đã có
                    <select name="expense">
                      {data.expenses.map((e) => (
                        <option key={e.id} value={e.id}>
                          {e.title} · {e.amount} {e.currency}
                        </option>
                      ))}
                    </select>
                  </label>
                  {source}
                  <button className={styles.btn}>Liên kết khoản chi</button>
                </form>
              )}
            </>
          )}
        </section>
      </div>
    </>
  );
}
