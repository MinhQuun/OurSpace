"use client";

import { useState } from "react";
import { BookCover } from "./book-presentation";
import styles from "./presentation.module.css";

type Photo = { id: string; title: string; mimeType: string };

export default function CoverPicker({ selected, choose, disabled }: {
  selected: string | null;
  choose: (id: string | null) => void;
  disabled: boolean;
}) {
  const [photos, setPhotos] = useState<Photo[]>([]);
  const [cursor, setCursor] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const [message, setMessage] = useState("");
  const [query, setQuery] = useState("");
  const [open, setOpen] = useState(false);

  async function load(after?: string) {
    setLoading(true);
    setMessage("");
    try {
      const params = new URLSearchParams();
      if (query.trim()) params.set("q", query.trim());
      if (after) params.set("after", after);
      const response = await fetch(`/api/media/picker?${params}`, { cache: "no-store" });
      if (!response.ok) throw new Error();
      const data: { media: Photo[]; nextCursor: string | null } = await response.json();
      const images = data.media.filter(photo => /^image\/(jpeg|png|webp|heic)$/.test(photo.mimeType));
      setPhotos(previous => after ? [...previous, ...images] : images);
      setCursor(data.nextCursor);
      if (!images.length) setMessage("Không có ảnh phù hợp trong trang này.");
    } catch {
      setPhotos([]);
      setCursor(null);
      setMessage("Chưa tải được ảnh. Hãy thử tìm lại.");
    } finally {
      setLoading(false);
    }
  }

  return <fieldset className={styles.picker} disabled={disabled || loading}>
    <legend>Ảnh bìa</legend>
    <div className={styles.tools}>
      <BookCover mediaId={selected} title="đang tạo" />
      <button type="button" aria-expanded={open} onClick={() => {
        setOpen(!open);
        if (!open) void load();
      }}>{open ? "Đóng thư viện ảnh" : "Chọn ảnh bìa"}</button>
      {selected && <button type="button" onClick={() => choose(null)}>Dùng bìa mặc định</button>}
    </div>
    {open && <>
      <p>Chia sẻ sách không tự cấp quyền xem ảnh. Hãy chọn ảnh mà mọi người đọc sách đều có thể xem.</p>
      <div className={styles.tools}>
        <input type="search" aria-label="Tìm ảnh bìa" value={query}
          onKeyDown={event => {
            if (event.key === "Enter") {
              event.preventDefault();
              void load();
            }
          }}
          onChange={event => {
            setQuery(event.target.value);
            setPhotos([]);
            setCursor(null);
          }} />
        <button type="button" onClick={() => void load()}>Tìm ảnh</button>
      </div>
      {(loading || message) && <p role="status">{loading ? "Đang tải ảnh…" : message}</p>}
      <div className={styles.choices}>
        {photos.map(photo => <button type="button" key={photo.id}
          aria-label={`Chọn làm bìa: ${photo.title}`} aria-pressed={photo.id === selected}
          onClick={() => { choose(photo.id); setOpen(false); }}>
          <BookCover mediaId={photo.id} title={photo.title} />
          {photo.title}
        </button>)}
      </div>
      {cursor && <button type="button" onClick={() => void load(cursor)}>Xem thêm ảnh</button>}
    </>}
  </fieldset>;
}
