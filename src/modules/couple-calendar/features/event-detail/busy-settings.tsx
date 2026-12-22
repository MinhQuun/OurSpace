"use client";

import { useEffect, useState } from "react";
import styles from "./event-detail.module.css";

export default function BusySettings({ eventId, date }: { eventId: string; date: string }) {
  const url = `/api/calendar/events/${eventId}/busy?date=${encodeURIComponent(date)}`;
  const [enabled, setEnabled] = useState<boolean | null>(null);
  const [pending, setPending] = useState(false);
  const [message, setMessage] = useState("");

  useEffect(() => {
    const controller = new AbortController();
    fetch(url, { cache: "no-store", signal: controller.signal })
      .then(async (response) => {
        if (!response.ok) throw new Error();
        const result = await response.json();
        if (!controller.signal.aborted) setEnabled(result.enabled);
      })
      .catch(() => {
        if (!controller.signal.aborted) setMessage("Chưa đọc được cài đặt chia sẻ thời gian bận.");
      });
    return () => controller.abort();
  }, [url]);

  async function toggle() {
    if (pending || enabled === null) return;
    setPending(true);
    setMessage("");
    try {
      const response = await fetch(url, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ commandId: crypto.randomUUID(), enabled: !enabled }),
      });
      if (!response.ok) throw new Error();
      const result = await response.json();
      setEnabled(result.enabled);
      setMessage(result.enabled ? "Đã chia sẻ khoảng bận." : "Đã ngừng chia sẻ khoảng bận.");
    } catch {
      setMessage("Chưa xác nhận thay đổi. Kiểm tra kết nối và không gian chung rồi tải lại.");
    } finally {
      setPending(false);
    }
  }

  return (
    <section className={styles.attendance}>
      <h2>Chia sẻ thời gian bận</h2>
      <p>Khi kiểm tra lịch trùng, người ấy chỉ thấy khoảng bận của lần này nếu chưa có quyền xem sự kiện. Khi sự kiện hoặc chuỗi lặp thay đổi, hãy kiểm tra lại quyền chia sẻ.</p>
      <div className={styles.responseOptions}>
        <button type="button" disabled={pending || enabled === null} aria-pressed={enabled ?? false}
          onClick={() => void toggle()}>
          {enabled === null ? "Đang kiểm tra" : enabled ? "Ngừng chia sẻ khoảng bận" : "Chia sẻ khoảng bận"}
        </button>
      </div>
      {message && <p role="status">{message}</p>}
    </section>
  );
}
