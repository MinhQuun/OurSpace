"use client";

import { useEffect, useState } from "react";
import Image from "next/image";
import styles from "./event-media.module.css";

type Attachment = {
  usageId: string;
  mediaId: string;
  variantId: string | null;
  title: string;
  mimeType: string;
  canUnlink: boolean;
};
type PickerMedia = { id: string; title: string; mimeType: string };

export default function EventMedia({ eventId, canManage, onChanged }: { eventId: string; canManage: boolean; onChanged?: () => void }) {
  const [attachments, setAttachments] = useState<Attachment[]>([]);
  const [photos, setPhotos] = useState<PickerMedia[]>([]);
  const [query, setQuery] = useState("");
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState("");

  async function refresh() {
    const response = await fetch(`/api/calendar/events/${eventId}/media`, { cache: "no-store" });
    if (!response.ok) throw new Error();
    const data = await response.json() as { attachments: Attachment[] };
    setAttachments(data.attachments);
  }

  useEffect(() => {
    let active = true;
    void fetch(`/api/calendar/events/${eventId}/media`, { cache: "no-store" })
      .then(async response => {
        if (!response.ok) throw new Error();
        const data = await response.json() as { attachments: Attachment[] };
        if (active) setAttachments(data.attachments);
      })
      .catch(() => { if (active) setStatus("Không tải được ảnh liên kết. Hãy thử lại."); });
    return () => { active = false; };
  }, [eventId]);

  async function loadPhotos() {
    setBusy(true);
    setStatus("");
    try {
      const params = new URLSearchParams();
      if (query.trim()) params.set("q", query.trim());
      const response = await fetch(`/api/media/picker?${params}`, { cache: "no-store" });
      if (!response.ok) throw new Error();
      const data = await response.json() as { media: PickerMedia[] };
      setPhotos(data.media.filter(item => /^image\//.test(item.mimeType)));
      if (!data.media.some(item => /^image\//.test(item.mimeType))) setStatus("Không có ảnh phù hợp.");
    } catch {
      setPhotos([]);
      setStatus("Chưa tải được thư viện ảnh. Hãy thử lại.");
    } finally {
      setBusy(false);
    }
  }

  async function attach(mediaId: string) {
    setBusy(true);
    setStatus("");
    try {
      const response = await fetch("/api/media/usage", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          action: "link",
          commandId: crypto.randomUUID(),
          mediaId,
          variantId: null,
          consumerModule: "M05",
          consumerResourceId: eventId,
          placementId: crypto.randomUUID(),
          usageType: "event",
          confirmed: true,
        }),
      });
      if (!response.ok) {
        setStatus(response.status === 403
          ? "Ảnh hoặc sự kiện không còn quyền liên kết. Hãy tải lại trước khi thử lại."
          : "Không thể liên kết ảnh. Hãy thử lại.");
        await refresh().catch(() => undefined);
        return;
      }
      onChanged?.();
      await refresh();
      setOpen(false);
      setStatus("Ảnh được liên kết. Mỗi người chỉ thấy ảnh họ có quyền đọc.");
    } catch {
      setStatus("Chưa xác nhận được liên kết. Hãy tải lại trước khi thử lại.");
    } finally {
      setBusy(false);
    }
  }

  async function unlink(usageId: string) {
    setBusy(true);
    setStatus("");
    try {
      const response = await fetch("/api/media/usage", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ action: "revoke", commandId: crypto.randomUUID(), usageId, confirmed: true }),
      });
      if (!response.ok) throw new Error();
      onChanged?.();
      await refresh();
      setStatus("Đã gỡ liên kết ảnh khỏi sự kiện.");
    } catch {
      setStatus("Không thể gỡ liên kết. Hãy tải lại để kiểm tra quyền và trạng thái.");
    } finally {
      setBusy(false);
    }
  }

  return <section className={styles.panel} aria-labelledby="event-media-title">
    <div className={styles.heading}>
      <h2 id="event-media-title">Ảnh liên kết</h2>
      {canManage && <button type="button" disabled={busy} aria-expanded={open} onClick={() => {
        const next = !open;
        setOpen(next);
        if (next) void loadPhotos();
      }}>{open ? "Đóng thư viện ảnh" : "Chọn ảnh từ thư viện"}</button>}
    </div>
    <p>Liên kết chỉ tham chiếu ảnh gốc. Việc này không cấp thêm quyền xem hoặc tải ảnh.</p>
    {attachments.length ? <ul className={styles.list}>
      {attachments.map(item => <li key={item.usageId}>
        <Image src={`/api/media/preview/${item.mediaId}`} alt="" width={48} height={48} unoptimized />
        <span>{item.title}</span>
        {item.canUnlink && <button type="button" disabled={busy} onClick={() => void unlink(item.usageId)}>Gỡ liên kết</button>}
      </li>)}
    </ul> : <p>Chưa có ảnh nào bạn được phép xem.</p>}
    {open && <div className={styles.picker}>
      <label htmlFor="event-media-query">Tìm ảnh</label>
      <div className={styles.tools}>
        <input id="event-media-query" type="search" value={query} disabled={busy} onChange={event => setQuery(event.target.value)}
          onKeyDown={event => { if (event.key === "Enter") { event.preventDefault(); void loadPhotos(); } }} />
        <button type="button" disabled={busy} onClick={() => void loadPhotos()}>Tìm</button>
      </div>
      {busy && <p role="status">Đang xử lý…</p>}
      <ul className={styles.choices}>
        {photos.map(item => <li key={item.id}>
          <span>{item.title}</span>
          <button type="button" disabled={busy} onClick={() => void attach(item.id)}>Liên kết ảnh</button>
        </li>)}
      </ul>
    </div>}
    {status && <p role="status">{status}</p>}
  </section>;
}
