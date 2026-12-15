"use client";

import { useEffect, useState } from "react";
import type { PhotobookPage } from "@/modules/photobooks/service.server";
import PhotobookReaderCanvas from "../reader/page-canvas";
import styles from "./orientation-manager.module.css";

type Orientation = "portrait" | "landscape";
type Recovery = {
  id: string;
  previous_orientation: Orientation;
  applied_orientation: Orientation;
  created_at: string;
};

function label(value: Orientation) {
  return value === "portrait" ? "Dọc" : "Ngang";
}

export default function PhotobookOrientationManager({
  bookId,
  orientation,
  version,
  pages,
  onRefresh,
}: {
  bookId: string;
  orientation: Orientation;
  version: string;
  pages: PhotobookPage[];
  onRefresh: () => Promise<void>;
}) {
  const [previewOpen, setPreviewOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [recoveries, setRecoveries] = useState<Recovery[]>([]);
  const [recoveryError, setRecoveryError] = useState(false);
  const target = orientation === "portrait" ? "landscape" : "portrait";
  const firstPage = pages[0];

  useEffect(() => {
    let active = true;
    void fetch(`/api/photobooks/${encodeURIComponent(bookId)}/orientation`, {
      credentials: "same-origin",
      cache: "no-store",
    })
      .then(async (response) => {
        if (!response.ok) throw new Error("orientation history unavailable");
        return (await response.json()) as { recoveries: Recovery[] };
      })
      .then((value) => {
        if (active) {
          setRecoveries(value.recoveries);
          setRecoveryError(false);
        }
      })
      .catch(() => {
        if (active) setRecoveryError(true);
      });
    return () => {
      active = false;
    };
  }, [bookId, version]);

  async function changeOrientation() {
    setBusy(true);
    setMessage("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/orientation`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: crypto.randomUUID(),
            expectedVersion: version,
            orientation: target,
            confirmed: true,
          }),
        },
      );
      if (!response.ok) throw new Error("orientation change failed");
      setPreviewOpen(false);
      setMessage(`Đã đổi sách sang khổ ${label(target)}.`);
      await onRefresh();
    } catch {
      setMessage("Không thể đổi khổ sách. Hãy tải lại Book rồi thử lại.");
    } finally {
      setBusy(false);
    }
  }

  async function restoreOrientation(recovery: Recovery) {
    setBusy(true);
    setMessage("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/orientation`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: crypto.randomUUID(),
            expectedVersion: version,
            recoveryId: recovery.id,
            confirmed: true,
          }),
        },
      );
      if (!response.ok) throw new Error("orientation restore failed");
      setMessage(`Đã khôi phục sách về khổ ${label(recovery.previous_orientation)}.`);
      await onRefresh();
    } catch {
      setMessage("Không thể khôi phục khổ sách. Hãy tải lại Book rồi thử lại.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className={styles.panel} aria-label="Thiết kế khổ sách">
      <h2>Khổ sách</h2>
      <p>Đang dùng khổ {label(orientation)}.</p>
      <button
        type="button"
        onClick={() => {
          setMessage("");
          setPreviewOpen(true);
        }}
        disabled={busy}
      >
        Xem trước đổi khổ
      </button>
      {recoveries.length > 0 && (
        <ul className={styles.recoveries} aria-label="Các lần đổi khổ có thể khôi phục">
          {recoveries.map((recovery) => (
            <li key={recovery.id}>
              <span>
                {label(recovery.previous_orientation)} → {label(recovery.applied_orientation)}
              </span>{" "}
              <button
                type="button"
                onClick={() => void restoreOrientation(recovery)}
                disabled={busy || orientation !== recovery.applied_orientation}
              >
                Khôi phục khổ trước
              </button>
            </li>
          ))}
        </ul>
      )}
      {recoveryError && (
        <p role="alert">Không thể tải các lần đổi khổ có thể khôi phục.</p>
      )}
      {message && <p role="status">{message}</p>}
      {previewOpen && (
        <div className={styles.backdrop}>
          <section
            className={styles.dialog}
            role="dialog"
            aria-modal="true"
            aria-labelledby="orientation-preview-title"
          >
            <h2 id="orientation-preview-title">Xem trước đổi khổ sách</h2>
            <p>
              Book có {pages.length} trang. Nội dung các trang sẽ được giữ nguyên;
              hệ thống không tự cắt ảnh hoặc xóa chữ. Bản Published hiện tại vẫn giữ
              nguyên khổ cũ.
            </p>
            <div className={styles.previewGrid}>
              <div>
                <h3>Hiện tại: khổ {label(orientation)}</h3>
                <PhotobookReaderCanvas
                  elements={firstPage?.content.elements ?? []}
                  orientation={orientation}
                  transition="simple"
                  thumbnail
                />
              </div>
              <div>
                <h3>Sau khi đổi: khổ {label(target)}</h3>
                <PhotobookReaderCanvas
                  elements={firstPage?.content.elements ?? []}
                  orientation={target}
                  transition="simple"
                  thumbnail
                />
              </div>
            </div>
            <div className={styles.actions}>
              <button type="button" onClick={() => setPreviewOpen(false)} disabled={busy}>
                Hủy
              </button>
              <button type="button" onClick={() => void changeOrientation()} disabled={busy}>
                {busy ? "Đang đổi khổ…" : "Xác nhận đổi khổ"}
              </button>
            </div>
          </section>
        </div>
      )}
    </section>
  );
}
