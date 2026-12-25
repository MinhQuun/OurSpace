"use client";

import Link from "next/link";
import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import { request } from "../client";

type MediaRef = {
  id: string;
  media?: string;
  mime?: string;
  title?: string;
  cover?: boolean;
  unavailable?: boolean;
};
type DiaryRef = { id: string; title: string | null; date: string };
type References = { media: MediaRef[]; diaries: DiaryRef[] };
type PickerMedia = { id: string; title: string };

function ReferencePreview({
  media,
  title,
  mime,
}: {
  media: string;
  title?: string;
  mime?: string;
}) {
  const [failed, setFailed] = useState(false);
  if (!mime?.startsWith("image/")) return null;
  if (failed) return <span>Ảnh không khả dụng</span>;
  return (
    <Image
      src={"/api/media/preview/" + media}
      alt={title || "Ảnh"}
      width={160}
      height={120}
      unoptimized
      onError={() => setFailed(true)}
    />
  );
}

export function PlaceReferences({
  target,
  kind,
  canEdit,
  date,
}: {
  target: string;
  kind: "place" | "visit";
  canEdit: boolean;
  date?: string;
}) {
  const [refs, setRefs] = useState<References | null>(null);
  const [media, setMedia] = useState<PickerMedia[] | null>(null);
  const [diaries, setDiaries] = useState<DiaryRef[] | null>(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const retry = useRef<{ key: string; id: string } | null>(null);
  const identity = { target, kind };
  useEffect(() => {
    let active = true;
    void request<References>({ view: "references", target, kind })
      .then((r) => {
        if (active) setRefs(r);
      })
      .catch(() => {
        if (active) setError("Chưa thể tải nội dung liên kết.");
      });
    return () => {
      active = false;
    };
  }, [target, kind]);

  async function change(fields: Record<string, unknown>) {
    if (busy || !confirm("Xác nhận thay đổi liên kết?")) return;
    const body = { ...identity, ...fields, confirmed: true };
    const key = JSON.stringify(body);
    if (retry.current?.key !== key)
      retry.current = { key, id: crypto.randomUUID() };
    setBusy(true);
    setError("");
    try {
      await request({}, { ...body, commandId: retry.current.id });
      retry.current = null;
      setRefs(await request<References>({ view: "references", target, kind }));
      setMedia(null);
      setDiaries(null);
    } catch (e) {
      setError(e instanceof Error ? e.message : "Chưa thể cập nhật liên kết.");
    } finally {
      setBusy(false);
    }
  }

  async function loadMedia(query = "") {
    setError("");
    try {
      const response = await fetch(
        "/api/media/picker?" +
          new URLSearchParams(query.trim() ? { q: query.trim() } : {}),
        { cache: "no-store" },
      );
      if (!response.ok) throw new Error();
      const data = (await response.json()) as { media: PickerMedia[] };
      setMedia(data.media);
    } catch {
      setError("Chưa thể tải thư viện Media.");
    }
  }
  async function loadDiaries() {
    setError("");
    try {
      const response = await fetch("/api/diary", { cache: "no-store" });
      if (!response.ok) throw new Error();
      const data = (await response.json()) as {
        entries: { id: string; title: string | null; event_date: string }[];
      };
      setDiaries(
        data.entries.map((d) => ({
          id: d.id,
          title: d.title,
          date: d.event_date,
        })),
      );
    } catch {
      setError("Chưa thể tải nhật ký.");
    }
  }
  return (
    <section aria-label="Nội dung liên kết">
      <h3>Media và nhật ký</h3>
      {error && <p role="alert">{error}</p>}
      <ul>
        {refs?.media.map((m) => (
          <li key={m.id}>
            {m.unavailable ? "Media không khả dụng" : m.title}
            {m.cover && " · Ảnh bìa"}
            {!m.unavailable && m.media && (m.cover || kind === "visit") && (
              <ReferencePreview media={m.media} title={m.title} mime={m.mime} />
            )}
            {canEdit && (
              <>
                {kind === "place" && !m.unavailable && (
                  <button
                    disabled={busy}
                    onClick={() =>
                      void change({ op: "media.cover", usage: m.id })
                    }
                  >
                    Đặt làm bìa
                  </button>
                )}
                <button
                  disabled={busy}
                  onClick={() =>
                    void change({ op: "media.unlink", usage: m.id })
                  }
                >
                  Gỡ Media
                </button>
              </>
            )}
          </li>
        ))}
      </ul>
      {refs?.diaries.map((d) => (
        <p key={d.id}>
          <Link href={"/diary?edit=" + d.id}>{d.title || d.date}</Link>
          {canEdit && (
            <button
              disabled={busy}
              onClick={() => void change({ op: "diary.unlink", diary: d.id })}
            >
              Gỡ nhật ký
            </button>
          )}
        </p>
      ))}
      {canEdit && (
        <>
          <button disabled={busy} onClick={() => void loadMedia()}>
            Chọn Media
          </button>
          {media && (
            <>
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  void loadMedia(
                    String(new FormData(e.currentTarget).get("query") ?? ""),
                  );
                }}
              >
                <label>
                  Tìm Media <input name="query" />
                </label>
                <button>Tìm</button>
              </form>
              <ul>
                {media.map((m) => (
                  <li key={m.id}>
                    <button
                      disabled={busy}
                      onClick={() =>
                        void change({ op: "media.attach", media: m.id })
                      }
                    >
                      {m.title}
                    </button>
                  </li>
                ))}
              </ul>
            </>
          )}
          {kind === "visit" && (
            <>
              <button disabled={busy} onClick={() => void loadDiaries()}>
                Chọn nhật ký
              </button>
              {diaries?.map((d) => (
                <button
                  key={d.id}
                  disabled={busy}
                  onClick={() => void change({ op: "diary.link", diary: d.id })}
                >
                  {d.title || d.date}
                </button>
              ))}
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  const f = new FormData(e.currentTarget);
                  void change({
                    op: "diary.create",
                    date: f.get("date"),
                    title: f.get("title"),
                    body: f.get("body"),
                  });
                }}
              >
                <label>
                  Ngày nhật ký{" "}
                  <input required type="date" name="date" defaultValue={date} />
                </label>
                <label>
                  Tiêu đề nhật ký{" "}
                  <input required name="title" maxLength={200} />
                </label>
                <label>
                  Nội dung nhật ký <textarea name="body" />
                </label>
                <button disabled={busy}>Tạo và liên kết nhật ký</button>
              </form>
            </>
          )}
        </>
      )}
    </section>
  );
}
