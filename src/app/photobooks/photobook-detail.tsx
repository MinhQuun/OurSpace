"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import styles from "./photobook-library.module.css";

type BookDetail = { id: string; title: string; description: string | null; orientation: "portrait" | "landscape"; status: string; pages: { id: string; pageOrder: number; title: string; content: { elements: unknown[] } }[] };

export default function PhotobookDetail({ bookId }: { bookId: string }) {
  const [book, setBook] = useState<BookDetail | null>(null);
  const [state, setState] = useState<"loading" | "ready" | "missing" | "error">("loading");
  useEffect(() => {
    let active = true;
    fetch(`/api/photobooks/${encodeURIComponent(bookId)}`, { cache: "no-store", credentials: "same-origin" })
      .then(async (response) => {
        if (!active) return;
        if (response.status === 404 || response.status === 401 || response.status === 403) { setState("missing"); return; }
        if (!response.ok) { setState("error"); return; }
        const data: { book?: BookDetail } = await response.json();
        if (data.book) { setBook(data.book); setState("ready"); } else setState("missing");
      })
      .catch(() => { if (active) setState("error"); });
    return () => { active = false; };
  }, [bookId]);

  if (state === "loading") return <p className={styles.empty} role="status">Đang mở photobook…</p>;
  if (state === "missing") return <section className={styles.empty} role="status"><h1>Không tìm thấy photobook</h1><p>Photobook không tồn tại hoặc tài khoản này không có quyền xem.</p><Link href="/photobooks">Quay lại thư viện</Link></section>;
  if (state === "error" || !book) return <section className={styles.empty} role="alert"><h1>Chưa thể mở photobook</h1><p>Hãy kiểm tra kết nối rồi thử lại.</p><Link href="/photobooks">Quay lại thư viện</Link></section>;

  return <div className={styles.shell}>
    <header className={styles.hero}><p className={styles.eyebrow}>OUR SPACE · TRANG MỞ ĐẦU</p><h1>{book.title}</h1>
      {book.description && <p className={styles.lede}>{book.description}</p>}
      <p className={styles.privacy}>🔒 Riêng tư · {book.orientation === "portrait" ? "Khổ dọc" : "Khổ ngang"} · {book.status === "draft" ? "Bản nháp" : book.status}</p>
    </header>
    <section className={styles.createCard} aria-labelledby="opening-page-title">
      <p className={styles.kicker}>TRANG {book.pages[0]?.pageOrder ?? 1}</p><h2 id="opening-page-title">{book.pages[0]?.title ?? "Trang mở đầu"}</h2>
      <p className={styles.help}>Trang mở đầu đã được tạo cùng photobook. Bạn có thể tiếp tục biên tập trang trong bước triển khai tiếp theo.</p>
      <p className={styles.meta}>{book.pages[0]?.content.elements.length ?? 0} thành phần · ID trang {book.pages[0]?.id ?? "đang cập nhật"}</p>
    </section>
  </div>;
}
