"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import styles from "./photobook-library.module.css";

type BookDetail = { id: string; title: string; description: string | null; orientation: "portrait" | "landscape"; status: string; version: string; pages: { id: string; pageOrder: number; title: string; content: { elements: unknown[] } }[] };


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

  const firstPage = book.pages[0];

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
        <p className={styles.kicker}>TRANG {firstPage?.pageOrder ?? 1}</p>
        <h2 id="opening-page-title">{firstPage?.title ?? "Trang mở đầu"}</h2>
        <p className={styles.help}>
          {book.status === "published"
            ? "Nội dung này được đọc từ ấn bản đã lưu tại thời điểm xuất bản."
            : "Trang mở đầu đã được tạo cùng photobook. Bạn có thể tiếp tục biên tập trang trong bước triển khai tiếp theo."}
        </p>
        <p className={styles.meta}>
          {firstPage?.content.elements.length ?? 0} thành phần · ID trang {firstPage?.id ?? "đang cập nhật"}
        </p>
      </section>
    </div>
  );
}
