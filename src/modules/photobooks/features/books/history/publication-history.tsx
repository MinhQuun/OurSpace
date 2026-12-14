"use client";

import { useEffect, useState } from "react";
import PublicationPreview from "./publication-preview";

type Milestone = {
  id: string;
  publication_version: string;
  published_at: string;
  published_by: string;
};

function HistoryPage({
  bookId,
  hasUnconfirmedChanges,
  onRestored,
}: {
  bookId: string;
  hasUnconfirmedChanges: boolean;
  onRestored: () => Promise<void>;
}) {
  const [cursors, setCursors] = useState<(string | null)[]>([null]);
  const [attempt, setAttempt] = useState(0);
  const [page, setPage] = useState<{
    publications: Milestone[];
    nextBefore: string | null;
  } | null>(null);
  const [error, setError] = useState("");
  const [selected, setSelected] = useState<Milestone | null>(null);
  const before = cursors.at(-1);

  useEffect(() => {
    const controller = new AbortController();
    async function load() {
      try {
        const query = before ? `?before=${encodeURIComponent(before)}` : "";
        const response = await fetch(
          `/api/photobooks/${encodeURIComponent(bookId)}/history${query}`,
          {
            cache: "no-store",
            signal: controller.signal,
          },
        );
        if (!response.ok) {
          throw new Error(
            response.status === 401
              ? "Hãy đăng nhập lại để xem lịch sử."
              : "Chưa tải được lịch sử xuất bản.",
          );
        }
        const result = await response.json();
        if (!controller.signal.aborted) setPage(result);
      } catch (cause) {
        if (!controller.signal.aborted)
          setError(
            cause instanceof Error
              ? cause.message
              : "Chưa tải được lịch sử xuất bản.",
          );
      }
    }
    void load();
    return () => controller.abort();
  }, [bookId, before, attempt]);

  function navigate(next: (string | null)[]) {
    setPage(null);
    setError("");
    setCursors(next);
  }

  if (selected)
    return (
      <PublicationPreview
        key={selected.id}
        bookId={bookId}
        publicationId={selected.id}
        version={selected.publication_version}
        publishedAt={selected.published_at}
        hasUnconfirmedChanges={hasUnconfirmedChanges}
        onRestored={onRestored}
        onClose={() => setSelected(null)}
      />
    );

  return (
    <section aria-label="Các lần xuất bản">
      {error ? (
        <div role="alert">
          <p>{error}</p>
          <button
            type="button"
            onClick={() => {
              setError("");
              setAttempt((n) => n + 1);
            }}
          >
            Thử tải lại
          </button>
        </div>
      ) : !page ? (
        <p role="status">Đang tải lịch sử…</p>
      ) : (
        <>
          {page.publications.length ? (
            <ol>
              {page.publications.map((item) => (
                <li key={item.id}>
                  <strong>Bản xuất bản {item.publication_version}</strong>
                  <button
                    type="button"
                    aria-label={`Xem trước bản ${item.publication_version}`}
                    onClick={() => setSelected(item)}
                  >
                    Xem trước
                  </button>
                  <div>
                    <time dateTime={item.published_at}>
                      {new Date(item.published_at).toLocaleString("vi-VN")}
                    </time>
                  </div>
                  <div>
                    Tài khoản xuất bản:{" "}
                    <span style={{ overflowWrap: "anywhere" }}>
                      {item.published_by}
                    </span>
                  </div>
                </li>
              ))}
            </ol>
          ) : (
            <p>Không có lần xuất bản nào để hiển thị.</p>
          )}
        </>
      )}
      {cursors.length > 1 && (
        <button type="button" onClick={() => navigate(cursors.slice(0, -1))}>
          Các bản mới hơn
        </button>
      )}
      {page?.nextBefore && (
        <button
          type="button"
          onClick={() => navigate([...cursors, page.nextBefore])}
        >
          Các bản cũ hơn
        </button>
      )}
    </section>
  );
}

export default function PublicationHistory({
  bookId,
  hasUnconfirmedChanges,
  onRestored,
}: {
  bookId: string;
  hasUnconfirmedChanges: boolean;
  onRestored: () => Promise<void>;
}) {
  const [open, setOpen] = useState(false);
  return (
    <div>
      <button
        type="button"
        aria-expanded={open}
        onClick={() => setOpen((value) => !value)}
      >
        Lịch sử xuất bản
      </button>
      {open && (
        <HistoryPage
          bookId={bookId}
          hasUnconfirmedChanges={hasUnconfirmedChanges}
          onRestored={onRestored}
        />
      )}
    </div>
  );
}
