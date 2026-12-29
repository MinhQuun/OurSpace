"use client";

import { useEffect, useRef, useState, type FormEvent } from "react";
import { anniversaryCounter, anniversaryOccurrence, anniversaryYears } from "./anniversary-date";
import styles from "./anniversary-panel.module.css";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

type Anniversary = {
  id: string;
  version: string | number;
  name: string;
  anniversary_type: string;
  original_date: string;
  reference_timezone: string;
  yearly: boolean;
  feb_29_policy: "feb_28" | "mar_1";
  counter_mode: "elapsed" | "ordinal";
  local_today: string;
  reminder_days: number[];
  reminder_revision: string;
};

const emptyForm = {
  name: "",
  type: "relationship",
  originalDate: "",
  referenceTimezone: "UTC",
  yearly: true,
  feb29Policy: "feb_28" as const,
  counterMode: "elapsed" as const,
};

export default function AnniversaryPanel({ showCounter = true }: { showCounter?: boolean }) {
  const [anniversaries, setAnniversaries] = useState<Anniversary[]>([]);
  const [capsules, setCapsules] = useState<{ id: string; anniversary_id: string | null }[]>([]);
  const [loaded, setLoaded] = useState(false);
  const [open, setOpen] = useState(false);
  const [form, setForm] = useState(emptyForm);
  const pending = useRef<{ draft: string; commandId: string } | null>(null);
  const [error, setError] = useState("");
  const [saving, setSaving] = useState(false);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [editingVersion, setEditingVersion] = useState(0);
  const [editingDate, setEditingDate] = useState("");

  async function load() {
    try {
      const response = await fetch("/api/calendar/anniversaries", { cache: "no-store" });
      const data = (await response.json()) as { anniversaries?: Anniversary[] };
      if (!response.ok) {
        throw new Error(response.status === 401
          ? "Đăng nhập để xem ngày kỷ niệm."
          : response.status === 403
            ? "Tài khoản này không có quyền xem ngày kỷ niệm."
            : "Không thể tải ngày kỷ niệm. Hãy thử lại.");
      }
      if (!Array.isArray(data.anniversaries)) throw new Error("invalid response");
      setAnniversaries(data.anniversaries);
      setCapsules([]);
      const links = await fetch("/api/special-moments/capsules", { cache: "no-store" })
        .then((response) => response.ok ? response.json() : null)
        .catch(() => null);
      if (Array.isArray(links?.capsules)) setCapsules(links.capsules);
      setError("");
    } catch (cause) {
      setCapsules([]);
      setAnniversaries([]);
      setEditingId(null);
      setEditingDate("");
      setError(cause instanceof Error ? cause.message : "Không thể tải ngày kỷ niệm. Hãy thử lại.");
    } finally {
      setLoaded(true);
    }
  }

  useEffect(() => {
    const timer = window.setTimeout(() => void load(), 0);
    return () => window.clearTimeout(timer);
  }, []);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (saving) return;
    const draft = JSON.stringify(form);
    if (pending.current?.draft !== draft) {
      pending.current = { draft, commandId: crypto.randomUUID() };
    }
    setSaving(true);
    setError("");
    try {
      const response = await fetch("/api/calendar/anniversaries", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ commandId: pending.current.commandId, ...form }),
      });
      if (!response.ok) {
        const message = response.status === 401
          ? "Đăng nhập để lưu ngày kỷ niệm."
          : response.status === 403
            ? "Tài khoản này không có quyền tạo ngày kỷ niệm."
            : "Không thể lưu ngày kỷ niệm. Hãy kiểm tra thông tin.";
        throw new Error(message);
      }
      pending.current = null;
      setForm(emptyForm);
      setOpen(false);
      await load();
    } catch (cause) {
      setError(cause instanceof Error && !(cause instanceof TypeError) ? cause.message : "Chưa nhận được phản hồi. Hãy lưu lại.");
    } finally {
      setSaving(false);
    }
  }

  async function saveReminders(event: FormEvent<HTMLFormElement>, item: Anniversary) {
    event.preventDefault();
    const days = new FormData(event.currentTarget).getAll("days").map(Number);
    setSaving(true);
    setError("");
    try {
      const response = await fetch(`/api/calendar/anniversaries/${item.id}/reminders`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          commandId: crypto.randomUUID(),
          revision: Number(item.reminder_revision),
          days,
        }),
      });
      if (!response.ok) {
        if (response.status === 403 || response.status === 409) await load();
        throw new Error(response.status === 409
          ? "Lời nhắc vừa thay đổi trên thiết bị khác. Hãy kiểm tra lại."
          : "Không thể lưu lời nhắc. Hãy kiểm tra quyền truy cập.");
      }
      await load();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Không thể lưu lời nhắc.");
    } finally {
      setSaving(false);
    }
  }

  async function saveOriginalDate(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!editingId) return;
    setSaving(true);
    setError("");
    try {
      const response = await fetch(`/api/calendar/anniversaries/${editingId}`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          commandId: crypto.randomUUID(),
          expectedVersion: editingVersion,
          originalDate: editingDate,
        }),
      });
      if (!response.ok) {
        const message = response.status === 401
          ? "Đăng nhập để sửa ngày kỷ niệm."
          : response.status === 403
            ? "Tài khoản này không có quyền sửa ngày nguồn."
            : response.status === 409
              ? "Ngày kỷ niệm vừa được cập nhật ở nơi khác. Hãy tải lại danh sách."
              : "Không thể sửa ngày nguồn. Hãy kiểm tra ngày đã chọn.";
        throw new Error(message);
      }
      setEditingId(null);
      await load();
    } catch (cause) {
      setError(cause instanceof Error && cause.message !== "load" ? cause.message : "Không thể tải ngày kỷ niệm. Hãy thử lại.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <section className={styles.panel} aria-labelledby="anniversary-title">
      <div className={styles.heading}>
        <div>
          <p className={styles.kicker}>NGÀY QUAN TRỌNG</p>
          <h2 id="anniversary-title">Kỷ niệm của chúng mình</h2>
          <p className={styles.description}>Ngày nguồn được lưu riêng tư theo tài khoản và không thay đổi khi hiển thị lần lặp hằng năm.</p>
        </div>
        <button className={styles.action} type="button" aria-expanded={open} aria-controls="anniversary-form" onClick={() => setOpen((value) => !value)}>
          {open ? "Đóng biểu mẫu" : "Thêm ngày kỷ niệm"}
        </button>
      </div>
      {error && <div className={styles.error} role="alert"><span>{error}</span><button type="button" onClick={() => void load()}>Tải lại ngày kỷ niệm</button></div>}
      {open && <form id="anniversary-form" className={styles.form} onSubmit={submit}>
        <label>Tên kỷ niệm<input required maxLength={120} value={form.name} onChange={(event) => setForm({ ...form, name: event.target.value })} placeholder="Ngày chúng mình gặp nhau" /></label>
        <label>Loại kỷ niệm<input required maxLength={60} value={form.type} onChange={(event) => setForm({ ...form, type: event.target.value })} /></label>
        <label>Ngày nguồn<input required type="date" value={form.originalDate} onChange={(event) => setForm({ ...form, originalDate: event.target.value })} /></label>
        <label>Múi giờ tham chiếu<input required value={form.referenceTimezone} onChange={(event) => setForm({ ...form, referenceTimezone: event.target.value })} placeholder="Asia/Ho_Chi_Minh" /></label>
        <label className={styles.check}><input type="checkbox" checked={form.yearly} onChange={(event) => setForm({ ...form, yearly: event.target.checked })} /> Lặp lại hằng năm</label>
        <label>Ngày thay thế khi năm không nhuận<select value={form.feb29Policy} onChange={(event) => setForm({ ...form, feb29Policy: event.target.value as typeof form.feb29Policy })}><option value="feb_28">28 tháng 2</option><option value="mar_1">1 tháng 3</option></select></label>
        <label>Cách đếm ngày<select value={form.counterMode} onChange={(event) => setForm({ ...form, counterMode: event.target.value as typeof form.counterMode })}><option value="elapsed">Số ngày đã trôi qua</option><option value="ordinal">Ngày thứ N (tính ngày đầu là 1)</option></select></label>
        <div className={styles.formActions}><button className={styles.action} disabled={saving}>{saving ? "Đang lưu…" : "Lưu ngày kỷ niệm"}</button></div>
      </form>}
      {!loaded ? <p className={styles.empty} role="status">Đang tải ngày kỷ niệm…</p> : anniversaries.length === 0 ? <p className={styles.empty}>Chưa có ngày kỷ niệm được lưu.</p> : <ul className={styles.list} aria-live="polite">{anniversaries.map((item) => {
        const occurrence = anniversaryOccurrence(item);
        const counter = anniversaryCounter(item, item.counter_mode);
        const years = anniversaryYears(item);
        return <li key={item.id}>
          <div>
            <strong>{item.name}</strong>
            {capsules.filter((capsule) => capsule.anniversary_id === item.id).map((capsule, index) => (
              <a key={capsule.id} className={styles.editButton}
                href={`/special-moments/capsules/${capsule.id}`}>
                Hộp thời gian {index + 1} đã đến hẹn
              </a>
            ))}
            <span>{item.anniversary_type} · Ngày nguồn {item.original_date} · {item.reference_timezone}</span>
            <details>
              <summary className={styles.editButton}>
                Nhắc riêng cho tôi · {item.reminder_days.length || "Tắt"}
              </summary>
              <form key={item.reminder_revision} onSubmit={(event) => saveReminders(event, item)}>
                <fieldset disabled={saving} className="my-2 flex flex-wrap gap-3">
                  <legend className="mb-2">Thông báo theo giờ {item.reference_timezone}</legend>
                  {[0, 1, 7].map((days) => (
                    <label key={days} className="flex min-h-11 items-center gap-2">
                      <input type="checkbox" name="days" value={days}
                        defaultChecked={item.reminder_days.includes(days)} />
                      {days === 0 ? "Đúng ngày" : `Trước ${days} ngày`}
                    </label>
                  ))}
                </fieldset>
                <button disabled={saving} className={styles.action}>Lưu lời nhắc riêng</button>
              </form>
            </details>
            <button className={styles.editButton} type="button" aria-expanded={editingId === item.id} onClick={() => {
              setEditingId((current) => current === item.id ? null : item.id);
              setEditingDate(item.original_date);
              setEditingVersion(Number(item.version));
            }}>Sửa ngày nguồn {item.name}</button>
          </div>
          {showCounter && <div className={styles.count}>
            <strong>{counter ? counter.future ? `Còn ${counter.days} ngày đến ngày nguồn` : `${counter.days} ngày` : "Không đọc được bộ đếm"}</strong>
            {item.yearly && occurrence && <span>Lần tiếp theo: {occurrence}</span>}
            {years !== null && <span>{years} năm kỷ niệm đã qua</span>}
            {!item.yearly && <span>Không lặp hằng năm</span>}
          </div>}
          {editingId === item.id && <form className={styles.editForm} onSubmit={saveOriginalDate}>
            <label htmlFor={`anniversary-date-${item.id}`}>Ngày nguồn mới</label>
            <input id={`anniversary-date-${item.id}`} required type="date" value={editingDate} onChange={(event) => setEditingDate(event.target.value)} />
            <p>Ngày mới sẽ tính lại bộ đếm và các lần lặp. Hãy kiểm tra lịch nhắc sau khi lưu nếu bạn đã thiết lập nhắc ngày này.</p>
            <button className={styles.action} disabled={saving}>{saving ? "Đang lưu…" : "Lưu ngày nguồn"}</button>
          </form>}
          <InteractionPanel
            key={`m09-anniversary-${item.id}`}
            sourceModule="M05"
            targetType="anniversary"
            targetId={item.id}
            defaultExpanded={false}
          />
        </li>;
      })}</ul>}
    </section>
  );
}
