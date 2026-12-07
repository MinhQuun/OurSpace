"use client";

import { useCallback, useEffect, useRef, useState } from "react";

type Choice = { id: string; title: string; is_shared: boolean };
type Mode = "private" | "share_existing" | "shared_copy";
type Command = {
  method: "POST" | "DELETE";
  body: {
    commandId: string;
    albumId: string;
    mediaId: string;
    mode?: Mode;
    sourceVersion?: string | null;
    confirmed?: true;
    canDownload?: boolean;
  };
};
export default function AlbumMembership({
  mediaId,
  initialSharingVersion,
  dirtyChanged,
  denied,
}: {
  mediaId: string;
  initialSharingVersion: string | null;
  dirtyChanged: (dirty: boolean) => void;
  denied: () => void;
}) {
  const [choices, setChoices] = useState<Choice[]>([]);
  const [cursor, setCursor] = useState<string | null>(null);
  const [album, setAlbum] = useState("");
  const [mode, setMode] = useState<Mode>("private");
  const [canDownload, setCanDownload] = useState(false);
  const [sharingVersion, setSharingVersion] = useState(initialSharingVersion);
  const [confirmed, setConfirmed] = useState(false);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [pending, setPending] = useState<Command | null>(null);
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");
  const choicesRequest = useRef<AbortController | null>(null);
  const mutation = useRef<AbortController | null>(null);
  const load = useCallback(
    async (after: string | null = null) => {
      choicesRequest.current?.abort();
      const request = new AbortController();
      choicesRequest.current = request;
      setLoading(true);
      setError("");
      setConfirmed(false);
      setMode("private");
      setCanDownload(false);
      if (!after) {
        setChoices([]);
        setCursor(null);
      }
      try {
        const response = await fetch(
          `/api/media/album?editable=true${after ? `&after=${encodeURIComponent(after)}` : ""}`,
          {
            cache: "no-store",
            credentials: "same-origin",
            signal: request.signal,
          },
        );
        if (!response.ok) throw new Error();
        const data = (await response.json()) as {
          albums: Choice[];
          nextCursor: string | null;
        };
        const detailResponse = await fetch(`/api/media/detail/${mediaId}`, {
          cache: "no-store",
          credentials: "same-origin",
          signal: request.signal,
        });
        if (!detailResponse.ok) throw new Error();
        const detail = await detailResponse.json();
        if (!request.signal.aborted)
          setSharingVersion(detail.media.sharingVersion);
        if (!request.signal.aborted) {
          setChoices((old) =>
            after
              ? [
                  ...old,
                  ...data.albums.filter(
                    (item) => !old.some((prior) => prior.id === item.id),
                  ),
                ]
              : data.albums,
          );
          setCursor(data.nextCursor);
        }
      } catch {
        if (!request.signal.aborted) {
          setChoices([]);
          setCursor(null);
          setError("Không tải được album có quyền chỉnh sửa.");
        }
      } finally {
        if (!request.signal.aborted) setLoading(false);
      }
    },
    [mediaId],
  );
  useEffect(() => {
    const timer = window.setTimeout(() => void load(), 0);
    const visibility = () => {
      if (document.visibilityState === "hidden") {
        choicesRequest.current?.abort();
        setChoices([]);
        setCursor(null);
        setConfirmed(false);
        setLoading(true);
      } else void load();
    };
    window.addEventListener("pageshow", visibility);
    document.addEventListener("visibilitychange", visibility);
    return () => {
      window.clearTimeout(timer);
      choicesRequest.current?.abort();
      mutation.current?.abort();
      window.removeEventListener("pageshow", visibility);
      document.removeEventListener("visibilitychange", visibility);
    };
  }, [load]);
  useEffect(() => {
    dirtyChanged(!!pending || busy);
    return () => dirtyChanged(false);
  }, [pending, busy, dirtyChanged]);
  async function save(method: "POST" | "DELETE") {
    if (mutation.current) return;
    if (!pending && (!confirmed || !choices.some((item) => item.id === album)))
      return;
    if (
      !pending &&
      method === "POST" &&
      mode !== "private" &&
      (!sharingVersion ||
        !choices.some((item) => item.id === album && item.is_shared))
    )
      return;
    const command: Command = pending ?? {
      method,
      body: {
        commandId: crypto.randomUUID(),
        albumId: album,
        mediaId,
        ...(method === "POST"
          ? {
              mode,
              sourceVersion: mode === "private" ? null : sharingVersion,
              canDownload: mode === "private" ? false : canDownload,
              confirmed: true as const,
            }
          : {}),
      },
    };
    const request = new AbortController();
    mutation.current = request;
    setPending(command);
    setBusy(true);
    setError("");
    setMessage("");
    try {
      const response = await fetch("/api/media/album/media", {
        method: command.method,
        headers: { "Content-Type": "application/json" },
        credentials: "same-origin",
        body: JSON.stringify(command.body),
        signal: request.signal,
      });
      if (request.signal.aborted) return;
      if (response.status === 401) {
        denied();
        return;
      }
      if ([400, 403, 404].includes(response.status)) {
        setPending(null);
        setChoices([]);
        setCursor(null);
        setConfirmed(false);
        setError(
          "Không thể cập nhật album. Hãy làm mới quyền và lựa chọn lại.",
        );
        return;
      }
      if (response.status === 409) {
        setPending(null);
        await load();
        setError(
          "Quyền hoặc dữ liệu nguồn đã thay đổi. Hãy chọn lại và xác nhận trước khi gửi.",
        );
        return;
      }
      if (!response.ok) throw new Error();
      if (command.body.mode && command.body.mode !== "private") await load();
      setPending(null);
      setConfirmed(false);
      setMessage(
        command.method === "POST"
          ? command.body.mode === "shared_copy"
            ? "Đã tạo bản sao chia sẻ trong album; quyền ảnh gốc được giữ nguyên."
            : command.body.mode === "share_existing"
              ? "Đã chia sẻ ảnh hiện có và thêm vào album."
              : "Đã thêm ảnh vào album; quyền của ảnh được giữ nguyên."
          : "Đã gỡ ảnh khỏi album; ảnh gốc và các album khác được giữ nguyên.",
      );
    } catch {
      if (!request.signal.aborted)
        setError(
          "Chưa xác nhận được kết quả. Thử lại sẽ gửi đúng thao tác cũ.",
        );
    } finally {
      mutation.current = null;
      if (!request.signal.aborted) setBusy(false);
    }
  }
  return (
    <details>
      <summary>Sắp xếp vào album</summary>
      <fieldset disabled={busy}>
        <legend>Album đích</legend>
        <select
          aria-label="Album đích"
          value={album}
          disabled={!!pending || loading}
          onChange={(event) => {
            setAlbum(event.target.value);
            setMode("private");
            setConfirmed(false);
            setMessage("");
          }}
        >
          <option value="">Chọn album có quyền chỉnh sửa</option>
          {album && !choices.some((item) => item.id === album) && (
            <option value={album}>Album đã chọn (chưa xác minh lại)</option>
          )}
          {choices.map((item) => (
            <option key={item.id} value={item.id}>
              {item.title} — {item.is_shared ? "Chia sẻ" : "Riêng tư"}
            </option>
          ))}
        </select>
        <button type="button" disabled={loading} onClick={() => void load()}>
          Làm mới album đích
        </button>
        {cursor && (
          <button
            type="button"
            disabled={loading}
            onClick={() => void load(cursor)}
          >
            Tải thêm album đích
          </button>
        )}
        {choices.some((item) => item.id === album && item.is_shared) &&
          sharingVersion !== null && (
            <label>
              Cách thêm vào album chia sẻ
              <select
                aria-label="Cách thêm vào album chia sẻ"
                value={mode}
                disabled={!!pending || loading}
                onChange={(event) => {
                  setMode(event.target.value as Mode);
                  if (event.target.value === "private") setCanDownload(false);
                  setConfirmed(false);
                }}
              >
                <option value="private">
                  Keep Private — Giữ nguyên quyền ảnh
                </option>
                <option value="share_existing">
                  Share Existing — Chia sẻ ảnh hiện có
                </option>
                <option value="shared_copy">
                  Create Shared Copy — Tạo bản sao chia sẻ
                </option>
              </select>
            </label>
          )}
        {mode !== "private" && (
          <label>
            <input
              type="checkbox"
              aria-label="Cho phép tải file gốc"
              checked={canDownload}
              disabled={!!pending || loading}
              onChange={(event) => {
                setCanDownload(event.target.checked);
                setConfirmed(false);
              }}
            />
            Cho phép người kia tải file gốc (có thể chứa EXIF/GPS)
          </label>
        )}
        <p>
          {mode === "shared_copy"
            ? "Tạo ảnh logic độc lập được chia sẻ với người còn lại trong album. Ảnh gốc giữ nguyên quyền và vòng đời riêng."
            : mode === "share_existing"
              ? "Người còn lại được xem cùng ảnh gốc, kể cả khi ảnh được dùng ở nơi khác. Không tạo bản sao."
              : "Thêm vào album không chia sẻ ảnh. Người khác chỉ thấy ảnh nếu đã có quyền riêng trên ảnh."}{" "}
          Gỡ khỏi album không xóa ảnh hoặc thu hồi quyền chia sẻ.
        </p>
        <label>
          <input
            type="checkbox"
            aria-label="Xác nhận lựa chọn chia sẻ"
            checked={confirmed}
            disabled={!!pending || loading}
            onChange={(event) => setConfirmed(event.target.checked)}
          />
          {mode === "private"
            ? "Tôi xác nhận giữ nguyên quyền của ảnh khi thêm hoặc gỡ khỏi album."
            : "Tôi đã hiểu phạm vi chia sẻ và xác nhận lựa chọn này."}
        </label>
        {pending ? (
          <button type="button" onClick={() => void save(pending.method)}>
            Thử lại thao tác album
          </button>
        ) : (
          <>
            <button
              type="button"
              disabled={
                !confirmed ||
                !choices.some((item) => item.id === album) ||
                loading
              }
              onClick={() => void save("POST")}
            >
              Thêm ảnh vào album
            </button>
            <button
              type="button"
              disabled={
                !confirmed ||
                !choices.some((item) => item.id === album) ||
                loading
              }
              onClick={() => void save("DELETE")}
            >
              Gỡ ảnh khỏi album
            </button>
          </>
        )}
      </fieldset>
      {loading && <p>Đang tải album đích…</p>}
      {error && <p role="alert">{error}</p>}
      {message && <p>{message}</p>}
    </details>
  );
}
