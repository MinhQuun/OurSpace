"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import styles from "./photobook-library.module.css";

type TextElement = { id: string; type: "text"; text: string };
type BookDetail = { id: string; title: string; description: string | null; orientation: "portrait" | "landscape"; status: string; version: string; can_edit: boolean; can_manage_pages: boolean; can_manage_page_access: boolean; pages: { id: string; pageOrder: number; title: string; version: number; accessMode?: "inherited" | "private"; canManage?: boolean; content: { elements: unknown[] } }[]; deletedPages: { id: string; pageOrder: number; title: string; version: number; accessMode: "inherited" | "private" }[] };
type EditablePage = BookDetail["pages"][number];
type RecoveryPage = Pick<EditablePage, "id" | "pageOrder" | "title" | "version" | "accessMode">;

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
        <input value={pageTitle} onChange={(event) => { setPageTitle(event.target.value); setSaveMessage(""); setSaveError(""); }} />
      </label>
      <label className={styles.field}>
        Nội dung chữ
        <textarea rows={5} value={pageText} onChange={(event) => { setPageText(event.target.value); setSaveMessage(""); setSaveError(""); }} />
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


function PagePrivacyManager({
  bookId,
  pages,
  onChanged,
}: {
  bookId: string;
  pages: EditablePage[];
  onChanged: () => Promise<void>;
}) {
  const [busyPageId, setBusyPageId] = useState<string | null>(null);
  const [feedback, setFeedback] = useState("");

  const changeAccess = async (page: EditablePage) => {
    const nextMode = page.accessMode === "private" ? "inherited" : "private";
    const pageName = page.title || `trang ${page.pageOrder}`;
    const confirmation = nextMode === "private"
      ? `Đặt riêng tư cho “${pageName}”? Người được chia sẻ photobook sẽ không đọc được trang này.`
      : `Khôi phục quyền kế thừa cho “${pageName}” từ photobook?`;
    if (busyPageId || !window.confirm(confirmation)) return;

    setBusyPageId(page.id);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(page.id)}/access`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: crypto.randomUUID(),
            expectedVersion: page.version,
            accessMode: nextMode,
            confirmed: true,
          }),
        },
      );
      if (!response.ok) {
        setFeedback(response.status === 409
          ? "Trang đã thay đổi ở nơi khác. Tải lại để cập nhật trạng thái."
          : response.status === 403
            ? "Tài khoản này không có quyền thay đổi quyền của trang."
            : "Chưa thể cập nhật quyền trang. Hãy tải lại và thử lại.");
        return;
      }
      await onChanged();
      setFeedback(nextMode === "private"
        ? "Đã đặt trang ở chế độ riêng tư."
        : "Trang đã khôi phục quyền kế thừa.");
    } catch {
      setFeedback("Kết nối bị gián đoạn. Tải lại trạng thái trước khi thử lại.");
    } finally {
      setBusyPageId(null);
    }
  };

  return (
    <section className={styles.createCard} aria-labelledby="page-access-title">
      <div className={styles.sectionHeading}>
        <h2 id="page-access-title">Quyền riêng tư từng trang</h2>
      </div>
      <p className={styles.help}>
        Trang kế thừa quyền của photobook trừ khi bạn đặt riêng tư.
      </p>
      <ol className={styles.pageAccessList}>
        {pages.map((page) => {
          const isPrivate = page.accessMode === "private";
          return (
            <li className={styles.pageAccessItem} key={page.id}>
              <div className={styles.pageAccessInfo}>
                <strong>Trang {page.pageOrder}: {page.title}</strong>
                <span>{isPrivate ? "Riêng tư" : "Kế thừa quyền photobook"}</span>
              </div>
              <button
                className={styles.inlineButton}
                type="button"
                aria-label={isPrivate
                  ? `Khôi phục quyền photobook cho trang ${page.pageOrder}`
                  : `Đặt riêng tư cho trang ${page.pageOrder}`}
                onClick={() => void changeAccess(page)}
                disabled={busyPageId !== null}
              >
                {busyPageId === page.id
                  ? "Đang lưu…"
                  : isPrivate
                    ? "Khôi phục quyền"
                    : "Đặt riêng tư"}
              </button>
            </li>
          );
        })}
      </ol>
      {feedback && <p role="status" className={styles.help}>{feedback}</p>}
    </section>
  );
}
function PageStructureManager({
  bookId,
  bookVersion,
  pages,
  deletedPages,
  onChanged,
}: {
  bookId: string;
  bookVersion: string;
  pages: EditablePage[];
  deletedPages: BookDetail["deletedPages"];
  onChanged: () => Promise<void>;
}) {
  const [busy, setBusy] = useState(false);
  const [feedback, setFeedback] = useState("");
  const pendingCommands = useRef(new Map<string, string>());
  const pendingRecoveryCommands = useRef(new Map<string, string>());

  const manageablePages = pages.filter((page) => page.canManage);

  const createPage = async (source?: EditablePage) => {
    if (busy) return;
    const key = `${source ? `duplicate:${source.id}:${source.version}` : "blank"}:${bookVersion}`;
    const commandId = pendingCommands.current.get(key) ?? crypto.randomUUID();
    pendingCommands.current.set(key, commandId);
    setBusy(true);
    setFeedback("");
    try {
      const response = await fetch(`/api/photobooks/${encodeURIComponent(bookId)}/pages`, {
        method: "POST",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          commandId,
          expectedBookVersion: bookVersion,
          ...(source ? { sourcePageId: source.id, expectedPageVersion: source.version } : {}),
        }),
      });
      if (!response.ok) {
        if (response.status < 500) pendingCommands.current.delete(key);
        setFeedback(response.status === 409
          ? "Photobook hoặc trang đã thay đổi. Tải lại trước khi tiếp tục."
          : response.status === 403
            ? "Tài khoản này không có quyền quản lý trang đã chọn."
            : "Chưa thể lưu thay đổi trang. Hãy tải lại và thử lại.");
        return;
      }
      pendingCommands.current.delete(key);
      await onChanged();
      setFeedback(source ? "Đã sao chép trang." : "Đã thêm trang trống.");
    } catch {
      setFeedback("Kết nối bị gián đoạn. Thử lại để xác nhận thao tác đã lưu hay chưa.");
    } finally {
      setBusy(false);
    }
  };

  const reorderPage = async (pageId: string, direction: -1 | 1) => {
    if (busy) return;
    const currentIndex = manageablePages.findIndex((page) => page.id === pageId);
    const nextIndex = currentIndex + direction;
    if (currentIndex < 0 || nextIndex < 0 || nextIndex >= manageablePages.length) return;
    const orderedPages = [...manageablePages];
    const [selected] = orderedPages.splice(currentIndex, 1);
    orderedPages.splice(nextIndex, 0, selected);
    const orderedIds = orderedPages.map((page) => page.id);
    const key = `reorder:${orderedIds.join(":")}:${bookVersion}`;
    const commandId = pendingCommands.current.get(key) ?? crypto.randomUUID();
    pendingCommands.current.set(key, commandId);
    setBusy(true);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/reorder`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId,
            expectedBookVersion: bookVersion,
            pages: orderedPages.map(({ id, version }) => ({ id, version })),
          }),
        },
      );
      if (!response.ok) {
        if (response.status < 500) pendingCommands.current.delete(key);
        setFeedback(response.status === 409
          ? "Thứ tự trang đã thay đổi ở nơi khác. Hãy tải lại trước khi di chuyển."
          : response.status === 403
            ? "Tài khoản này không có quyền sắp xếp tất cả các trang trong photobook."
            : "Chưa thể lưu thứ tự trang. Hãy tải lại và thử lại.");
        return;
      }
      pendingCommands.current.delete(key);
      await onChanged();
      setFeedback("Đã cập nhật thứ tự trang.");
    } catch {
      setFeedback("Kết nối bị gián đoạn. Thử lại để xác nhận thứ tự đã được lưu hay chưa.");
    } finally {
      setBusy(false);
    }
  };

  const changePageLifecycle = async (page: RecoveryPage, action: "delete" | "restore") => {
    if (busy) return;
    const label = page.title || `trang ${page.pageOrder}`;
    const message = action === "delete"
      ? `Đưa “${label}” vào khu vực khôi phục? Nếu có người đang sửa trang, thay đổi phiên bản sẽ được giữ lại và có thể khôi phục. Ảnh gốc trong Thư viện M02 vẫn còn nguyên.`
      : `Khôi phục “${label}” về photobook? Trang sẽ trở lại với cùng nội dung, ID và quyền riêng tư.`;
    if (!window.confirm(message)) return;
    const key = `${action}:${page.id}:${page.version}:${bookVersion}`;
    const commandId = pendingRecoveryCommands.current.get(key) ?? crypto.randomUUID();
    pendingRecoveryCommands.current.set(key, commandId);
    setBusy(true);
    setFeedback("");
    try {
      const response = await fetch(
        action === "delete"
          ? `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(page.id)}`
          : `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(page.id)}/restore`,
        {
          method: action === "delete" ? "DELETE" : "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId,
            expectedBookVersion: bookVersion,
            expectedPageVersion: page.version,
            confirmed: true,
          }),
        },
      );
      if (!response.ok) {
        if (response.status < 500) pendingRecoveryCommands.current.delete(key);
        setFeedback(response.status === 409
          ? "Photobook hoặc trang đã thay đổi ở nơi khác. Hãy tải lại để bảo toàn bản mới nhất rồi thử lại."
          : response.status === 403
            ? "Tài khoản này không có quyền thực hiện thao tác với trang."
            : response.status === 400
              ? "Photobook phải còn ít nhất một trang đang hoạt động."
              : "Chưa thể cập nhật trang. Hãy tải lại để kiểm tra trạng thái.");
        return;
      }
      pendingRecoveryCommands.current.delete(key);
      await onChanged();
      setFeedback(action === "delete"
        ? "Đã đưa trang vào khu vực khôi phục. Ảnh gốc M02 vẫn được giữ nguyên."
        : "Đã khôi phục trang cùng nội dung và quyền riêng tư.");
    } catch {
      setFeedback("Kết nối bị gián đoạn. Thử lại để xác nhận trạng thái đã lưu hay chưa.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <section className={styles.createCard} aria-labelledby="page-structure-title">
      <div className={styles.sectionHeading}>
        <h2 id="page-structure-title">Quản lý trang</h2>
        <button className={styles.inlineButton} type="button" onClick={() => void createPage()} disabled={busy}>
          {busy ? "Đang lưu…" : "Thêm trang trống"}
        </button>
      </div>
      <ol className={styles.pageAccessList}>
        {pages.map((page) => (
          <li className={styles.pageAccessItem} key={page.id}>
            <div className={styles.pageAccessInfo}>
              <strong>Trang {page.pageOrder}: {page.title}</strong>
              <span>{page.accessMode === "private" ? "Riêng tư" : "Kế thừa quyền photobook"}</span>
            </div>
            {page.canManage && <>
            <button
              className={styles.inlineButton}
              type="button"
              aria-label={`Sao chép trang ${page.pageOrder}`}
              onClick={() => void createPage(page)}
              disabled={busy}
            >
              Sao chép
            </button>
            <button
              className={styles.inlineButton}
              type="button"
              aria-label={`Di chuyển trang ${page.pageOrder} lên`}
              onClick={() => void reorderPage(page.id, -1)}
              disabled={busy || manageablePages.findIndex((item) => item.id === page.id) <= 0}
            >
              Di chuyển lên
            </button>
            <button
              className={styles.inlineButton}
              type="button"
              aria-label={`Di chuyển trang ${page.pageOrder} xuống`}
              onClick={() => void reorderPage(page.id, 1)}
              disabled={busy || manageablePages.findIndex((item) => item.id === page.id) >= manageablePages.length - 1}
            >
              Di chuyển xuống
            </button>
            <button
              className={styles.inlineButton}
              type="button"
              aria-label={`Đưa trang ${page.pageOrder} vào khu vực khôi phục`}
              onClick={() => void changePageLifecycle(page, "delete")}
              disabled={busy || pages.length <= 1}
            >
              Xóa trang
            </button>
            </>}
          </li>
        ))}
      </ol>
      {bookVersion && (
        <section aria-labelledby="page-recovery-title">
          <h3 id="page-recovery-title">Trang có thể khôi phục</h3>
          {deletedPages.length === 0 ? (
            <p className={styles.help}>Chưa có trang nào trong khu vực khôi phục.</p>
          ) : (
            <ol className={styles.pageAccessList}>
              {deletedPages.map((page) => (
                <li className={styles.pageAccessItem} key={page.id}>
                  <div className={styles.pageAccessInfo}>
                    <strong>{page.title || `Trang ${page.pageOrder}`}</strong>
                    <span>{page.accessMode === "private" ? "Riêng tư" : "Kế thừa quyền photobook"}</span>
                  </div>
                  <button
                    className={styles.inlineButton}
                    type="button"
                    aria-label={`Khôi phục ${page.title || `trang ${page.pageOrder}`}`}
                    onClick={() => void changePageLifecycle(page, "restore")}
                    disabled={busy}
                  >Khôi phục</button>
                </li>
              ))}
            </ol>
          )}
        </section>
      )}
      {feedback && <p role="status" className={styles.help}>{feedback}</p>}
    </section>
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
      {book.can_manage_page_access && (
        <PagePrivacyManager bookId={bookId} pages={book.pages} onChanged={loadBook} />
      )}
      {book.can_edit && (
        <PageStructureManager bookId={bookId} bookVersion={book.version} pages={book.pages} deletedPages={book.deletedPages} onChanged={loadBook} />
      )}
    </div>
  );
}
