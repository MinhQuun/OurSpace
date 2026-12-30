"use client";
/* eslint-disable @next/next/no-img-element */

import { useCallback, useEffect, useRef, useState } from "react";

type Card = {
  id: string;
  title: string;
  description: string | null;
  access_role: string;
  is_shared: boolean;
  cover_media_id: string | null;
  created_at: string;
  updated_at: string;
};
function Cover({ id }: { id: string }) {
  const [failed, setFailed] = useState(false);
  if (failed) return <p>Chưa có bản xem trước bìa khả dụng.</p>;
  // Same-origin authenticated preview; never route private media through an optimizer.
  return (
    <img
      src={`/api/media/preview/${id}`}
      alt="Bìa album"
      loading="lazy"
      referrerPolicy="no-referrer"
      style={{ width: "100%", height: 160, objectFit: "contain" }}
      onError={() => setFailed(true)}
    />
  );
}
export default function AlbumLibrary({
  open,
  disabled,
}: {
  open: (id: string) => void;
  disabled: boolean;
}) {
  const [scope, setScope] = useState("all"),
    [sort, setSort] = useState("updated"),
    [draft, setDraft] = useState(""),
    [search, setSearch] = useState("");
  const [cards, setCards] = useState<Card[]>([]),
    [cursor, setCursor] = useState<string | null>(null),
    [busy, setBusy] = useState(true),
    [error, setError] = useState("");
  const request = useRef<AbortController | null>(null);
  const load = useCallback(
    async (after: string | null = null) => {
      request.current?.abort();
      const controller = new AbortController();
      request.current = controller;
      if (!after) {
        setCards([]);
        setCursor(null);
      }
      setBusy(true);
      setError("");
      try {
        const query = new URLSearchParams({
          library: "true",
          scope,
          sort,
          q: search,
        });
        if (after) query.set("after", after);
        const response = await fetch(`/api/media/album?${query}`, {
          cache: "no-store",
          credentials: "same-origin",
          signal: controller.signal,
        });
        if (!response.ok)
          throw new Error(
            response.status === 401
              ? "Phiên đăng nhập đã kết thúc."
              : "Không tải được thư viện album. Vui lòng thử lại.",
          );
        const data = (await response.json()) as {
          albums: Card[];
          nextCursor: string | null;
        };
        if (!controller.signal.aborted) {
          setCards((previous) =>
            after
              ? [
                  ...previous,
                  ...data.albums.filter(
                    (item) => !previous.some((old) => old.id === item.id),
                  ),
                ]
              : data.albums,
          );
          setCursor(data.nextCursor);
        }
      } catch (error) {
        if (!controller.signal.aborted) {
          setCards([]);
          setCursor(null);
          setError(
            error instanceof Error ? error.message : "Không tải được album.",
          );
        }
      } finally {
        if (!controller.signal.aborted) setBusy(false);
      }
    },
    [scope, sort, search],
  );
  useEffect(() => {
    const timer = window.setTimeout(() => void load(), 0);
    const visibility = () => {
      if (document.visibilityState === "hidden") {
        request.current?.abort();
        setCards([]);
        setCursor(null);
        setBusy(true);
      } else void load();
    };
    window.addEventListener("pageshow", visibility);
    document.addEventListener("visibilitychange", visibility);
    return () => {
      window.clearTimeout(timer);
      request.current?.abort();
      window.removeEventListener("pageshow", visibility);
      document.removeEventListener("visibilitychange", visibility);
    };
  }, [load]);
  return (
    <section aria-label="Thư viện album">
      <h2>Thư viện album</h2>
      <form
        onSubmit={(event) => {
          event.preventDefault();
          if (search === draft.trim()) void load();
          else setSearch(draft.trim());
        }}
      >
        <label>
          Phạm vi album{" "}
          <select
            aria-label="Phạm vi album"
            value={scope}
            onChange={(event) => setScope(event.target.value)}
          >
            <option value="all">Tất cả album</option>
            <option value="mine">Album của tôi</option>
            <option value="shared">Album được chia sẻ</option>
            <option value="received">Album được chia sẻ với tôi</option>
          </select>
        </label>
        <label>
          Tìm tên album{" "}
          <input
            aria-label="Tìm tên album"
            value={draft}
            maxLength={200}
            onChange={(event) => setDraft(event.target.value)}
          />
        </label>
        <button type="submit">Tìm album</button>
        <label>
          Sắp xếp album{" "}
          <select
            aria-label="Sắp xếp album"
            value={sort}
            onChange={(event) => setSort(event.target.value)}
          >
            <option value="name">Tên A–Z</option>
            <option value="created">Mới tạo nhất</option>
            <option value="updated">Mới cập nhật nhất</option>
          </select>
        </label>
        <button type="button" disabled={busy} onClick={() => void load()}>
          Tải lại thư viện album
        </button>
      </form>
      {busy && <p role="status">Đang tải thư viện album…</p>}
      {error && <p role="alert">{error}</p>}
      {!busy && !error && cards.length === 0 && (
        <p>
          {(scope === "shared" || scope === "received") && !search
            ? "Chưa có album được chia sẻ. Bạn có thể chủ động chia sẻ album qua quyền của từng đối tượng."
            : search
              ? "Không tìm thấy album phù hợp."
              : "Chưa có album. Dùng biểu mẫu Tạo album để bắt đầu."}
        </p>
      )}
      <ul
        style={{
          display: "grid",
          gridTemplateColumns: "repeat(auto-fit,minmax(min(100%,240px),1fr))",
          gap: 16,
          padding: 0,
          listStyle: "none",
        }}
      >
        {cards.map((card) => (
          <li
            key={card.id}
            style={{
              border: "1px solid var(--line)",
              borderRadius: 8,
              padding: 12,
              overflowWrap: "anywhere",
            }}
          >
            {card.cover_media_id ? (
              <Cover key={card.cover_media_id} id={card.cover_media_id} />
            ) : (
              <p>Bìa mặc định</p>
            )}
            <h3>{card.title}</h3>
            <p>{card.is_shared ? "Được chia sẻ" : "Riêng tư"}</p>
            <p>
              {card.access_role === "owner"
                ? "Chủ album"
                : card.access_role === "editor" ? "Được chỉnh sửa" : "Được xem"}
              {" · Quyền tải bản gốc tùy từng ảnh hoặc video"}
            </p>
            {card.description && <p>{card.description}</p>}
            <p>
              Tạo: {new Date(card.created_at).toLocaleDateString("vi-VN")} · Cập
              nhật: {new Date(card.updated_at).toLocaleDateString("vi-VN")}
            </p>
            <button
              type="button"
              disabled={disabled || busy}
              onClick={() => open(card.id)}
            >
              Mở album {card.title}
            </button>
          </li>
        ))}
      </ul>
      {cursor && !error && (
        <button type="button" disabled={busy} onClick={() => void load(cursor)}>
          Tải thêm thẻ album
        </button>
      )}
    </section>
  );
}
