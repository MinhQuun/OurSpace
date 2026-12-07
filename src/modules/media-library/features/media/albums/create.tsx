"use client";

import { useRef, useState } from "react";

type Command = { commandId: string; title: string; description: string | null };
export default function AlbumCreate({
  created,
  disabled,
}: {
  created: (id: string) => void;
  disabled: boolean;
}) {
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [pending, setPending] = useState<Command | null>(null);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [error, setError] = useState("");
  const running = useRef(false);
  async function save() {
    if (running.current) return;
    const command = pending ?? {
      commandId: crypto.randomUUID(),
      title: title.trim(),
      description: description || null,
    };
    if (!command.title) {
      setError("Nhập tên album.");
      return;
    }
    if (new TextEncoder().encode(JSON.stringify(command)).byteLength > 4000) {
      setError("Tên và mô tả quá dài. Hãy rút ngắn nội dung.");
      return;
    }
    running.current = true;
    setBusy(true);
    setPending(command);
    setError("");
    setMessage("");
    try {
      const response = await fetch("/api/media/album", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        credentials: "same-origin",
        cache: "no-store",
        body: JSON.stringify(command),
      });
      if (!response.ok) {
        if (response.status === 400) {
          setPending(null);
          setError("Nội dung album không hợp lệ. Hãy kiểm tra lại.");
          return;
        }
        throw new Error("create unavailable");
      }
      const result = (await response.json()) as { id: string };
      if (typeof result.id !== "string") throw new Error("invalid response");
      setPending(null);
      setTitle("");
      setDescription("");
      setMessage("Đã tạo album riêng tư.");
      created(result.id);
    } catch {
      setError(
        "Chưa xác nhận được kết quả. Thử lại cùng yêu cầu để tránh tạo album trùng.",
      );
    } finally {
      running.current = false;
      setBusy(false);
    }
  }
  return (
    <form
      aria-label="Tạo album"
      onSubmit={(event) => {
        event.preventDefault();
        void save();
      }}
    >
      <fieldset disabled={disabled || busy}>
        <legend>Tạo album riêng tư</legend>
        <p>
          Album mới chỉ mình bạn xem được. Album rỗng vẫn được lưu; thêm ảnh sau
          không tự chia sẻ ảnh.
        </p>
        <label>
          Tên album
          <input
            required
            maxLength={200}
            value={title}
            disabled={!!pending}
            onChange={(event) => setTitle(event.target.value)}
          />
        </label>
        <label>
          Mô tả album
          <textarea
            value={description}
            disabled={!!pending}
            onChange={(event) => setDescription(event.target.value)}
          />
        </label>
        <button type="submit">
          {busy
            ? "Đang tạo album…"
            : pending
              ? "Thử lại tạo album"
              : "Tạo album"}
        </button>
      </fieldset>
      {error && <p role="alert">{error}</p>}
      {message && <p>{message}</p>}
    </form>
  );
}
