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

export default function PublicationPreview({ bookId, publicationId, version, onClose }: {
  bookId: string;
  publicationId: string;
  version: string;
  onClose: () => void;
}) {
  const [snapshot, setSnapshot] = useState<Snapshot | null>(null);
  const [error, setError] = useState("");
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
          throw new Error(response.status === 404 ? "Bản xuất bản không còn khả dụng." : "Chưa tải được bản xuất bản.");
        }
        const { publication } = await response.json();
        if (!controller.signal.aborted) setSnapshot(publication);
      } catch (cause) {
        if (!controller.signal.aborted) setError(cause instanceof Error ? cause.message : "Chưa tải được bản xuất bản.");
      }
    }
    void load();
    return () => controller.abort();
  }, [bookId, publicationId]);

  if (snapshot && comparing) return <PublicationComparison bookId={bookId} snapshot={snapshot}
    onClose={() => setComparing(false)} />;

  const page = snapshot?.pages[index];
  return (
    <section aria-label={`Xem trước bản xuất bản ${version}`}>
      <button type="button" onClick={onClose}>Quay lại lịch sử</button>
      {error ? <p role="alert">{error}</p> : !snapshot ? <p role="status">Đang tải bản xuất bản…</p> : (
        <>
          <h3>{snapshot.title} · Bản {version}</h3>
          <button type="button" onClick={() => setComparing(true)}>So sánh với bản nháp</button>
          {snapshot.description && <p>{snapshot.description}</p>}
          {page ? <>
            <h4>{page.title}</h4>
            <PhotobookReaderCanvas key={page.id} elements={page.content.elements}
              background={page.content.background?.color} orientation={snapshot.orientation} transition="simple" />
            {snapshot.pages.length > 1 && <nav aria-label="Trang trong bản xuất bản">
              <button type="button" disabled={index === 0} onClick={() => setIndex(index - 1)}>Trang trước</button>
              <span aria-live="polite"> Trang {index + 1} / {snapshot.pages.length} </span>
              <button type="button" disabled={index + 1 === snapshot.pages.length} onClick={() => setIndex(index + 1)}>Trang sau</button>
            </nav>}
          </> : <p>Không có trang nào để hiển thị.</p>}
        </>
      )}
    </section>
  );
}
