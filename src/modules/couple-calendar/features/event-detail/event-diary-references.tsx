"use client";

import { useEffect, useState } from "react";
import styles from "./event-diary-references.module.css";

type DiaryLink = {
  linkId: string;
  entryId: string;
  title: string | null;
  eventDate: string;
  sourceVersion: number;
  linkVersion: number;
  canUnlink: boolean;
};
type DiaryChoice = { id: string; title: string | null; eventDate: string; version: number };
type Projection = { links: DiaryLink[]; entries: DiaryChoice[] };

export default function EventDiaryReferences({
  eventId,
  eventVersion,
  canManage,
  onChanged,
}: {
  eventId: string;
  eventVersion: number;
  canManage: boolean;
  onChanged?: () => void;
}) {
  const [projection, setProjection] = useState<Projection>({ links: [], entries: [] });
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState("");

  async function refresh() {
    const response = await fetch(`/api/calendar/events/${eventId}/diary-references`, { cache: "no-store" });
    if (!response.ok) throw new Error();
    setProjection(await response.json() as Projection);
  }

  useEffect(() => {
    let active = true;
    void fetch(`/api/calendar/events/${eventId}/diary-references`, { cache: "no-store" })
      .then(async response => {
        if (!response.ok) throw new Error();
        if (active) setProjection(await response.json() as Projection);
      })
      .catch(() => { if (active) setStatus("Chưa tải được các liên kết Nhật ký."); });
    return () => { active = false; };
  }, [eventId]);

  async function link(entry: DiaryChoice) {
    setBusy(true);
    setStatus("");
    try {
      const response = await fetch(`/api/calendar/events/${eventId}/sources`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          commandId: crypto.randomUUID(),
          sourceResourceId: entry.id,
          purpose: "calendar",
          scope: "event",
          eventVersion,
          sourceVersion: entry.version,
        }),
      });
      if (!response.ok) throw new Error();
      onChanged?.();
      await refresh();
      setStatus("Đã liên kết tham chiếu Nhật ký. Người xem chỉ thấy mục họ được phép đọc.");
    } catch {
      await refresh().catch(() => undefined);
      setStatus("Không thể liên kết mục này. Hãy tải lại để kiểm tra quyền và phiên bản.");
    } finally {
      setBusy(false);
    }
  }

  async function unlink(item: DiaryLink) {
    setBusy(true);
    setStatus("");
    try {
      const response = await fetch(`/api/calendar/events/${eventId}/sources/${item.linkId}`, {
        method: "DELETE",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ commandId: crypto.randomUUID(), expectedVersion: item.linkVersion }),
      });
      if (!response.ok) throw new Error();
      onChanged?.();
      await refresh();
      setStatus("Đã gỡ tham chiếu khỏi sự kiện. Nhật ký gốc được giữ nguyên.");
    } catch {
      await refresh().catch(() => undefined);
      setStatus("Không thể gỡ tham chiếu. Hãy tải lại để kiểm tra quyền và trạng thái.");
    } finally {
      setBusy(false);
    }
  }

  return <section className={styles.panel} aria-labelledby="event-diary-title">
    <div className={styles.heading}>
      <h2 id="event-diary-title">Nhật ký liên kết</h2>
    </div>
    <p>Đây là tham chiếu đến Nhật ký. Quyền đọc và khả năng hiển thị luôn theo Nhật ký gốc.</p>
    {projection.links.length ? <ul className={styles.list}>
      {projection.links.map(item => <li key={item.linkId}>
        <span>{item.title || "Nhật ký không có tiêu đề"} · {item.eventDate}</span>
        {item.canUnlink && <button type="button" disabled={busy} onClick={() => void unlink(item)}>Gỡ liên kết</button>}
      </li>)}
    </ul> : <p>Không có mục Nhật ký khả dụng để hiển thị.</p>}
    {canManage && projection.entries.length > 0 && <div className={styles.picker}>
      <label htmlFor="event-diary-choice">Liên kết mục Nhật ký</label>
      <select id="event-diary-choice" value="" disabled={busy} onChange={event => {
        const entry = projection.entries.find(item => item.id === event.target.value);
        if (entry) void link(entry);
      }}>
        <option value="">Chọn mục bạn có quyền quản lý</option>
        {projection.entries.map(item => <option key={item.id} value={item.id}>
          {item.title || "Nhật ký không có tiêu đề"} · {item.eventDate}
        </option>)}
      </select>
    </div>}
    {status && <p role="status">{status}</p>}
  </section>;
}
