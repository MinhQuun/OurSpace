"use client";

import { useState } from "react";
import { request } from "../client";

export function TrashAction({
  target,
  kind,
  onConfirm,
}: {
  target: string;
  kind: "place" | "visit";
  onConfirm: () => Promise<unknown>;
}) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  async function trash() {
    if (busy) return;
    setBusy(true);
    setError("");
    try {
      const impact = await request<Record<string, number>>({
        view: "trash_impact",
        target,
        kind,
      });
      const labels: Record<string, string> = {
        visits: "lần ghé",
        plans: "kế hoạch",
        collections: "bộ sưu tập",
        media: "Media",
        diaries: "nhật ký",
        trips: "chuyến đi",
        expenses: "chi phí",
      };
      const links = Object.entries(impact)
        .filter(([, n]) => n > 0)
        .map(([k, n]) => n + " " + labels[k])
        .join(", ");
      if (
        confirm(
          "Chuyển vào thùng rác trong 30 ngày? " +
            (links ? "Liên kết được phép xem: " + links + ". " : "") +
            "Nội dung liên kết độc lập sẽ được giữ nguyên.",
        )
      )
        await onConfirm();
    } catch (e) {
      setError(e instanceof Error ? e.message : "Chưa thể kiểm tra liên kết.");
    } finally {
      setBusy(false);
    }
  }
  return (
    <>
      <button disabled={busy} onClick={() => void trash()}>
        {kind === "place" ? "Xóa địa điểm" : "Xóa lần ghé"}
      </button>
      {error && <p role="alert">{error}</p>}
    </>
  );
}
