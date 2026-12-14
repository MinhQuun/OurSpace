"use client";

import { useEffect, useState } from "react";
import PhotobookReaderCanvas from "../reader/page-canvas";
import PublicationComparison from "./publication-comparison";

export type Snapshot = {
  title: string;
  description: string | null;
  orientation: "portrait" | "landscape";
  pages: {
    id: string;
    title: string;
    content: { elements: unknown[]; background?: { color: string } | null };
  }[];
};

export default function PublicationPreview({
  bookId,
  publicationId,
  version,
  publishedAt,
  hasUnconfirmedChanges,
  onClose,
  onRestored,
}: {
  bookId: string;
  publicationId: string;
  version: string;
  publishedAt: string;
  hasUnconfirmedChanges: boolean;
  onClose: () => void;
  onRestored: () => Promise<void>;
}) {
  const [snapshot, setSnapshot] = useState<Snapshot | null>(null);
  const [error, setError] = useState("");
  const [restoreError, setRestoreError] = useState("");
  const [restoreMessage, setRestoreMessage] = useState("");
  const [restoreDialog, setRestoreDialog] = useState(false);
  const [restoring, setRestoring] = useState(false);
  const [index, setIndex] = useState(0);
  const [comparing, setComparing] = useState(false);
  useEffect(() => {
    const controller = new AbortController();
    async function load() {
      try {
        const response = await fetch(
          `/api/photobooks/${encodeURIComponent(bookId)}/history/${encodeURIComponent(publicationId)}`,
          { cache: "no-store", signal: controller.signal },
        );
        if (!response.ok) {
          throw new Error(
            response.status === 404
              ? "Bản xuất bản không còn khả dụng."
              : "Chưa tải được bản xuất bản.",
          );
        }
        const { publication } = await response.json();
        if (!controller.signal.aborted) setSnapshot(publication);
      } catch (cause) {
        if (!controller.signal.aborted)
          setError(
            cause instanceof Error
              ? cause.message
              : "Chưa tải được bản xuất bản.",
          );
      }
    }
    void load();
    return () => controller.abort();
  }, [bookId, publicationId]);

  async function restorePublication() {
    if (restoring) return;
    setRestoring(true);
    setRestoreError("");
    try {
      const current = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}`,
        {
          cache: "no-store",
          credentials: "same-origin",
        },
      );
      if (!current.ok) {
        setRestoreError(
          current.status === 429
            ? "Đã đạt giới hạn thao tác. Hãy đợi rồi tải lại trước khi thử lại."
            : "Chưa thể tải bản nháp mới nhất. Chưa có nội dung nào được khôi phục.",
        );
        return;
      }
      const detail = await current.json();
      const expectedVersion = Number(detail?.book?.version);
      if (!Number.isSafeInteger(expectedVersion) || expectedVersion < 1) {
        setRestoreError(
          "Chưa thể xác nhận phiên bản bản nháp. Tải lại rồi thử lại.",
        );
        return;
      }
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/history/${encodeURIComponent(publicationId)}`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: crypto.randomUUID(),
            expectedVersion,
            confirmed: true,
          }),
        },
      );
      if (!response.ok) {
        setRestoreError(
          response.status === 409
            ? "Bản nháp đã thay đổi kể từ lần tải cuối. Hãy tải lại, so sánh rồi xác nhận lại."
            : response.status === 403 || response.status === 404
              ? "Bạn không còn quyền khôi phục bản xuất bản này."
              : response.status === 429
                ? "Đã đạt giới hạn thao tác. Hãy đợi rồi tải lại trước khi thử lại."
                : "Chưa thể khôi phục bản xuất bản. Bản nháp hiện tại vẫn được giữ.",
        );
        return;
      }
      await onRestored();
      setRestoreDialog(false);
      setRestoreMessage(
        `Đã khôi phục bản xuất bản ${version} thành bản nháp mới. Bản nháp trước đã được lưu vào lịch sử; người cộng tác cần kết nối lại.`,
      );
    } catch {
      setRestoreError(
        "Kết nối bị gián đoạn. Hãy tải lại để kiểm tra trạng thái trước khi thử lại.",
      );
    } finally {
      setRestoring(false);
    }
  }

  if (snapshot && comparing)
    return (
      <PublicationComparison
        bookId={bookId}
        snapshot={snapshot}
        onClose={() => setComparing(false)}
      />
    );

  const page = snapshot?.pages[index];
  return (
    <section aria-label={`Xem trước bản xuất bản ${version}`}>
      <button type="button" onClick={onClose}>
        Quay lại lịch sử
      </button>
      {error ? (
        <p role="alert">{error}</p>
      ) : !snapshot ? (
        <p role="status">Đang tải bản xuất bản…</p>
      ) : (
        <>
          <h3>
            {snapshot.title} · Bản {version}
          </h3>
          <button type="button" onClick={() => setComparing(true)}>
            So sánh với bản nháp
          </button>
          <button
            type="button"
            onClick={() => {
              setRestoreError("");
              setRestoreDialog(true);
            }}
            disabled={restoring || !!restoreMessage || hasUnconfirmedChanges}
          >
            Khôi phục thành bản nháp
          </button>
          {hasUnconfirmedChanges && (
            <p role="status">
              Hãy lưu hoặc hủy chỉnh sửa văn bản, Canvas và nội dung đang chờ
              của người cộng tác trước khi khôi phục.
            </p>
          )}
          {restoreMessage && <p role="status">{restoreMessage}</p>}
          {restoreError && <p role="alert">{restoreError}</p>}
          {restoreDialog && (
            <div
              role="alertdialog"
              aria-modal="true"
              aria-labelledby="restore-publication-title"
              aria-describedby="restore-publication-description"
            >
              <h4 id="restore-publication-title">
                Khôi phục bản xuất bản {version}?
              </h4>
              <p id="restore-publication-description">
                Bản xuất bản {version} được lưu lúc{" "}
                <time dateTime={publishedAt}>
                  {new Date(publishedAt).toLocaleString("vi-VN")}
                </time>
                . Bản nháp đã lưu hiện tại sẽ được giữ trong lịch sử và bản xuất
                bản này sẽ trở thành bản nháp mới. Hãy lưu hoặc hủy mọi chỉnh
                sửa chưa đồng bộ trước khi tiếp tục. Người cộng tác cần kết nối
                lại để sửa bản mới.
              </p>
              {restoreError && <p role="alert">{restoreError}</p>}
              <button
                type="button"
                onClick={() => {
                  setRestoreDialog(false);
                  setRestoreError("");
                }}
                disabled={restoring}
              >
                Hủy
              </button>
              <button
                type="button"
                onClick={() => void restorePublication()}
                disabled={restoring || hasUnconfirmedChanges}
              >
                {restoring ? "Đang khôi phục…" : "Xác nhận khôi phục"}
              </button>
            </div>
          )}
          {snapshot.description && <p>{snapshot.description}</p>}
          {page ? (
            <>
              <h4>{page.title}</h4>
              <PhotobookReaderCanvas
                key={page.id}
                elements={page.content.elements}
                background={page.content.background?.color}
                orientation={snapshot.orientation}
                transition="simple"
              />
              {snapshot.pages.length > 1 && (
                <nav aria-label="Trang trong bản xuất bản">
                  <button
                    type="button"
                    disabled={index === 0}
                    onClick={() => setIndex(index - 1)}
                  >
                    Trang trước
                  </button>
                  <span aria-live="polite">
                    {" "}
                    Trang {index + 1} / {snapshot.pages.length}{" "}
                  </span>
                  <button
                    type="button"
                    disabled={index + 1 === snapshot.pages.length}
                    onClick={() => setIndex(index + 1)}
                  >
                    Trang sau
                  </button>
                </nav>
              )}
            </>
          ) : (
            <p>Không có trang nào để hiển thị.</p>
          )}
        </>
      )}
    </section>
  );
}
