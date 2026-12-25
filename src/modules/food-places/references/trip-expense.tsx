"use client";

import { useEffect, useRef, useState } from "react";
import { request } from "../client";

type Trip = { id: string; title: string };
type Expense = { id: string; title: string; amount: string; currency: string };
type Total = { amount: string; currency: string };

export function TripExpenseLinks({
  target,
  kind,
  canEdit,
  date,
}: {
  target: string;
  kind: "place" | "visit";
  canEdit: boolean;
  date?: string;
}) {
  const [trips, setTrips] = useState<Trip[] | null>(null);
  const [expenses, setExpenses] = useState<Expense[]>([]);
  const [totals, setTotals] = useState<Total[]>([]);
  const [notice, setNotice] = useState("");
  const [options, setOptions] = useState<Expense[] | null>(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const retry = useRef<{ key: string; id: string } | null>(null);
  useEffect(() => {
    let active = true;
    if (kind === "visit") {
      void request<{ expenses: Expense[]; totals: Total[] }>({
        view: "expenses",
        target,
      })
        .then((r) => {
          if (active) {
            setExpenses(r.expenses);
            setTotals(r.totals);
          }
        })
        .catch(() => {
          if (active) setError("Chưa thể tải chi phí được phép xem.");
        });
    }
    return () => {
      active = false;
    };
  }, [target, kind]);

  async function change(fields: Record<string, unknown>) {
    if (busy || !confirm("Xác nhận thao tác với dữ liệu liên kết?")) return;
    const body = { ...fields, target, confirmed: true };
    const key = JSON.stringify(body);
    if (retry.current?.key !== key)
      retry.current = { key, id: crypto.randomUUID() };
    setBusy(true);
    setError("");
    setNotice("");
    try {
      await request({}, { ...body, commandId: retry.current.id });
      retry.current = null;
      if (kind === "visit") {
        const result = await request<{ expenses: Expense[]; totals: Total[] }>({
          view: "expenses",
          target,
        });
        setExpenses(result.expenses);
        setTotals(result.totals);
        setOptions(null);
      } else {
        setTrips(null);
      }
      setNotice("Đã lưu liên kết.");
    } catch (e) {
      setError(e instanceof Error ? e.message : "Chưa thể lưu liên kết.");
    } finally {
      setBusy(false);
    }
  }
  async function loadOptions() {
    setError("");
    try {
      if (kind === "place") {
        const r = await request<{ trips: Trip[] }>({
          view: "trip_options",
          target,
        });
        setTrips(r.trips);
      } else {
        const r = await request<{ options: Expense[] }>({
          view: "expense_options",
          target,
        });
        setOptions(r.options);
      }
    } catch {
      setError("Chưa thể tải dữ liệu liên kết.");
    }
  }
  return (
    <section aria-label={kind === "place" ? "Chuyến đi" : "Chi phí lần ghé"}>
      <h3>{kind === "place" ? "Chuyến đi" : "Chi phí lần ghé"}</h3>
      {error && <p role="alert">{error}</p>}
      {notice && <p role="status">{notice}</p>}
      {kind === "visit" &&
        totals.map((t) => (
          <p key={t.currency}>
            Tổng được phép xem · {t.amount} {t.currency}
          </p>
        ))}
      {kind === "visit" && (
        <ul>
          {expenses.map((e) => (
            <li key={e.id}>
              {e.title} · {e.amount} {e.currency}
              {canEdit && (
                <button
                  disabled={busy}
                  onClick={() =>
                    void change({ op: "expense.unlink", expense: e.id })
                  }
                >
                  Gỡ chi phí
                </button>
              )}
            </li>
          ))}
        </ul>
      )}
      {canEdit && (
        <>
          <button disabled={busy} onClick={() => void loadOptions()}>
            {kind === "place" ? "Chọn chuyến đi" : "Chọn chi phí có sẵn"}
          </button>
          {trips?.length === 0 && <p>Chưa có chuyến đi được phép chỉnh sửa.</p>}
          {trips?.map((t) => (
            <button
              key={t.id}
              disabled={busy}
              onClick={() => void change({ op: "trip.add", trip: t.id })}
            >
              {t.title}
            </button>
          ))}
          {options?.length === 0 && <p>Chưa có chi phí phù hợp.</p>}
          {options?.map((e) => (
            <button
              key={e.id}
              disabled={busy}
              onClick={() => void change({ op: "expense.link", expense: e.id })}
            >
              {e.title} · {e.amount} {e.currency}
            </button>
          ))}
          {kind === "visit" && (
            <form
              onSubmit={(event) => {
                event.preventDefault();
                const f = new FormData(event.currentTarget);
                void change({
                  op: "expense.create",
                  title: f.get("title"),
                  amount: f.get("amount"),
                  currency: f.get("currency"),
                  date: f.get("date"),
                  notes: f.get("notes"),
                  payer: "self",
                });
              }}
            >
              <p>Chi phí cá nhân, do bạn thanh toán.</p>
              <label>
                Tên chi phí <input name="title" required maxLength={200} />
              </label>
              <label>
                Số tiền{" "}
                <input
                  name="amount"
                  type="number"
                  min="0.01"
                  step="0.01"
                  required
                />
              </label>
              <label>
                Tiền tệ{" "}
                <input
                  name="currency"
                  defaultValue="VND"
                  pattern="[A-Z]{3}"
                  required
                  maxLength={3}
                />
              </label>
              <label>
                Ngày chi{" "}
                <input name="date" type="date" defaultValue={date} required />
              </label>
              <label>
                Ghi chú chi phí <textarea name="notes" maxLength={4000} />
              </label>
              <button disabled={busy}>Xác nhận chi phí cá nhân</button>
            </form>
          )}
        </>
      )}
    </section>
  );
}
