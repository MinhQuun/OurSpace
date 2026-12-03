"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import styles from "./photobook-library.module.css";

type TextElement = { id: string; type: "text"; text: string };
type BookDetail = { id: string; title: string; description: string | null; orientation: "portrait" | "landscape"; status: string; version: string; can_edit: boolean; pages: { id: string; pageOrder: number; title: string; version: number; content: { elements: unknown[] } }[] };
type EditablePage = BookDetail["pages"][number];

function pageTextElement(page: EditablePage | undefined): TextElement | undefined {
  return page?.content.elements.find((element): element is TextElement =>
    !!element && typeof element === "object" && "type" in element && element.type === "text" &&
    "id" in element && typeof element.id === "string" && "text" in element && typeof element.text === "string",
  );
}

function SimplePageEditor({
  bookId,
  page,
  onSaved,
}: {
  bookId: string;
  page: EditablePage;
  onSaved: () => Promise<void>;
}) {
  const existingText = pageTextElement(page);
  const [pageTitle, setPageTitle] = useState(page.title);
  const [pageText, setPageText] = useState(existingText?.text ?? "");
  const [saving, setSaving] = useState(false);
  const [saveMessage, setSaveMessage] = useState("");
  const [saveError, setSaveError] = useState("");
  const pendingTextId = useRef(existingText?.id ?? null);
  const pendingCommand = useRef<{ title: string; text: string; elementId: string; commandId: string } | null>(null);

  const savePage = async () => {
    if (saving) return;
    setSaving(true);
    setSaveMessage("");
    setSaveError("");
    const elementId = existingText?.id ?? pendingTextId.current ?? crypto.randomUUID();
    pendingTextId.current = elementId;
    const pending = pendingCommand.current;
    const command = pending && pending.title === pageTitle && pending.text === pageText && pending.elementId === elementId
      ? pending
      : { title: pageTitle, text: pageText, elementId, commandId: crypto.randomUUID() };
    pendingCommand.current = command;
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(page.id)}`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: command.commandId,
            expectedVersion: page.version,
            elementId,
            title: pageTitle,
            text: pageText,
            confirmed: true,
          }),
        },
      );
      if (!response.ok) {
        setSaveError(response.status === 409
          ? "Trang đã được cập nhật ở nơi khác. Tải lại để xem bản mới nhất."
          : response.status === 403
            ? "Tài khoản này không có quyền sửa trang."
            : "Chưa thể lưu trang. Hãy thử lại.");
        return;
      }
      pendingCommand.current = null;
      setSaveMessage("Đã lưu bản nháp.");
      await onSaved();
    } catch {
      setSaveError("Kết nối bị gián đoạn. Thử lưu lại để gửi lại cùng thay đổi.");
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className={styles.form} aria-label="Simple Editor">
      <p className={styles.help}>Simple Editor · Các thành phần khác được giữ nguyên khi lưu.</p>
      <label className={styles.field}>
        Tên trang
        <input maxLength={120} value={pageTitle} onChange={(event) => { setPageTitle(event.target.value); setSaveMessage(""); setSaveError(""); }} />
      </label>
      <label className={styles.field}>
        Nội dung chữ
        <textarea maxLength={10000} rows={5} value={pageText} onChange={(event) => { setPageText(event.target.value); setSaveMessage(""); setSaveError(""); }} />
      </label>
      <button className={styles.primaryButton} type="button" onClick={() => void savePage()} disabled={saving}>
        {saving ? "Đang lưu…" : "Lưu trang"}
      </button>
      {saveMessage && <p role="status" className={styles.success}>{saveMessage}</p>}
      {saveError && (
        <div role="alert" className={styles.error}>
          <p>{saveError}</p>
          {saveError.startsWith("Trang đã được cập nhật") && (
            <button type="button" onClick={() => window.location.reload()}>Tải lại trang</button>
          )}
        </div>
      )}
    </div>
  );
}


export default function PhotobookDetail({ bookId }: { bookId: string }) {
  const [book, setBook] = useState<BookDetail | null>(null);
  const [state, setState] = useState<"loading" | "ready" | "missing" | "error">("loading");
  const [publishing, setPublishing] = useState(false);
  const [message, setMessage] = useState("");
  const [error, setError] = useState("");

  const loadBook = async () => {
    const response = await fetch(
      `/api/photobooks/${encodeURIComponent(bookId)}`,
      { cache: "no-store", credentials: "same-origin" },
    );
    if (response.status === 404 || response.status === 401 || response.status === 403) {
      setState("missing");
      return;
    }
    if (!response.ok) {
      setState("error");
      return;
    }
    const data: { book?: BookDetail } = await response.json();
    if (data.book) {
      setBook(data.book);
      setState("ready");
    } else {
      setState("missing");
    }
  };

  useEffect(() => {
    let active = true;
    fetch(`/api/photobooks/${encodeURIComponent(bookId)}`, {
      cache: "no-store",
      credentials: "same-origin",
    })
      .then(async (response) => {
        if (!active) return;
        if (response.status === 404 || response.status === 401 || response.status === 403) {
          setState("missing");
          return;
        }
        if (!response.ok) {
          setState("error");
          return;
        }
        const data: { book?: BookDetail } = await response.json();
        if (data.book) {
          setBook(data.book);
          setState("ready");
        } else {
          setState("missing");
        }
      })
      .catch(() => {
        if (active) setState("error");
      });
    return () => {
      active = false;
    };
  }, [bookId]);

  const publish = async () => {
    if (!book || publishing || !window.confirm("Xuất bản bản hiện tại? Bản này sẽ được lưu thành một ấn bản cố định.")) return;
    setPublishing(true);
    setMessage("");
    setError("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/publish`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: crypto.randomUUID(),
            version: Number(book.version),
            confirmed: true,
          }),
        },
      );
      if (!response.ok) {
        setError(response.status === 403
          ? "Tài khoản này không có quyền xuất bản."
          : "Chưa thể xuất bản photobook. Hãy tải lại và thử lại.");
        return;
      }
      setMessage("Đã xuất bản. Người được chia sẻ có quyền Viewer hoặc Commenter có thể đọc bản này.");
      await loadBook();
    } catch {
      setError("Kết nối bị gián đoạn. Hãy tải lại trạng thái trước khi thử lại.");
    } finally {
      setPublishing(false);
    }
  };

  if (state === "loading") return <p className={styles.empty} role="status">Đang mở photobook…</p>;
  if (state === "missing") return <section className={styles.empty} role="status"><h1>Không tìm thấy photobook</h1><p>Photobook không tồn tại hoặc tài khoản này không có quyền xem.</p><Link href="/photobooks">Quay lại thư viện</Link></section>;
  if (state === "error" || !book) return <section className={styles.empty} role="alert"><h1>Chưa thể mở photobook</h1><p>Hãy kiểm tra kết nối rồi thử lại.</p><Link href="/photobooks">Quay lại thư viện</Link></section>;

  const displayFirstPage = book.pages[0];

  return (
    <div className={styles.shell}>
      <header className={styles.hero}>
        <p className={styles.eyebrow}>OUR SPACE · {book.status === "published" ? "PUBLISHED READER" : "BẢN NHÁP"}</p>
        <h1>{book.title}</h1>
        {book.description && <p className={styles.lede}>{book.description}</p>}
        <p className={styles.privacy}>
          🔒 {book.status === "published" ? "Bản đã xuất bản" : "Riêng tư · Bản nháp"} · {book.orientation === "portrait" ? "Khổ dọc" : "Khổ ngang"}
        </p>
        {book.status === "draft" && (
          <button type="button" onClick={publish} disabled={publishing}>
            {publishing ? "Đang xuất bản…" : "Xuất bản"}
          </button>
        )}
        {message && <p role="status">{message}</p>}
        {error && <p role="alert">{error}</p>}
      </header>
      <section className={styles.createCard} aria-labelledby="opening-page-title">
        <p className={styles.kicker}>TRANG {displayFirstPage?.pageOrder ?? 1}</p>
        <h2 id="opening-page-title">{displayFirstPage?.title ?? "Trang mở đầu"}</h2>
        {pageTextElement(displayFirstPage)?.text && <p className={styles.lede}>{pageTextElement(displayFirstPage)?.text}</p>}
        {book.can_edit && displayFirstPage ? (
          <SimplePageEditor key={`${displayFirstPage.id}:${displayFirstPage.version}`} bookId={bookId} page={displayFirstPage} onSaved={loadBook} />
        ) : (
          <>
            <p className={styles.help}>Nội dung này được đọc từ ấn bản đã lưu tại thời điểm xuất bản.</p>
            <p className={styles.meta}>{displayFirstPage?.content.elements.length ?? 0} thành phần</p>
          </>
        )}
        <p className={styles.meta}>ID trang {displayFirstPage?.id ?? "đang cập nhật"}</p>
      </section>
    </div>
  );
}
