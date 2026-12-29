"use client";
/* eslint-disable @next/next/no-img-element */

import { useCallback, useEffect, useRef, useState } from "react";
import AlbumTrash from "./trash";
import Link from "next/link";
import MediaExportJobs from "../exports/jobs";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

type Detail = {
  id: string;
  title: string;
  description: string | null;
  version: string;
  can_edit: boolean;
  is_shared: boolean;
  cover_media_id: string | null;
  can_trash: boolean;
};
type Command = { commandId: string; albumId: string; version: string } & (
  | { title: string; description: string | null }
  | { mediaId: string | null }
);
function CoverPreview({ id }: { id: string }) {
  const [failed, setFailed] = useState(false);
  if (failed) return <p>Chưa có bản xem trước bìa khả dụng.</p>;
  // Native authorized same-origin image; never an optimizer or public storage URL.
  return (
    <img
      src={`/api/media/preview/${id}`}
      alt="Ảnh bìa album"
      referrerPolicy="no-referrer"
      style={{
        maxWidth: "100%",
        width: 240,
        maxHeight: 180,
        objectFit: "contain",
      }}
      onError={() => setFailed(true)}
    />
  );
}
export default function AlbumEditor({
  id,
  disabled,
  locked,
  updated,
  orderAccess,
  choices,
  trashed,
}: {
  trashed: () => void;
  id: string;
  disabled: boolean;
  locked: (value: boolean) => void;
  updated: () => void;
  orderAccess: (value: { canEdit: boolean; version: string } | null) => void;
  choices: { id: string; title: string }[];
}) {
  const [detail, setDetail] = useState<Detail | null>(null);
  const [draft, setDraft] = useState<{
    title: string;
    description: string;
    version: string;
  } | null>(null);
  const [pending, setPending] = useState<Command | null>(null);
  const [coverDraft, setCoverDraft] = useState<{
    id: string | null;
    version: string;
  } | null>(null);
  const [busy, setBusy] = useState(false);
  const [trashLocked, setTrashLocked] = useState(false);
  const [conflict, setConflict] = useState(false);
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");
  const reading = useRef<AbortController | null>(null);
  const writing = useRef<AbortController | null>(null);
  const dirty = useRef(false);
  const load = useCallback(async () => {
    reading.current?.abort();
    const controller = new AbortController();
    reading.current = controller;
    setDetail(null);
    orderAccess(null);
    try {
      const response = await fetch(
        `/api/media/album?id=${encodeURIComponent(id)}`,
        {
          cache: "no-store",
          credentials: "same-origin",
          signal: controller.signal,
        },
      );
      if (!response.ok) throw new Error("unavailable");
      const data = (await response.json()) as Detail;
      if (!controller.signal.aborted) {
        setDetail(data);
        orderAccess({ canEdit: data.can_edit, version: data.version });
      }
    } catch {
      if (!controller.signal.aborted)
        setError(
          "Album không còn khả dụng hoặc chưa thể xác minh quyền. Hãy tải lại thông tin.",
        );
    }
  }, [id, orderAccess]);
  useEffect(() => {
    const timer = window.setTimeout(() => void load(), 0);
    const visibility = () => {
      if (document.visibilityState === "hidden") {
        reading.current?.abort();
        setDetail(null);
      } else void load();
    };
    window.addEventListener("pageshow", visibility);
    document.addEventListener("visibilitychange", visibility);
    return () => {
      window.clearTimeout(timer);
      reading.current?.abort();
      writing.current?.abort();
      orderAccess(null);
      window.removeEventListener("pageshow", visibility);
      document.removeEventListener("visibilitychange", visibility);
    };
  }, [load, orderAccess]);
  useEffect(() => {
    dirty.current = !!draft || !!coverDraft || !!pending || trashLocked;
    locked(dirty.current);
    return () => locked(false);
  }, [draft, coverDraft, pending, trashLocked, locked]);
  useEffect(() => {
    const unload = (event: BeforeUnloadEvent) => {
      if (dirty.current) {
        event.preventDefault();
        event.returnValue = "";
      }
    };
    const click = (event: MouseEvent) => {
      if (
        dirty.current &&
        event.target instanceof Element &&
        event.target.closest("a[href]") &&
        !window.confirm(
          "Bỏ bản nháp album chưa lưu hoặc chưa xác minh? Yêu cầu đã gửi có thể đã được lưu.",
        )
      ) {
        event.preventDefault();
        event.stopPropagation();
      }
    };
    window.addEventListener("beforeunload", unload);
    document.addEventListener("click", click, true);
    return () => {
      window.removeEventListener("beforeunload", unload);
      document.removeEventListener("click", click, true);
    };
  }, []);
  async function save() {
    if (
      writing.current ||
      !detail?.can_edit ||
      (!draft && !coverDraft) ||
      conflict
    )
      return;
    const command: Command =
      pending ??
      (coverDraft
        ? {
            commandId: crypto.randomUUID(),
            albumId: id,
            version: coverDraft.version,
            mediaId: coverDraft.id,
          }
        : {
            commandId: crypto.randomUUID(),
            albumId: id,
            version: draft!.version,
            title: draft!.title.trim(),
            description: draft!.description || null,
          });
    if (
      ("title" in command && !command.title) ||
      new TextEncoder().encode(JSON.stringify(command)).byteLength > 4000
    ) {
      setError("Nhập tên album và rút ngắn nội dung nếu quá dài.");
      return;
    }
    const controller = new AbortController();
    writing.current = controller;
    setBusy(true);
    setPending(command);
    setError("");
    setMessage("");
    try {
      const response = await fetch("/api/media/album", {
        method: "mediaId" in command ? "PUT" : "PATCH",
        credentials: "same-origin",
        cache: "no-store",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(command),
        signal: controller.signal,
      });
      if (controller.signal.aborted) return;
      if (response.status === 409) {
        setPending(null);
        setConflict(true);
        setError(
          "Album đã thay đổi. Tải lại bản mới trước khi chỉnh sửa tiếp.",
        );
        return;
      }
      if ([401, 403, 404].includes(response.status)) {
        setPending(null);
        setDetail(null);
        setError("Không còn quyền chỉnh sửa album. Hãy tải lại thông tin.");
        return;
      }
      if (response.status === 400) {
        setPending(null);
        setError("Nội dung album không hợp lệ. Hãy kiểm tra lại.");
        return;
      }
      if (!response.ok) throw new Error("uncertain");
      const result = (await response.json()) as { id: string };
      if (result.id !== id) throw new Error("uncertain");
      setPending(null);
      setDraft(null);
      setCoverDraft(null);
      await load();
      updated();
      setMessage(
        "mediaId" in command ? "Đã lưu bìa album." : "Đã lưu thông tin album.",
      );
    } catch {
      if (!controller.signal.aborted)
        setError("Chưa xác nhận được kết quả. Thử lại sẽ gửi đúng yêu cầu cũ.");
    } finally {
      if (!controller.signal.aborted) {
        writing.current = null;
        setBusy(false);
      }
    }
  }
  function reload() {
    if (
      dirty.current &&
      !window.confirm(
        "Bỏ bản nháp album chưa lưu hoặc chưa xác minh? Yêu cầu đã gửi có thể đã được lưu.",
      )
    )
      return;
    setDraft(null);
    setCoverDraft(null);
    setPending(null);
    setConflict(false);
    setError("");
    setMessage("");
    void load();
  }
  return (
    <section aria-label="Thông tin album">
      <h2>Thông tin album</h2>
      {detail && (
        <>
          <p>{detail.is_shared ? "Album đã chia sẻ" : "Album riêng tư"}</p>
          <Link href={`/account/permissions/${id}`}>Quản lý quyền album</Link>
          <p>
            <a
              href={`/api/media/export/album-metadata?albumId=${encodeURIComponent(id)}`}
              download
            >
              Tải metadata album (JSON)
            </a>
          </p>
          <p>Gói metadata không chứa ảnh gốc, GPS hoặc đường dẫn lưu trữ.</p>
          <MediaExportJobs albumId={id} />
          <p>
            Quyền album và quyền ảnh/video độc lập. Chia sẻ album không tự chia
            sẻ media riêng tư bên trong.
          </p>
          <form
            aria-label="Sửa album"
            onSubmit={(event) => {
              event.preventDefault();
              void save();
            }}
          >
            <fieldset
              disabled={
                disabled ||
                busy ||
                trashLocked ||
                !detail.can_edit ||
                conflict ||
                !!coverDraft
              }
            >
              <label>
                Tên album đang chọn
                <input
                  maxLength={200}
                  required
                  disabled={!!pending}
                  value={draft?.title ?? detail.title}
                  onChange={(event) =>
                    setDraft({
                      title: event.target.value,
                      description:
                        draft?.description ?? detail.description ?? "",
                      version: draft?.version ?? detail.version,
                    })
                  }
                />
              </label>
              <label>
                Mô tả album đang chọn
                <textarea
                  disabled={!!pending}
                  value={draft?.description ?? detail.description ?? ""}
                  onChange={(event) =>
                    setDraft({
                      title: draft?.title ?? detail.title,
                      description: event.target.value,
                      version: draft?.version ?? detail.version,
                    })
                  }
                />
              </label>
              {detail.can_edit && (
                <button type="submit" disabled={!draft}>
                  {busy
                    ? "Đang lưu album…"
                    : pending
                      ? "Thử lại lưu album"
                      : "Lưu thông tin album"}
                </button>
              )}
            </fieldset>
            {!detail.can_edit && (
              <p>Bạn chỉ có thể xem thông tin album lúc này.</p>
            )}
          </form>
          {detail.cover_media_id ? (
            <CoverPreview
              key={detail.cover_media_id}
              id={detail.cover_media_id}
            />
          ) : (
            <p>Bìa mặc định</p>
          )}
          <fieldset
            disabled={
              disabled ||
              busy ||
              trashLocked ||
              !detail.can_edit ||
              conflict ||
              !!draft
            }
          >
            <legend>Bìa album</legend>
            <p>
              Chọn media trong kết quả đang hiển thị. Tải thêm media trong album
              để có thêm lựa chọn. Chọn bìa không tự chia sẻ media.
            </p>
            <label>
              Media làm bìa
              <select
                aria-label="Media làm bìa"
                disabled={!!pending}
                value={
                  coverDraft
                    ? (coverDraft.id ?? "")
                    : (detail.cover_media_id ?? "")
                }
                onChange={(event) =>
                  setCoverDraft({
                    id: event.target.value || null,
                    version: coverDraft?.version ?? detail.version,
                  })
                }
              >
                <option value="">Bìa mặc định</option>
                {detail.cover_media_id &&
                  !choices.some(
                    (item) => item.id === detail.cover_media_id,
                  ) && (
                    <option value={detail.cover_media_id}>Bìa hiện tại</option>
                  )}
                {choices.map((item) => (
                  <option key={item.id} value={item.id}>
                    {item.title}
                  </option>
                ))}
              </select>
            </label>
            {detail.can_edit && (
              <button
                type="button"
                disabled={!coverDraft}
                onClick={() => void save()}
              >
                {busy
                  ? "Đang lưu album…"
                  : pending
                    ? "Thử lại lưu bìa"
                    : "Lưu bìa album"}
              </button>
            )}
          </fieldset>
        </>
      )}
      {!detail && (
        <p>Thông tin album đang được ẩn cho đến khi xác minh quyền.</p>
      )}
      <AlbumTrash
        id={id}
        version={detail?.version ?? null}
        allowed={detail?.can_trash ?? false}
        disabled={
          disabled || busy || !!draft || !!coverDraft || !!pending || conflict
        }
        locked={setTrashLocked}
        trashed={trashed}
        invalidated={() => void load()}
      />
      <button
        type="button"
        disabled={busy || disabled || trashLocked}
        onClick={reload}
      >
        Tải lại thông tin album
      </button>
      {detail && (
        <InteractionPanel
          key={`m09-album-${detail.id}`}
          sourceModule="M02"
          targetType="album"
          targetId={detail.id}
          defaultExpanded={false}
        />
      )}
      {error && <p role="alert">{error}</p>}
      {message && <p role="status">{message}</p>}
    </section>
  );
}
