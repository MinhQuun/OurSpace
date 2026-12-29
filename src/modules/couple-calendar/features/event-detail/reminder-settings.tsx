"use client";

import { usePreferences } from "@/modules/account-platform/features/preference-runtime";
import Link from "next/link";
import { useRef, useState } from "react";
import styles from "./event-detail.module.css";

const presets = new Map([[0, "Đúng giờ"], [10, "Trước 10 phút"], [60, "Trước 1 giờ"],
  [1440, "Trước 1 ngày"], [10080, "Trước 7 ngày"]]);
const states: Record<string, string> = {
  scheduled: "Đã lên lịch", deferred: "Đang hoãn", processed: "Đã xử lý",
  skipped: "Đã bỏ qua", cancelled: "Đã tắt",
};
type Reminder = { offset_minutes: number; enabled: boolean; state: string; due_at: string };

export default function ReminderSettings({eventId, date, allDay, defaultOffsets = [], onChanged}: {
  onChanged?: () => void;
  eventId: string; date: string; allDay: boolean; defaultOffsets?: number[];
}) {
  const { formatDateTime, preferences } = usePreferences();
  const url = `/api/calendar/events/${eventId}/reminders?date=${encodeURIComponent(date)}`;
  const [items, setItems] = useState<Reminder[] | null>(null);
  const [customOffsets, setCustomOffsets] = useState<number[] | null>(null);
  const offsets = customOffsets ?? defaultOffsets;
  const [custom, setCustom] = useState("");
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const retry = useRef({payload: "", commandId: ""});

  async function request(save: boolean) {
    if (busy) return;
    setBusy(true);
    setMessage("");
    const config = { offsets, enabled: offsets.length > 0 };
    const payload = JSON.stringify(config);
    if (retry.current.payload !== payload)
      retry.current = { payload, commandId: crypto.randomUUID() };
    try {
      const response = await fetch(url, save ? {
        method: "POST", headers: {"Content-Type": "application/json"},
        body: JSON.stringify({...config, commandId: retry.current.commandId}),
      } : {cache: "no-store"});
      if (!response.ok) {
        if (response.status === 403 || response.status === 401) {
          setItems(null);
          setCustomOffsets([]);
        }
        setMessage(response.status === 400 ? "Kiểm tra mốc nhắc và thời gian sự kiện." :
          "Không thể cập nhật lời nhắc. Hãy kiểm tra quyền và thử lại.");
        return;
      }
      const data: {reminders: Reminder[]} = await response.json();
      setItems(data.reminders);
      const configured = data.reminders.filter((r) => r.enabled).map((r) => r.offset_minutes);
      setCustomOffsets(data.reminders.length ? configured : null);
      retry.current.payload = "";
      if (save) onChanged?.();
      if (save) setMessage(config.enabled ? "Đã lưu lời nhắc của bạn." : "Đã tắt lời nhắc.");
    } catch {
      setMessage("Mất kết nối. Hãy thử lại.");
    } finally {
      setBusy(false);
    }
  }

  function toggle(n: number) {
    setMessage("");
    setCustomOffsets((values) => {
      const current = values ?? defaultOffsets;
      return current.includes(n) ? current.filter((x) => x !== n) : [...current, n];
    });
  }
  return (
    <section className={styles.attendance} aria-label="Lời nhắc cá nhân">
      <div className={styles.responseOptions}>
        <button type="button" disabled={busy} onClick={() => void request(false)}>
          {items ? "Tải lại lời nhắc" : "Nhắc tôi"}
        </button>
      </div>
      {items && <fieldset disabled={busy} className={styles.responseForm} style={{minWidth: 0}}>
        <legend>Lời nhắc của tôi · {date}</legend>
        <p>Chọn tối đa 8 mốc. Bỏ chọn tất cả để tắt. {allDay && "Ngày bắt đầu lúc 00 giờ theo múi giờ tài khoản."}</p>
        <div className={styles.responseOptions}>
          {[...new Set([...presets.keys(), ...offsets])].map((n) => (
            <button type="button" key={n} aria-pressed={offsets.includes(n)}
              disabled={!offsets.includes(n) && offsets.length >= 8} onClick={() => toggle(n)}>
              {presets.get(n) ?? `Trước ${n} phút`}
            </button>
          ))}
        </div>
        <label className="field">Số phút trước sự kiện
          <input type="number" min="1" max="525600" value={custom}
            onChange={(ev) => setCustom(ev.target.value)} />
        </label>
        <div className={styles.responseOptions}>
          <button type="button" onClick={() => { toggle(Number(custom)); setCustom(""); }}
            disabled={!Number.isInteger(Number(custom)) || Number(custom)<1 || Number(custom)>525600 ||
              offsets.includes(Number(custom)) || offsets.length>=8}>Thêm mốc</button>
          <button type="button" onClick={() => void request(true)}>Lưu lời nhắc</button>
        </div>
        {items.filter((r) => r.enabled).map((r) => <p key={r.offset_minutes}>
          {states[r.state]} · {formatDateTime(r.due_at)} · {preferences.timezone}
        </p>)}
        <Link href="/account/notifications">Cài đặt thông báo và giờ yên tĩnh</Link>
      </fieldset>}
      {message && <p role="status">{message}</p>}
    </section>
  );
}
