"use client";

import { useEffect, useRef, useState } from "react";

type Command = {
  commandId: string;
  albumId: string;
  version: string;
  confirmed: true;
};
export default function AlbumTrash({
  id,
  version,
  allowed,
  disabled,
  locked,
  trashed,
  invalidated,
}: {
  invalidated: () => void;
  id: string;
  version: string | null;
  allowed: boolean;
  disabled: boolean;
  locked: (value: boolean) => void;
  trashed: () => void;
}) {
  const [confirmed, setConfirmed] = useState<string | null>(null);
  const [pending, setPending] = useState<Command | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const running = useRef<AbortController | null>(null);
  useEffect(() => {
    locked(confirmed !== null || !!pending);
    return () => locked(false);
  }, [confirmed, pending, locked]);
  useEffect(() => () => running.current?.abort(), []);
  async function remove() {
    if (
      running.current ||
      disabled ||
      (!pending && (!allowed || !version || !confirmed))
    )
      return;
    const command = pending ?? {
      commandId: crypto.randomUUID(),
      albumId: id,
      version: confirmed!,
      confirmed: true as const,
    };
    const controller = new AbortController();
    running.current = controller;
    setBusy(true);
    setPending(command);
    setError("");
    try {
      const response = await fetch("/api/media/album", {
        method: "DELETE",
        credentials: "same-origin",
        cache: "no-store",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(command),
        signal: controller.signal,
      });
      if (controller.signal.aborted) return;
      if ([400, 401, 403, 404, 409].includes(response.status)) {
        setPending(null);
        setConfirmed(null);
        setError(
          "Album hoặc quyền đã thay đổi. Kiểm tra thông tin vừa tải lại trước khi xác nhận.",
        );
        invalidated();
        return;
      }
      if (!response.ok) throw new Error("uncertain");
      const result = (await response.json()) as { id: string };
      if (typeof result.id !== "string" || !/^[0-9a-f-]{36}$/i.test(result.id))
        throw new Error("uncertain");
      setPending(null);
      setConfirmed(null);
      trashed();
    } catch {
      if (!controller.signal.aborted)
        setError(
          "Chưa xác nhận được kết quả xóa album. Thử lại sẽ gửi đúng yêu cầu cũ.",
        );
    } finally {
      if (!controller.signal.aborted) {
        running.current = null;
        setBusy(false);
      }
    }
  }
  if (!allowed && !pending)
    return (
      <>
        {error && <p role="alert">{error}</p>}
        {confirmed && (
          <button type="button" onClick={() => setConfirmed(null)}>
            Hủy xác nhận xóa album
          </button>
        )}
      </>
    );
  return (
    <fieldset disabled={disabled || busy}>
      <legend>Đưa album vào thùng rác</legend>
      <p>
        Chỉ xóa album, không xóa ảnh/video gốc. Có thể khôi phục album trong
        thùng rác trong 30 ngày.
      </p>
      <label>
        <input
          type="checkbox"
          checked={confirmed !== null}
          disabled={!!pending}
          onChange={(event) =>
            setConfirmed(event.target.checked ? version : null)
          }
        />
        Tôi xác nhận đưa album vào thùng rác và giữ nguyên ảnh/video gốc.
      </label>
      <button
        type="button"
        disabled={!confirmed && !pending}
        onClick={() => void remove()}
      >
        {busy ? "Đang xóa album…" : pending ? "Thử lại xóa album" : "Xóa album"}
      </button>
      {error && <p role="alert">{error}</p>}
    </fieldset>
  );
}
