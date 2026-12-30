"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useRef, useState } from "react";
import {
  getPhotobookTemplate,
  getPhotobookTemplates,
  templateFitsOrientation,
} from "@/modules/photobooks/features/books/templates/catalog";
import { BookCover, BookPresentation, type Presentation } from "../presentation/book-presentation";
import CoverPicker from "../presentation/cover-picker";
import styles from "../photobook-shared.module.css";

type Book = {
  presentation: Presentation | null;
  id: string;
  title: string;
  description: string | null;
  orientation: "portrait" | "landscape";
  status: "draft" | "published" | "archived" | "trashed";
  created_at: string;
  updated_at: string;
  version: string;
  opening_page_id: string | null;
  can_manage_lifecycle: boolean;
  can_duplicate: boolean;
  owner_display_name: string;
  readable_page_count: number;
};
type LibraryFilter =
  | "all"
  | "mine"
  | "shared"
  | "draft"
  | "published"
  | "archived";

function errorMessage(status: number) {
  if (status === 401)
    return "Phiên đăng nhập đã hết hạn. Hãy đăng nhập lại để xem photobook.";
  if (status === 403)
    return "Bạn không có quyền thay đổi vòng đời photobook này.";
  if (status === 409)
    return "Photobook vừa được cập nhật ở nơi khác. Thư viện đã được làm mới; hãy thử lại.";
  if (status === 429)
    return "Bạn thao tác hơi nhanh. Hãy đợi một chút rồi thử lại.";
  return "Chưa thể hoàn tất yêu cầu. Vui lòng thử lại.";
}

