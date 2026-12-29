"use client";

import { StoryLinks } from "./story-links";
import Link from "next/link";
import { useEffect, useState } from "react";
import { type Row, useCommand } from "./workspace-client";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

// Following a notice, loading a preview or prefetching the page must not mark it read.
export function LetterReader({ letterId }: { letterId: string }) {
  const command = useCommand();
  const [item, setItem] = useState<Row | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  useEffect(() => {
    const clear = () => setItem(null);
    window.addEventListener("pagehide", clear);
    return () => window.removeEventListener("pagehide", clear);
  }, []);
  async function open() {
    setBusy(true);
    setItem(null);
    setError("");
    try {
      const response = await command("/api/special-moments/letters", {
        action: "open",
        id: letterId,
      });
      setItem(response.letter as Row);
    } catch (e) {
      setError(
        e instanceof Error && ["denied", "invalid_input"].includes(e.message)
          ? "Không thể mở nội dung này."
          : "Chưa xác nhận được kết quả. Hãy kiểm tra kết nối rồi thử lại.",
      );
    } finally {
      setBusy(false);
    }
  }
  return (
    <main className="mx-auto min-h-screen max-w-2xl space-y-6 px-5 py-10 text-neutral-900">
      <Link href="/special-moments" className="underline">
        Về Khoảnh khắc
      </Link>
      <article className="space-y-5 break-words rounded-2xl border border-rose-100 bg-rose-50/60 p-6">
        <h1 className="text-2xl font-semibold">
          {item ? String(item.title) : "Thư riêng"}
        </h1>
        {item ? (
          <>
            <p className="text-sm">
              Người ấy ·{" "}
              {new Date(String(item.delivered_at)).toLocaleString("vi-VN")}
            </p>
            <p className="whitespace-pre-wrap">{String(item.body)}</p>
            <StoryLinks
              story={item}
              type="letter"
              canManage={false}
              busy={busy}
            />
            <button
              type="button"
              className="py-3 underline"
              onClick={() => setItem(null)}
            >
              Đóng thư
            </button>
            <InteractionPanel
              key={`m09-letter-${letterId}`}
              sourceModule="M08"
              targetType="letter"
              targetId={letterId}
              defaultExpanded={false}
            />
          </>
        ) : (
          <button
            type="button"
            disabled={busy}
            onClick={() => void open()}
            className="rounded-lg bg-rose-800 px-4 py-3 text-white"
          >
            {busy ? "Đang mở…" : "Mở thư"}
          </button>
        )}
        {error && <p role="alert">{error}</p>}
      </article>
    </main>
  );
}
