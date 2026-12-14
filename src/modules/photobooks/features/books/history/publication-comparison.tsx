"use client";

import { useEffect, useState } from "react";
import type { Snapshot } from "./publication-preview";
import PhotobookReaderCanvas from "../reader/page-canvas";

function stableContent(value: unknown): string {
  if (Array.isArray(value))
    return "[" + value.map(stableContent).join(",") + "]";
  if (value !== null && typeof value === "object") {
    return (
      "{" +
      Object.entries(value)
        .sort(([a], [b]) => a.localeCompare(b))
        .map(([key, item]) => JSON.stringify(key) + ":" + stableContent(item))
        .join(",") +
      "}"
    );
  }
  return JSON.stringify(value) ?? "null";
}

function pageState(page: Snapshot["pages"][number], index: number) {
  return stableContent({
    title: page.title,
    position: index,
    elements: page.content.elements,
    background: page.content.background ?? null,
  });
}

export default function PublicationComparison({
  bookId,
  snapshot,
  onClose,
}: {
  bookId: string;
  snapshot: Snapshot;
  onClose: () => void;
}) {
  const [current, setCurrent] = useState<Snapshot | null>(null);
  const [error, setError] = useState("");
  useEffect(() => {
    const controller = new AbortController();
    async function load() {
      try {
        const response = await fetch(
          `/api/photobooks/${encodeURIComponent(bookId)}`,
          {
            cache: "no-store",
            signal: controller.signal,
          },
        );
        if (!response.ok)
          throw new Error(
            "Chưa tải được bản nháp để so sánh. Hãy kiểm tra quyền truy cập và thử lại.",
          );
        const { book } = await response.json();
        if (!controller.signal.aborted) setCurrent(book);
      } catch (cause) {
        if (!controller.signal.aborted)
          setError(
            cause instanceof Error ? cause.message : "Chưa tải được bản nháp.",
          );
      }
    }
    void load();
    return () => controller.abort();
  }, [bookId]);

  const previousPages = new Map(
    snapshot.pages.map((page, index) => [page.id, { page, index }]),
  );
  const currentPages = new Map(
    current?.pages.map((page, index) => [page.id, { page, index }]),
  );
  const changes = [
    ...new Set([...previousPages.keys(), ...currentPages.keys()]),
  ].flatMap((id) => {
    const before = previousPages.get(id);
    const after = currentPages.get(id);
    if (
      before &&
      after &&
      pageState(before.page, before.index) ===
        pageState(after.page, after.index)
    )
      return [];
    return [{ id, before, after }];
  });
  const metadataChanged =
    current &&
    (snapshot.title !== current.title ||
      snapshot.description !== current.description ||
      snapshot.orientation !== current.orientation);

  return (
    <section aria-label="So sánh với bản nháp">
      <button type="button" onClick={onClose}>
        Quay lại bản xuất bản
      </button>
      {error ? (
        <p role="alert">{error}</p>
      ) : !current ? (
        <p role="status">Đang tải bản nháp…</p>
      ) : (
        <>
          <p>
            So sánh nội dung đã lưu theo quyền truy cập hiện tại. Hãy lưu các
            chỉnh sửa đang chờ trước khi khôi phục.
          </p>
          {metadataChanged && (
            <div>
              <h4>Thông tin sách</h4>
              <p>
                Bản xuất bản — {snapshot.title},{" "}
                {snapshot.orientation === "portrait" ? "khổ dọc" : "khổ ngang"}
              </p>
              {snapshot.description && <p>{snapshot.description}</p>}
              <p>
                Bản nháp — {current.title},{" "}
                {current.orientation === "portrait" ? "khổ dọc" : "khổ ngang"}
              </p>
              {current.description && <p>{current.description}</p>}
            </div>
          )}
          {!metadataChanged && !changes.length && (
            <p>Nội dung được phép xem giống nhau.</p>
          )}
          {changes.map(({ id, before, after }) => (
            <article
              key={id}
              aria-label={`So sánh trang ${before?.page.title ?? after?.page.title}`}
            >
              <h4>
                {before && after
                  ? "Trang đã thay đổi"
                  : after
                    ? "Trang chỉ có trong bản nháp"
                    : "Trang chỉ có trong bản xuất bản"}
              </h4>
              {before && (
                <div>
                  <h5>
                    Bản xuất bản · Trang {before.index + 1} ·{" "}
                    {before.page.title}
                  </h5>
                  <PhotobookReaderCanvas
                    elements={before.page.content.elements}
                    orientation={snapshot.orientation}
                    background={before.page.content.background?.color}
                    transition="simple"
                  />
                </div>
              )}
              {after && (
                <div>
                  <h5>
                    Bản nháp · Trang {after.index + 1} · {after.page.title}
                  </h5>
                  <PhotobookReaderCanvas
                    elements={after.page.content.elements}
                    orientation={current.orientation}
                    background={after.page.content.background?.color}
                    transition="simple"
                  />
                </div>
              )}
            </article>
          ))}
        </>
      )}
    </section>
  );
}