export default function PhotobookLibrary() {
  const [books, setBooks] = useState<Book[]>([]);
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [titleError, setTitleError] = useState("");
  const [orientation, setOrientation] =
    useState<Book["orientation"]>("portrait");
  const [coverMediaId, setCoverMediaId] = useState<string | null>(null);
  const [theme, setTheme] = useState<"classic" | "warm" | "minimal">("classic");
  const [templateId, setTemplateId] = useState("blank-canvas");
  const [shareRole, setShareRole] = useState<"private" | "viewer" | "commenter" | "editor">("private");
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState("");
  const [error, setError] = useState("");
  const [filter, setFilter] = useState<LibraryFilter>("all");
  const [search, setSearch] = useState("");
  const [sort, setSort] = useState<"updated" | "created" | "title">("updated");
  const [lifecycleBookId, setLifecycleBookId] = useState("");
  const [duplicateBookId, setDuplicateBookId] = useState("");
  const retry = useRef({ payload: "", commandId: "" });
  const lifecycleRetries = useRef(
    new Map<string, { payload: string; commandId: string }>(),
  );
  const duplicateRetries = useRef(
    new Map<string, { payload: string; commandId: string }>(),
  );
  const router = useRouter();
  const initialTemplates = getPhotobookTemplates().filter((template) =>
    templateFitsOrientation(template, orientation),
  );

  const refresh = useCallback(async () => {
    setLoading(true);
    setError("");
    try {
      const response = await fetch("/api/photobooks", {
        cache: "no-store",
        credentials: "same-origin",
      });
      if (!response.ok) {
        setBooks([]);
        setError(errorMessage(response.status));
        return;
      }
      const data: { books?: Book[] } = await response.json();
      setBooks(Array.isArray(data.books) ? data.books : []);
    } catch {
      setError(
        "Không kết nối được với thư viện. Vui lòng kiểm tra mạng và thử lại.",
      );
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    let active = true;
    void Promise.resolve().then(() => (active ? refresh() : undefined));
    return () => {
      active = false;
    };
  }, [refresh]);

  async function createBook(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const cleanTitle = title.trim();
    if (saving) return;
    if (!cleanTitle) {
      setTitleError("Nhập tên photobook bằng ký tự khác khoảng trắng.");
      return;
    }
    setTitleError("");
    const payload = JSON.stringify({
      title: cleanTitle,
      description: description.trim() || null,
      orientation,
      theme,
      templateId,
      coverMediaId,
      shareRole,
    });
    if (retry.current.payload !== payload)
      retry.current = { payload, commandId: crypto.randomUUID() };
    setSaving(true);
    setError("");
    setMessage("");
    try {
      const response = await fetch("/api/photobooks", {
        method: "POST",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          ...JSON.parse(payload),
          commandId: retry.current.commandId,
        }),
      });
      if (!response.ok) {
        setError(
          response.status === 403
            ? coverMediaId
              ? "Không thể dùng ảnh bìa này. Hãy kiểm tra quyền xem ảnh của người đọc và trạng thái ghép đôi, hoặc chọn bìa mặc định."
              : "Không thể chia sẻ sách. Hãy kiểm tra trạng thái ghép đôi và thử lại."
            : errorMessage(response.status),
        );
        return;
      }
      const created: { id: string } = await response.json();
      retry.current = { payload: "", commandId: "" };
      setTitle("");
      setDescription("");
      setOrientation("portrait");
      setTheme("classic");
      setCoverMediaId(null);
      setTemplateId("blank-canvas");
      setShareRole("private");
      setMessage(shareRole === "private" ? "Photobook riêng tư đã được tạo." : "Photobook đã được tạo và chia sẻ với người đồng hành.");
      await refresh();
      router.push(`/photobooks/${encodeURIComponent(created.id)}`);
    } catch {
      setError(
        "Không kết nối được. Bạn có thể thử lại an toàn; yêu cầu tạo được gửi lại với cùng mã lệnh.",
      );
    } finally {
      setSaving(false);
    }
  }

  async function changeLifecycle(
    book: Book,
    action: "archive" | "restore_archive" | "trash",
  ) {
    const restoring = action === "restore_archive";
    const trashing = action === "trash";
    const confirmation = trashing
      ? `Chuyển “${book.title}” vào thùng rác? Bạn có thể khôi phục trong 30 ngày. Sau thời hạn này, nếu bạn ẩn mục khỏi Thùng rác thì dữ liệu vẫn được lưu.`
      : restoring
        ? `Khôi phục “${book.title}” khỏi mục Đã lưu trữ? Sách sẽ trở lại thư viện.`
        : `Lưu trữ “${book.title}”? Bạn có thể khôi phục sách sau trong mục Đã lưu trữ.`;
    if (!window.confirm(confirmation) || lifecycleBookId) return;

    const key = `${book.id}:${action}`;
    const payload = JSON.stringify({
      expectedVersion: book.version,
      action,
      confirmed: true,
    });
    let command = lifecycleRetries.current.get(key);
    if (!command || command.payload !== payload) {
      command = { payload, commandId: crypto.randomUUID() };
      lifecycleRetries.current.set(key, command);
    }

    setLifecycleBookId(book.id);
    setError("");
    setMessage("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(book.id)}/lifecycle`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            ...JSON.parse(command.payload),
            commandId: command.commandId,
          }),
        },
      );
      if (!response.ok) {
        if (response.status === 409) lifecycleRetries.current.delete(key);
        setError(errorMessage(response.status));
        if (response.status === 409) await refresh();
        return;
      }
      lifecycleRetries.current.delete(key);
      setMessage(
        trashing
          ? "Photobook đã được chuyển vào thùng rác. Bạn có thể khôi phục trong 30 ngày."
          : restoring
            ? "Photobook đã được khôi phục khỏi mục Đã lưu trữ."
            : "Photobook đã được lưu trữ.",
      );
      await refresh();
    } catch {
      setError(
        "Không kết nối được. Bạn có thể thử lại an toàn với cùng mã lệnh.",
      );
    } finally {
      setLifecycleBookId("");
    }
  }

  async function duplicateBook(book: Book) {
    if (!book.can_duplicate || duplicateBookId) return;
    const key = `${book.id}:${book.version}`;
    const payload = JSON.stringify({ expectedVersion: book.version });
    let command = duplicateRetries.current.get(key);
    if (!command || command.payload !== payload) {
      command = { payload, commandId: crypto.randomUUID() };
      duplicateRetries.current.set(key, command);
    }
    setDuplicateBookId(book.id);
    setError("");
    setMessage("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(book.id)}/duplicate`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ ...JSON.parse(command.payload), commandId: command.commandId }),
        },
      );
      if (!response.ok) {
        if (response.status === 409) duplicateRetries.current.delete(key);
        setError(errorMessage(response.status));
        if (response.status === 409) await refresh();
        return;
      }
      const copy: { id: string } = await response.json();
      duplicateRetries.current.delete(key);
      setMessage("Đã tạo bản sao riêng tư của photobook.");
      await refresh();
      router.push(`/photobooks/${encodeURIComponent(copy.id)}`);
    } catch {
      setError("Không kết nối được. Bạn có thể thử lại an toàn với cùng mã lệnh.");
    } finally {
      setDuplicateBookId("");
    }
  }

  const visibleBooks = books
    .filter((book) => {
      if (filter === "mine" && !book.can_manage_lifecycle) return false;
      if (filter === "shared" && book.can_manage_lifecycle) return false;
      if ((filter === "draft" || filter === "published" || filter === "archived") && book.status !== filter)
        return false;
      const query = search.trim().toLocaleLowerCase("vi");
      return !query || [book.title, book.description ?? "", book.owner_display_name]
        .some((value) => value.toLocaleLowerCase("vi").includes(query));
    })
    .sort((a, b) => {
      const byDate = (left: string, right: string) => Date.parse(right) - Date.parse(left);
      const primary = sort === "title"
        ? a.title.localeCompare(b.title, "vi", { sensitivity: "base" })
        : byDate(sort === "created" ? a.created_at : a.updated_at, sort === "created" ? b.created_at : b.updated_at);
      return primary || a.id.localeCompare(b.id);
    });

  return (
    <div className={styles.shell}>
      <header className={styles.hero}>
        <p className={styles.eyebrow}>OUR SPACE · M01</p>
        <h1>Photobook của chúng mình</h1>
        <p className={styles.lede}>
          Gom những khoảnh khắc thành một cuốn sách để cùng lưu giữ.
        </p>
      </header>

      <section
        className={styles.createCard}
        aria-labelledby="create-title"
        aria-busy={saving}
      >
        <div className={styles.sectionHeading}>
          <div>
            <p className={styles.kicker}>BẮT ĐẦU MỘT CÂU CHUYỆN</p>
            <h2 id="create-title">Tạo photobook</h2>
          </div>
          <span className={styles.privacy}>{shareRole === "private" ? "🔒 Riêng tư" : "Đã chọn chia sẻ"}</span>
        </div>
        <p className={styles.help}>
          Sách mặc định ở chế độ riêng tư. Nếu chọn chia sẻ, quyền chỉ được cấp cho người đồng hành đang ghép đôi.
        </p>
        <form className={styles.form} onSubmit={createBook}>
          <label className={styles.field}>
            Tên photobook
            <input
              required
              aria-invalid={Boolean(titleError)}
              aria-describedby={
                titleError ? "photobook-title-error" : undefined
              }
              value={title}
              onChange={(event) => {
                const value = event.target.value;
                setTitle(value);
                setTitleError(
                  value.length > 0 && !value.trim()
                    ? "Tên photobook không thể chỉ gồm khoảng trắng."
                    : "",
                );
              }}
              autoComplete="off"
            />
            {titleError && (
              <span
                className={styles.errorText}
                id="photobook-title-error"
                role="alert"
              >
                {titleError}
              </span>
            )}
          </label>
          <label className={styles.field}>
            Lời giới thiệu{" "}
            <span className={styles.optional}>(không bắt buộc)</span>
            <textarea
              rows={3}
              value={description}
              onChange={(event) => setDescription(event.target.value)}
            />
          </label>
          <CoverPicker selected={coverMediaId} choose={setCoverMediaId} disabled={saving} />
          <fieldset className={styles.orientation}>
            <legend>Khổ trang</legend>
            <label>
              <input
                type="radio"
                name="orientation"
                value="portrait"
                checked={orientation === "portrait"}
                onChange={() => {
                  setOrientation("portrait");
                  setTemplateId((current) => {
                    const selected = getPhotobookTemplate(current);
                    return selected && templateFitsOrientation(selected, "portrait")
                      ? current
                      : "blank-canvas";
                  });
                }}
              />{" "}
              Dọc
            </label>
            <label>
              <input
                type="radio"
                name="orientation"
                value="landscape"
                checked={orientation === "landscape"}
                onChange={() => {
                  setOrientation("landscape");
                  setTemplateId((current) => {
                    const selected = getPhotobookTemplate(current);
                    return selected && templateFitsOrientation(selected, "landscape")
                      ? current
                      : "blank-canvas";
                  });
                }}
              />{" "}
              Ngang
            </label>
          </fieldset>
          <label className={styles.librarySort}>
            Chủ đề photobook
            <select
              value={theme}
              onChange={(event) =>
                setTheme(event.target.value as typeof theme)
              }
            >
              <option value="classic">Cổ điển</option>
              <option value="warm">Ấm áp</option>
              <option value="minimal">Tối giản</option>
            </select>
          </label>
          <label className={styles.librarySort}>
            Mẫu trang đầu
            <select
              value={templateId}
              onChange={(event) => setTemplateId(event.target.value)}
            >
              {initialTemplates.map((template) => (
                <option key={template.id} value={template.id}>
                  {template.id === "blank-canvas" ? "Trang trắng" : template.name}
                </option>
              ))}
            </select>
          </label>
          <fieldset className={styles.orientation}>
            <legend>Quyền xem ban đầu</legend>
            <label>
              <input type="radio" name="photobook-share-role" value="private" checked={shareRole === "private"} onChange={() => setShareRole("private")} />{" "}
              Chỉ mình tôi
            </label>
            <label>
              <input type="radio" name="photobook-share-role" value="viewer" checked={shareRole === "viewer"} onChange={() => setShareRole("viewer")} />{" "}
              Chia sẻ để xem bản đã xuất bản
            </label>
            <label>
              <input type="radio" name="photobook-share-role" value="commenter" checked={shareRole === "commenter"} onChange={() => setShareRole("commenter")} />{" "}
              Chia sẻ để nhận xét
            </label>
            <label>
              <input type="radio" name="photobook-share-role" value="editor" checked={shareRole === "editor"} onChange={() => setShareRole("editor")} />{" "}
              Chia sẻ quyền chỉnh sửa
            </label>
          </fieldset>
          <div className={styles.formFooter}>
            <span className={styles.privacyNote}>
              {shareRole === "private" ? "Mặc định riêng tư" : "Chỉ chia sẻ với người đồng hành đang ghép đôi"} · Bạn là người sở hữu
            </span>
            <button
              className={styles.primaryButton}
              type="submit"
              disabled={saving}
            >
              {saving ? "Đang tạo…" : "Tạo photobook"}
            </button>
          </div>
        </form>
        {message && (
          <p className={styles.success} role="status">
            {message}
          </p>
        )}
        {error && (
          <p className={styles.error} role="alert">
            {error}{" "}
            <button
              className={styles.inlineButton}
              type="button"
              onClick={() => void refresh()}
            >
              Tải lại thư viện
            </button>
          </p>
        )}
      </section>

      <section
        className={styles.library}
        aria-labelledby="library-title"
        aria-busy={loading}
      >
        <div className={styles.libraryHeading}>
          <div>
            <p className={styles.kicker}>NHỮNG CUỐN SÁCH CỦA BẠN</p>
            <h2 id="library-title">Thư viện</h2>
          </div>
          <span className={styles.count}>
            {loading ? "…" : visibleBooks.length}
          </span>
        </div>
        <div
          className={styles.libraryFilters}
          role="group"
          aria-label="Lọc photobook"
        >
          <label className={styles.librarySearch}>
            Tìm trong thư viện
            <input
              type="search"
              value={search}
              onChange={(event) => setSearch(event.target.value)}
              placeholder="Tên sách, mô tả hoặc chủ sở hữu"
            />
          </label>
          <label className={styles.librarySort}>
            Sắp xếp
            <select value={sort} onChange={(event) => setSort(event.target.value as typeof sort)}>
              <option value="updated">Chỉnh sửa gần đây</option>
              <option value="created">Mới tạo</option>
              <option value="title">Tên sách A–Z</option>
            </select>
          </label>
          {(
            [
              ["all", "Tất cả"],
              ["mine", "Sách của tôi"],
              ["shared", "Được chia sẻ với tôi"],
              ["draft", "Bản nháp"],
              ["published", "Đã xuất bản"],
              ["archived", "Đã lưu trữ"],
            ] as const
          ).map(([value, label]) => (
            <button
              key={value}
              type="button"
              aria-pressed={filter === value}
              onClick={() => setFilter(value)}
            >
              {label}
              {value === "archived"
                ? ` (${books.filter((book) => book.status === value).length})`
                : ""}
            </button>
          ))}
        </div>
        {loading ? (
          <p className={styles.empty} role="status">
            Đang tải thư viện…
          </p>
        ) : visibleBooks.length === 0 ? (
          <div className={styles.empty}>
            <span aria-hidden="true">✳</span>
            <h3>
              {filter === "archived"
                ? "Chưa có photobook được lưu trữ"
                : "Chưa có photobook trong mục này"}
            </h3>
            <p>
              {filter === "all" || filter === "mine"
                ? "Tạo photobook để bắt đầu lưu giữ những kỷ niệm."
                : "Những cuốn sách phù hợp sẽ xuất hiện ở đây."}
            </p>
          </div>
        ) : (
          <ul className={styles.bookGrid}>
            {visibleBooks.map((book) => (
              <li className={styles.bookCard} key={book.id}>
                <BookCover mediaId={book.presentation?.coverMediaId} title={book.title} />
                <div className={styles.bookInfo}>
                  <div className={styles.titleRow}>
                    <h3>{book.title}</h3>
                    <span className={styles.status}>
                      {book.status === "draft"
                        ? "Bản nháp"
                        : book.status === "published"
                          ? "Đã xuất bản"
                          : book.status === "archived"
                            ? "Đã lưu trữ"
                            : "Đã chuyển thùng rác"}
                    </span>
                  </div>
                  {book.description && (
                    <p className={styles.description}>{book.description}</p>
                  )}
                  <p className={styles.meta}>
                    {book.orientation === "portrait" ? "Khổ dọc" : "Khổ ngang"}
                  </p>
                  {book.presentation ? (
                    <BookPresentation data={book.presentation} created={book.created_at}
                      updated={book.updated_at} count={book.readable_page_count} />
                  ) : (
                    <p>{book.owner_display_name} · {book.readable_page_count} trang có thể xem</p>
                  )}
                  <Link
                    className={styles.openLink}
                    href={`/photobooks/${encodeURIComponent(book.id)}`}
                  >
                    Mở photobook <span aria-hidden="true">→</span>
                  </Link>
                  {book.can_manage_lifecycle && (
                    <div className={styles.lifecycleActions}>
                      {book.status === "archived" ? (
                        <button
                          type="button"
                          disabled={
                            lifecycleBookId === book.id ||
                            Boolean(lifecycleBookId)
                          }
                          onClick={() =>
                            void changeLifecycle(book, "restore_archive")
                          }
                        >
                          {lifecycleBookId === book.id
                            ? "Đang khôi phục…"
                            : "Khôi phục"}
                        </button>
                      ) : book.status === "draft" ||
                        book.status === "published" ? (
                        <button
                          type="button"
                          disabled={
                            lifecycleBookId === book.id ||
                            Boolean(lifecycleBookId)
                          }
                          onClick={() => void changeLifecycle(book, "archive")}
                        >
                          {lifecycleBookId === book.id
                            ? "Đang lưu trữ…"
                            : "Lưu trữ"}
                        </button>
                      ) : null}
                      {book.status !== "trashed" && (
                        <button
                          type="button"
                          disabled={
                            lifecycleBookId === book.id ||
                            Boolean(lifecycleBookId)
                          }
                          onClick={() => void changeLifecycle(book, "trash")}
                        >
                          {lifecycleBookId === book.id
                            ? "Đang chuyển…"
                            : "Chuyển vào thùng rác"}
                        </button>
                      )}
                    </div>
                  )}
                  {book.can_duplicate && (
                    <div className={styles.lifecycleActions}>
                      <button
                        type="button"
                        disabled={Boolean(duplicateBookId)}
                        onClick={() => void duplicateBook(book)}
                      >
                        {duplicateBookId === book.id ? "Đang tạo bản sao…" : "Tạo bản sao riêng tư"}
                      </button>
                    </div>
                  )}
                </div>
              </li>
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}
