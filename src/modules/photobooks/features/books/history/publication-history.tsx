"use client";

import { useEffect, useState } from "react";
import PhotobookReaderCanvas from "../reader/page-canvas";
import PublicationPreview from "./publication-preview";

type Milestone = {
  id: string;
  publication_version: string;
  published_at: string;
  published_by: string;
};

type DraftRevision = {
  id: string;
  revision_number: string;
  reason: "before_restore" | "restore";
  created_at: string;
  created_by: string;
};

type DraftRevisionSnapshot = {
  id: string;
  revision_number: string;
  reason: "before_restore" | "restore";
  created_at: string;
  created_by: string;
  title: string;
  description: string | null;
  orientation: "portrait" | "landscape";
  pages: {
    id: string;
    title: string;
    content: {
      elements: unknown[];
      background?: { color: string } | null;
    };
  }[];
};

function DraftRevisionPreview({
  bookId,
  revision,
  hasUnconfirmedChanges,
  onRestored,
  onClose,
}: {
  bookId: string;
  revision: DraftRevision;
  hasUnconfirmedChanges: boolean;
  onRestored: () => Promise<void>;
  onClose: () => void;
}) {
  const [snapshot, setSnapshot] = useState<DraftRevisionSnapshot | null>(null);
  const [error, setError] = useState("");
  const [restoreError, setRestoreError] = useState("");
  const [restoreMessage, setRestoreMessage] = useState("");
  const [restoreDialog, setRestoreDialog] = useState(false);
  const [restoring, setRestoring] = useState(false);
  const [index, setIndex] = useState(0);

  useEffect(() => {
    const controller = new AbortController();
    async function load() {
      try {
        const response = await fetch(
          `/api/photobooks/${encodeURIComponent(bookId)}/history/revisions/${encodeURIComponent(revision.id)}`,
          { cache: "no-store", signal: controller.signal },
        );
        if (!response.ok)
          throw new Error(
            response.status === 404
              ? "Phiên bản bản nháp không còn khả dụng."
              : "Chưa tải được phiên bản bản nháp.",
          );
        const result = await response.json();
        if (!controller.signal.aborted) setSnapshot(result.revision);
      } catch (cause) {
        if (!controller.signal.aborted)
          setError(
            cause instanceof Error
              ? cause.message
              : "Chưa tải được phiên bản bản nháp.",
          );
      }
    }
    void load();
    return () => controller.abort();
  }, [bookId, revision.id]);

  async function restoreDraftRevision() {
    if (restoring) return;
    setRestoring(true);
    setRestoreError("");
    try {
      const current = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}`,
        { cache: "no-store", credentials: "same-origin" },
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
        `/api/photobooks/${encodeURIComponent(bookId)}/history/revisions/${encodeURIComponent(revision.id)}`,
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
            ? "Bản nháp đã thay đổi kể từ lần tải cuối. Hãy tải lại rồi xác nhận lại."
            : response.status === 403 || response.status === 404
              ? "Bạn không còn quyền khôi phục phiên bản này."
              : response.status === 429
                ? "Đã đạt giới hạn thao tác. Hãy đợi rồi tải lại trước khi thử lại."
                : "Chưa thể khôi phục phiên bản. Bản nháp hiện tại vẫn được giữ.",
        );
        return;
      }
      await onRestored();
      setRestoreDialog(false);
      setRestoreMessage(
        `Đã khôi phục bản nháp số ${revision.revision_number} thành phiên bản mới. Bản nháp trước đã được giữ trong lịch sử; người cộng tác cần kết nối lại.`,
      );
    } catch {
      setRestoreError(
        "Kết nối bị gián đoạn. Hãy tải lại để kiểm tra trạng thái trước khi thử lại.",
      );
    } finally {
      setRestoring(false);
    }
  }

  const page = snapshot?.pages[index];
  return (
    <section aria-label={`Xem trước bản nháp số ${revision.revision_number}`}>
      <button type="button" onClick={onClose}>
        Quay lại lịch sử
      </button>
      {error ? (
        <p role="alert">{error}</p>
      ) : !snapshot ? (
        <p role="status">Đang tải phiên bản bản nháp…</p>
      ) : (
        <>
          <h3>
            {snapshot.title} · Bản nháp số {snapshot.revision_number}
          </h3>
          <p>
            {snapshot.reason === "before_restore"
              ? "Bản nháp đã lưu trước một lần khôi phục"
              : "Bản nháp được tạo từ một lần khôi phục"}
            {" · "}
            <time dateTime={snapshot.created_at}>
              {new Date(snapshot.created_at).toLocaleString("vi-VN")}
            </time>
          </p>
          <p>
            Tài khoản lưu:{" "}
            <span style={{ overflowWrap: "anywhere" }}>
              {snapshot.created_by}
            </span>
          </p>
          {snapshot.description && <p>{snapshot.description}</p>}
          <button
            type="button"
            onClick={() => {
              setRestoreError("");
              setRestoreDialog(true);
            }}
            disabled={
              restoring || !!restoreMessage || hasUnconfirmedChanges
            }
          >
            Khôi phục thành bản nháp mới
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
              aria-labelledby="restore-draft-revision-title"
              aria-describedby="restore-draft-revision-description"
            >
              <h4 id="restore-draft-revision-title">
                Khôi phục bản nháp số {snapshot.revision_number}?
              </h4>
              <p id="restore-draft-revision-description">
                Nội dung bản nháp đã lưu hiện tại sẽ được giữ trong lịch sử và
                trở thành phiên bản mới từ bản xem trước này. Hãy lưu hoặc hủy
                mọi chỉnh sửa chưa đồng bộ; người cộng tác cần kết nối lại.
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
                onClick={() => void restoreDraftRevision()}
                disabled={restoring || hasUnconfirmedChanges}
              >
                {restoring ? "Đang khôi phục…" : "Xác nhận khôi phục"}
              </button>
            </div>
          )}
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
                <nav aria-label="Trang trong bản nháp đã lưu">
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
            <p>Không có trang nào được phép hiển thị.</p>
          )}
        </>
      )}
    </section>
  );
}
function HistoryPage({
  bookId,
  hasUnconfirmedChanges,
  onRestored,
}: {
  bookId: string;
  hasUnconfirmedChanges: boolean;
  onRestored: () => Promise<void>;
}) {
  const [mode, setMode] = useState<"drafts" | "publications">("publications");
  const [publicationCursors, setPublicationCursors] = useState<(string | null)[]>([
    null,
  ]);
  const [revisionCursors, setRevisionCursors] = useState<(string | null)[]>([
    null,
  ]);
  const [attempt, setAttempt] = useState(0);
  const [publications, setPublications] = useState<{
    publications: Milestone[];
    nextBefore: string | null;
  } | null>(null);
  const [revisions, setRevisions] = useState<{
    revisions: DraftRevision[];
    nextBefore: string | null;
  } | null>(null);
  const [error, setError] = useState("");
  const [selectedPublication, setSelectedPublication] =
    useState<Milestone | null>(null);
  const [selectedRevision, setSelectedRevision] =
    useState<DraftRevision | null>(null);
  const cursors =
    mode === "publications" ? publicationCursors : revisionCursors;
  const before = cursors.at(-1);

  useEffect(() => {
    const controller = new AbortController();
    async function load() {
      try {
        const query = before ? `?before=${encodeURIComponent(before)}` : "";
        const endpoint =
          mode === "publications"
            ? `/api/photobooks/${encodeURIComponent(bookId)}/history${query}`
            : `/api/photobooks/${encodeURIComponent(bookId)}/history/revisions${query}`;
        const response = await fetch(endpoint, {
          cache: "no-store",
          signal: controller.signal,
        });
        if (!response.ok) {
          throw new Error(
            response.status === 401
              ? "Hãy đăng nhập lại để xem lịch sử."
              : "Chưa tải được lịch sử.",
          );
        }
        const result = await response.json();
        if (controller.signal.aborted) return;
        if (mode === "publications") setPublications(result);
        else setRevisions(result);
      } catch (cause) {
        if (!controller.signal.aborted)
          setError(
            cause instanceof Error ? cause.message : "Chưa tải được lịch sử.",
          );
      }
    }
    void load();
    return () => controller.abort();
  }, [bookId, before, mode, attempt]);

  function navigate(next: (string | null)[]) {
    setError("");
    if (mode === "publications") {
      setPublications(null);
      setPublicationCursors(next);
    } else {
      setRevisions(null);
      setRevisionCursors(next);
    }
  }

  if (selectedPublication)
    return (
      <PublicationPreview
        key={selectedPublication.id}
        bookId={bookId}
        publicationId={selectedPublication.id}
        version={selectedPublication.publication_version}
        publishedAt={selectedPublication.published_at}
        hasUnconfirmedChanges={hasUnconfirmedChanges}
        onRestored={onRestored}
        onClose={() => setSelectedPublication(null)}
      />
    );

  if (selectedRevision)
    return (
      <DraftRevisionPreview
        key={selectedRevision.id}
        bookId={bookId}
        revision={selectedRevision}
        hasUnconfirmedChanges={hasUnconfirmedChanges}
        onRestored={onRestored}
        onClose={() => setSelectedRevision(null)}
      />
    );

  const page = mode === "publications" ? publications : revisions;
  const nextBefore = page?.nextBefore;

  return (
    <section aria-label="Lịch sử bản nháp và xuất bản">
      <div role="group" aria-label="Loại lịch sử">
        <button
          type="button"
          aria-pressed={mode === "publications"}
          onClick={() => {
            setError("");
            setMode("publications");
          }}
        >
          Bản xuất bản
        </button>
        <button
          type="button"
          aria-pressed={mode === "drafts"}
          onClick={() => {
            setError("");
            setMode("drafts");
          }}
        >
          Bản nháp đã lưu
        </button>
      </div>
      {error ? (
        <div role="alert">
          <p>{error}</p>
          <button
            type="button"
            onClick={() => {
              setError("");
              setAttempt((value) => value + 1);
            }}
          >
            Thử tải lại
          </button>
        </div>
      ) : !page ? (
        <p role="status">Đang tải lịch sử…</p>
      ) : mode === "publications" ? (
        publications?.publications.length ? (
          <ol>
            {publications.publications.map((item) => (
              <li key={item.id}>
                <strong>Bản xuất bản {item.publication_version}</strong>
                <button
                  type="button"
                  aria-label={`Xem trước bản ${item.publication_version}`}
                  onClick={() => setSelectedPublication(item)}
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
        )
      ) : revisions?.revisions.length ? (
        <ol>
          {revisions.revisions.map((item) => (
            <li key={item.id}>
              <strong>Bản nháp đã lưu {item.revision_number}</strong>
              <button
                type="button"
                aria-label={`Xem trước bản nháp ${item.revision_number}`}
                onClick={() => setSelectedRevision(item)}
              >
                Xem trước
              </button>
              <div>
                {item.reason === "before_restore"
                  ? "Được lưu trước khi khôi phục"
                  : "Được tạo khi khôi phục bản cũ"}
              </div>
              <div>
                <time dateTime={item.created_at}>
                  {new Date(item.created_at).toLocaleString("vi-VN")}
                </time>
              </div>
              <div>
                Tài khoản lưu:{" "}
                <span style={{ overflowWrap: "anywhere" }}>
                  {item.created_by}
                </span>
              </div>
            </li>
          ))}
        </ol>
      ) : (
        <p>Chưa có phiên bản bản nháp đã lưu.</p>
      )}
      {cursors.length > 1 && (
        <button type="button" onClick={() => navigate(cursors.slice(0, -1))}>
          Các bản mới hơn
        </button>
      )}
      {nextBefore && (
        <button
          type="button"
          onClick={() => navigate([...cursors, nextBefore])}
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
