"use client";

import { useState } from "react";
import Link from "next/link";
import Image from "next/image";
import styles from "./photobook-page-media.module.css";

type Variant = { id: string; mimeType: string };
type Media = {
  id: string;
  title: string;
  mime_type: string;
  variants: Variant[];
};
type ImageElement = { id: string; type: "image"; mediaId: string; variantId: string | null };

export function pageImageElements(elements: unknown[]): ImageElement[] {
  return elements.filter((element): element is ImageElement =>
    !!element && typeof element === "object" && "type" in element &&
    element.type === "image" && "id" in element && typeof element.id === "string" &&
    "mediaId" in element && typeof element.mediaId === "string" &&
    "variantId" in element && (element.variantId === null || typeof element.variantId === "string"),
  );
}

export default function PhotobookPageMedia({
  bookId,
  pageId,
  pageVersion,
  elements,
  canEdit,
  onPlaced,
}: {
  bookId: string;
  pageId: string;
  pageVersion: number;
  elements: unknown[];
  canEdit: boolean;
  onPlaced: () => Promise<void>;
}) {
  const [media, setMedia] = useState<Media[]>([]);
  const [query, setQuery] = useState("");
  const [cursor, setCursor] = useState<string | null>(null);
  const [loaded, setLoaded] = useState(false);
  const [loading, setLoading] = useState(false);
  const [placing, setPlacing] = useState<string | null>(null);
  const [removing, setRemoving] = useState<string | null>(null);
  const [feedback, setFeedback] = useState("");
  const [unavailable, setUnavailable] = useState<string[]>([]);

  const load = async (next = false) => {
    if (loading) return;
    setLoading(true);
    setFeedback("");
    try {
      const params = new URLSearchParams();
      if (query.trim()) params.set("q", query.trim());
      if (next && cursor) params.set("after", cursor);
      const response = await fetch(`/api/media/picker?${params}`, {
        cache: "no-store",
        credentials: "same-origin",
      });
      if (!response.ok) {
        setFeedback(response.status === 401 || response.status === 403
          ? "Phiên đăng nhập hoặc quyền truy cập thư viện đã thay đổi."
          : "Chưa thể tải thư viện ảnh. Hãy thử lại.");
        return;
      }
      const data = await response.json() as { media?: Media[]; nextCursor?: string | null };
      setMedia((current) => next ? [...current, ...(data.media ?? [])] : data.media ?? []);
      setCursor(data.nextCursor ?? null);
      setLoaded(true);
    } catch {
      setFeedback("Kết nối bị gián đoạn khi tải thư viện ảnh.");
    } finally {
      setLoading(false);
    }
  };

  const place = async (item: Media, variant: Variant) => {
    if (placing) return;
    setPlacing(item.id);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/media`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: crypto.randomUUID(),
            expectedVersion: pageVersion,
            elementId: crypto.randomUUID(),
            mediaId: item.id,
            variantId: variant.id,
            confirmed: true,
          }),
        },
      );
      if (!response.ok) {
        setFeedback(response.status === 409
          ? "Trang vừa thay đổi ở nơi khác. Tải lại trang trước khi thử lại."
          : response.status === 403
            ? "Ảnh chưa được chia sẻ với tất cả người đọc của trang. Chia sẻ ảnh rõ ràng trong thư viện rồi thử lại."
            : "Chưa thể thêm ảnh. Hãy kiểm tra quyền truy cập và thử lại.");
        return;
      }
      setFeedback("Đã thêm ảnh vào trang photobook.");
      await onPlaced();
    } catch {
      setFeedback("Kết nối bị gián đoạn. Tải lại trạng thái trang trước khi thử lại.");
    } finally {
      setPlacing(null);
    }
  };

  const remove = async (image: ImageElement) => {
    if (removing || !window.confirm("Gỡ ảnh khỏi trang? Ảnh gốc trong thư viện sẽ được giữ lại.")) return;
    setRemoving(image.id);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/media/${encodeURIComponent(image.id)}`,
        {
          method: "DELETE",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: crypto.randomUUID(),
            expectedVersion: pageVersion,
            confirmed: true,
          }),
        },
      );
      if (!response.ok) {
        setFeedback(response.status === 409
          ? "Trang vừa thay đổi ở nơi khác. Tải lại trang trước khi thử lại."
          : response.status === 403
            ? "Tài khoản này không còn quyền gỡ ảnh khỏi trang."
            : "Chưa thể gỡ ảnh. Hãy tải lại trạng thái rồi thử lại.");
        return;
      }
      setFeedback("Đã gỡ ảnh khỏi trang. Ảnh gốc trong thư viện vẫn được giữ.");
      await onPlaced();
    } catch {
      setFeedback("Kết nối bị gián đoạn. Tải lại trạng thái trang trước khi thử lại.");
    } finally {
      setRemoving(null);
    }
  };

  const images = pageImageElements(elements);
  return (
    <section className={styles.section} aria-label="Ảnh trên trang">
      {images.length > 0 && (
        <ul className={styles.pageGrid}>
          {images.map((image, index) => (
            <li key={image.id}>
              {unavailable.includes(image.id) ? (
                <p className={styles.unavailable} role="status">Ảnh không còn khả dụng hoặc quyền truy cập đã thay đổi.</p>
              ) : (
                <Image
                  src={image.variantId
                    ? `/api/media/variants/${encodeURIComponent(image.variantId)}`
                    : `/api/media/preview/${encodeURIComponent(image.mediaId)}`}
                  alt="Ảnh trong photobook"
                  loading="lazy"
                  fill
                  unoptimized
                  onError={() => setUnavailable((current) => current.includes(image.id) ? current : [...current, image.id])}
                />
              )}
              {canEdit && (
                <button
                  className={styles.removeButton}
                  type="button"
                  aria-label={`Gỡ ảnh khỏi trang ${index + 1}`}
                  onClick={() => void remove(image)}
                  disabled={removing !== null}
                >
                  {removing === image.id ? "Đang gỡ…" : "Gỡ ảnh"}
                </button>
              )}
            </li>
          ))}
        </ul>
      )}
      {canEdit && (
        <details className={styles.picker} onToggle={(event) => {
          if (event.currentTarget.open && !loaded && !loading) void load();
        }}>
          <summary>Thêm ảnh từ thư viện</summary>
          <p className={styles.help}>Chọn ảnh đã có quyền đọc. Việc thêm chỉ lưu ID ảnh và phiên bản; không tạo bản sao. Ảnh trên trang kế thừa chỉ dùng được khi mọi người đọc trang đã có quyền đọc ảnh.</p>
          <form className={styles.search} onSubmit={(event) => {
            event.preventDefault();
            setCursor(null);
            void load();
          }}>
            <label htmlFor={`media-search-${pageId}`}>Tìm trong thư viện ảnh</label>
            <input id={`media-search-${pageId}`} value={query} onChange={(event) => setQuery(event.target.value)} maxLength={120} />
            <button type="submit" disabled={loading}>{loading ? "Đang tải…" : "Tìm ảnh"}</button>
          </form>
          {feedback && <p role="status" className={styles.feedback}>{feedback}</p>}
          {loaded && media.length === 0 && <p className={styles.help}>Không có ảnh phù hợp.</p>}
          <ul className={styles.mediaGrid}>
            {media.map((item) => {
              const variant = item.variants.find((candidate) => candidate.mimeType.startsWith("image/"));
              return (
                <li key={item.id} className={styles.mediaCard}>
                  {variant ? (
                    <div className={styles.mediaPreview}>
                      <Image src={`/api/media/variants/${encodeURIComponent(variant.id)}`} alt="" loading="lazy" fill unoptimized />
                    </div>
                  ) : <div className={styles.noPreview}>Không có ảnh xem trước</div>}
                  <div className={styles.mediaInfo}>
                    <strong>{item.title || "Ảnh chưa đặt tên"}</strong>
                    <span>{item.mime_type}</span>
                    {variant ? (
                      <button type="button" onClick={() => void place(item, variant)} disabled={placing !== null}>
                        {placing === item.id ? "Đang thêm…" : "Thêm vào trang"}
                      </button>
                    ) : <Link href="/media">Tạo phiên bản ảnh trong thư viện</Link>}
                  </div>
                </li>
              );
            })}
          </ul>
          {cursor && <button type="button" onClick={() => void load(true)} disabled={loading}>{loading ? "Đang tải…" : "Tải thêm ảnh"}</button>}
        </details>
      )}
    </section>
  );
}
