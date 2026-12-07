"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useRef, useState } from "react";
import styles from "../photobook-shared.module.css";

type Book = {
  id: string;
  title: string;
  description: string | null;
  orientation: "portrait" | "landscape";
  status: "draft" | "published" | "archived" | "trashed";
  created_at: string;
  updated_at: string;
  opening_page_id: string | null;
};

function errorMessage(status: number) {
  if (status === 401) return "Phiên đăng nhập đã hết hạn. Hãy đăng nhập lại để xem photobook.";
  if (status === 429) return "Bạn thao tác hơi nhanh. Hãy đợi một chút rồi thử lại.";
  return "Chưa thể hoàn tất yêu cầu. Vui lòng thử lại.";
}

export default function PhotobookLibrary() {
  const [books, setBooks] = useState<Book[]>([]);
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [titleError, setTitleError] = useState("");
  const [orientation, setOrientation] = useState<Book["orientation"]>("portrait");
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState("");
  const [error, setError] = useState("");
  const retry = useRef({ payload: "", commandId: "" });
  const router = useRouter();

  const refresh = useCallback(async () => {
    setLoading(true);
    setError("");
    try {
      const response = await fetch("/api/photobooks", { cache: "no-store", credentials: "same-origin" });
      if (!response.ok) {
        setBooks([]);
        setError(errorMessage(response.status));
        return;
      }
      const data: { books?: Book[] } = await response.json();
      setBooks(Array.isArray(data.books) ? data.books : []);
    } catch {
      setError("Không kết nối được với thư viện. Vui lòng kiểm tra mạng và thử lại.");
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    let active = true;
    void Promise.resolve().then(() => active ? refresh() : undefined);
    return () => { active = false; };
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
    const payload = JSON.stringify({ title: cleanTitle, description: description.trim() || null, orientation });
    if (retry.current.payload !== payload) retry.current = { payload, commandId: crypto.randomUUID() };
    setSaving(true);
    setError("");
    setMessage("");
    try {
      const response = await fetch("/api/photobooks", {
        method: "POST",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ ...JSON.parse(payload), commandId: retry.current.commandId }),
      });
      if (!response.ok) {
        setError(errorMessage(response.status));
        return;
      }
      const created: { id: string } = await response.json();
      retry.current = { payload: "", commandId: "" };
      setTitle("");
      setDescription("");
      setOrientation("portrait");
      setMessage("Photobook riêng tư đã được tạo.");
      await refresh();
      router.push(`/photobooks/${encodeURIComponent(created.id)}`);
    } catch {
      setError("Không kết nối được. Bạn có thể thử lại an toàn; yêu cầu tạo được gửi lại với cùng mã lệnh.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className={styles.shell}>
      <header className={styles.hero}>
        <p className={styles.eyebrow}>OUR SPACE · M01</p>
        <h1>Photobook của chúng mình</h1>
        <p className={styles.lede}>Gom những khoảnh khắc thành một cuốn sách để cùng lưu giữ.</p>
      </header>

      <section className={styles.createCard} aria-labelledby="create-title" aria-busy={saving}>
        <div className={styles.sectionHeading}>
          <div><p className={styles.kicker}>BẮT ĐẦU MỘT CÂU CHUYỆN</p><h2 id="create-title">Tạo photobook</h2></div>
          <span className={styles.privacy}>🔒 Riêng tư</span>
        </div>
        <p className={styles.help}>Chỉ bạn có thể xem cuốn sách này. Bạn có thể quản lý quyền chia sẻ sau.</p>
        <form className={styles.form} onSubmit={createBook}>
          <label className={styles.field}>Tên photobook
            <input required aria-invalid={Boolean(titleError)} aria-describedby={titleError ? "photobook-title-error" : undefined} value={title} onChange={(event) => { const value = event.target.value; setTitle(value); setTitleError(value.length > 0 && !value.trim() ? "Tên photobook không thể chỉ gồm khoảng trắng." : ""); }} autoComplete="off" />
            {titleError && <span className={styles.errorText} id="photobook-title-error" role="alert">{titleError}</span>}
          </label>
          <label className={styles.field}>Lời giới thiệu <span className={styles.optional}>(không bắt buộc)</span>
            <textarea rows={3} value={description} onChange={(event) => setDescription(event.target.value)} />
          </label>
          <fieldset className={styles.orientation}>
            <legend>Khổ trang</legend>
            <label><input type="radio" name="orientation" value="portrait" checked={orientation === "portrait"} onChange={() => setOrientation("portrait")} /> Dọc</label>
            <label><input type="radio" name="orientation" value="landscape" checked={orientation === "landscape"} onChange={() => setOrientation("landscape")} /> Ngang</label>
          </fieldset>
          <div className={styles.formFooter}>
            <span className={styles.privacyNote}>Mặc định riêng tư · Bạn là người sở hữu</span>
            <button className={styles.primaryButton} type="submit" disabled={saving}>{saving ? "Đang tạo…" : "Tạo photobook"}</button>
          </div>
        </form>
        {message && <p className={styles.success} role="status">{message}</p>}
        {error && <p className={styles.error} role="alert">{error} <button className={styles.inlineButton} type="button" onClick={() => void refresh()}>Tải lại thư viện</button></p>}
      </section>

      <section className={styles.library} aria-labelledby="library-title" aria-busy={loading}>
        <div className={styles.libraryHeading}><div><p className={styles.kicker}>NHỮNG CUỐN SÁCH CỦA BẠN</p><h2 id="library-title">Thư viện</h2></div><span className={styles.count}>{loading ? "…" : books.length}</span></div>
        {loading ? <p className={styles.empty} role="status">Đang tải thư viện…</p> : books.length === 0 ? (
          <div className={styles.empty}><span aria-hidden="true">✳</span><h3>Cuốn sách đầu tiên đang chờ bạn</h3><p>Tạo photobook để bắt đầu lưu giữ những kỷ niệm.</p></div>
        ) : (
          <ul className={styles.bookGrid}>
            {books.map((book) => <li className={styles.bookCard} key={book.id}>
              <div className={`${styles.cover} ${book.orientation === "landscape" ? styles.landscape : ""}`} aria-hidden="true"><span>OUR SPACE</span><i>✳</i></div>
              <div className={styles.bookInfo}><div className={styles.titleRow}><h3>{book.title}</h3><span className={styles.status}>{book.status === "draft" ? "Bản nháp" : book.status === "published" ? "Đã xuất bản" : book.status === "archived" ? "Đã lưu trữ" : "Đã chuyển thùng rác"}</span></div>
                {book.description && <p className={styles.description}>{book.description}</p>}
                <p className={styles.meta}>{book.orientation === "portrait" ? "Khổ dọc" : "Khổ ngang"} · {new Date(book.updated_at).toLocaleDateString("vi-VN")}</p>
                <Link className={styles.openLink} href={`/photobooks/${encodeURIComponent(book.id)}`}>Mở photobook <span aria-hidden="true">→</span></Link>
              </div>
            </li>)}
          </ul>
        )}
      </section>
    </div>
  );
}
