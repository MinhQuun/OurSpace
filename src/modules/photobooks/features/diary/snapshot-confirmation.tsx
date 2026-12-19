"use client";

import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import styles from "./diary-timeline.module.css";

type SnapshotPreview = {
  entryVersion: number;
  title: string;
  bookTitle: string;
  text: string;
  confirmation: string;
  accessMode: "private" | "inherited";
  readers: { self: boolean; owner: boolean; name: string }[];
  media: { id: string; title: string; mediaId: string; variantId: string | null }[];
};

type Props = {
  entryId: string;
  entryVersion: number;
  bookId: string;
  pageId: string | null;
  mediaUsageIds: string[];
  busy: boolean;
  setBusy: (value: boolean) => void;
  onComplete: (pageId: string) => void;
};

export default function SnapshotConfirmation({
  entryId, entryVersion, bookId, pageId, mediaUsageIds, busy, setBusy, onComplete,
}: Props) {
  const [preview, setPreview] = useState<SnapshotPreview | null>(null);
  const [confirmed, setConfirmed] = useState(false);
  const [message, setMessage] = useState("");
  const [attempt, setAttempt] = useState(0);
  const command = useRef("");
  const path = `/api/diary/${encodeURIComponent(entryId)}/snapshot`;
  const payload = JSON.stringify({ bookId, pageId, mediaUsageIds });

  useEffect(() => {
    const controller = new AbortController();
    void (async () => {
      try {
        const res = await fetch(`${path}/preview`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: payload,
          signal: controller.signal,
          cache: "no-store",
        });
        if (!res.ok) {
          if (!controller.signal.aborted)
            setMessage(res.status === 403
              ? "Kiểm tra quyền sửa trang và quyền xem ảnh của từng người đọc."
              : "Chưa tải được bản xem trước.");
          return;
        }
        const data: SnapshotPreview = await res.json();
        if (controller.signal.aborted) return;
        if (data.entryVersion !== entryVersion || !data.confirmation || !data.readers.length) {
          setMessage("Nhật ký đã thay đổi. Hãy tải lại bài trước khi chèn.");
          return;
        }
        setPreview(data);
      } catch {
        if (!controller.signal.aborted) setMessage("Không thể kết nối để xem trước.");
      }
    })();
    return () => controller.abort();
  }, [attempt, entryVersion, path, payload]);

  async function insert() {
    if (!preview || !confirmed || busy) return;
    command.current ||= crypto.randomUUID();
    setBusy(true);
    setMessage("");
    try {
      const response = await fetch(path, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          bookId, pageId, mediaUsageIds,
          commandId: command.current,
          confirmation: preview.confirmation,
          confirmedSharedSnapshot: true,
        }),
      });
      if (response.status === 403 || response.status === 409) {
        setConfirmed(false);
        setPreview(null);
        command.current = "";
        setMessage("Nội dung hoặc quyền truy cập đã thay đổi. Hãy kiểm tra lại người đọc trước khi xác nhận.");
        return;
      }
      if (response.status !== 201) throw new Error();
      const result = await response.json();
      if (!result.pageId || !result.snapshotId) throw new Error();
      onComplete(result.pageId);
    } catch {
      setMessage("Chưa xác nhận được kết quả. Bấm xác nhận lại để kiểm tra cùng yêu cầu.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section aria-label="Xem trước bản sao" className={styles.field}>
      {!preview && !message && <p role="status">Đang kiểm tra người đọc và nội dung…</p>}
      {message && <p role="alert">{message}</p>}
      {!preview && message && (
        <button type="button" onClick={() => { setMessage(""); setAttempt((n) => n + 1); }}>
          Xem trước lại
        </button>
      )}
      {preview && (
        <>
          <h3>{preview.bookTitle} · {pageId ? preview.title : "Tạo trang mới"}</h3>
          <p>{preview.accessMode === "private" ? "Quyền riêng của trang" : "Theo quyền của sách"}</p>
          <p><strong>Người có thể xem bản sao</strong></p>
          <ul>
            {preview.readers.map((reader) => (
              <li key={reader.self ? "self" : "partner"}>
                {reader.self ? "Bạn" : reader.name}{reader.owner ? " · Chủ sách" : ""}
              </li>
            ))}
          </ul>
          <p style={{ whiteSpace: "pre-wrap", overflowWrap: "anywhere" }}>{preview.text}</p>
          {preview.media.map((media) => (
            <figure key={media.id}>
              <Image unoptimized width={112} height={112} style={{ objectFit: "contain" }}
                src={media.variantId
                  ? `/api/media/variants/${encodeURIComponent(media.variantId)}`
                  : `/api/media/preview/${encodeURIComponent(media.mediaId)}`}
                alt={media.title || "Ảnh đã chọn"} />
              <figcaption>{media.title}</figcaption>
            </figure>
          ))}
          <label>
            <input type="checkbox" checked={confirmed} disabled={busy}
              onChange={(event) => setConfirmed(event.target.checked)} />{" "}
            Tôi xác nhận chỉ bản sao đã chọn được chèn cho những người đọc trên.
            Quyền xem nhật ký gốc không thay đổi.
          </label>
        </>
      )}
      <button type="button" disabled={busy || !preview || !confirmed} onClick={() => void insert()}>
        {busy ? "Đang chèn bản sao…" : "Xác nhận chèn bản sao"}
      </button>
    </section>
  );
}
