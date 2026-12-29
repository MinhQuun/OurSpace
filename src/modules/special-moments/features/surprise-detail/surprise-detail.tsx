"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { call, useCommand, type Row } from "../workspace/workspace-client";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

export function SurpriseDetailView({ surpriseId }: { surpriseId: string }) {
  const [item, setItem] = useState<Row | null>(null);
  const [unavailable, setUnavailable] = useState(false);
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  const command = useCommand();
  const api = "/api/special-moments/surprises";
  useEffect(() => {
    let active = true;
    let serial = 0;
    const refresh = () => {
      const id = ++serial;
      void call(api + "/" + encodeURIComponent(surpriseId))
        .then((data) => {
          if (active && id === serial) {
            setItem(data.surprise as Row);
            setUnavailable(false);
          }
        })
        .catch(() => {
          if (active && id === serial) {
            setItem(null);
            setUnavailable(true);
          }
        });
    };
    refresh();
    window.addEventListener("focus", refresh);
    window.addEventListener("online", refresh);
    return () => {
      active = false;
      window.removeEventListener("focus", refresh);
      window.removeEventListener("online", refresh);
    };
  }, [surpriseId]);
  async function opened() {
    setBusy(true);
    setFailed(false);
    try {
      await command(api, { action: "open", id: surpriseId });
      setItem((prev) => prev && { ...prev, opened: true });
    } catch (error) {
      if (error instanceof Error && error.message === "denied") {
        setItem(null);
        setUnavailable(true);
      } else setFailed(true);
    } finally {
      setBusy(false);
    }
  }
  if (unavailable)
    return (
      <main className="mx-auto max-w-2xl space-y-4 p-6">
        <h1 className="text-2xl font-semibold">
          Khoảnh khắc hiện không khả dụng
        </h1>
        <button
          type="button"
          className="py-3 underline"
          onClick={() => window.location.reload()}
        >
          Thử lại
        </button>
      </main>
    );
  if (!item)
    return (
      <main className="mx-auto max-w-2xl p-6" aria-busy="true">
        <h1 className="text-2xl font-semibold">Đang kiểm tra quyền truy cập</h1>
      </main>
    );
  return (
    <main className="mx-auto max-w-2xl space-y-4 break-words p-6">
      <Link href="/special-moments" className="underline">
        Về Khoảnh khắc
      </Link>
      <h1 className="text-2xl font-semibold">
        {String(item.title ?? "Một lời nhắn dành cho bạn")}
      </h1>
      {item.state === "scheduled" && !item.owner ? (
        <p role="status">{String(item.teaser_text)}</p>
      ) : (
        <>
          <p className="whitespace-pre-wrap">{String(item.content ?? "")}</p>
          {!!item.anniversary_date && (
            <p>Ngày kỷ niệm liên kết · {String(item.anniversary_date)}</p>
          )}
          {!item.owner &&
            item.state === "revealed" &&
            (item.opened ? (
              <p role="status">Đã xem bất ngờ.</p>
            ) : (
              <button
                type="button"
                disabled={busy}
                className="rounded-lg bg-rose-800 px-4 py-3 text-white"
                onClick={() => void opened()}
              >
                Đánh dấu đã xem
              </button>
            ))}
          {failed && (
            <p role="alert">Chưa xác nhận được kết quả. Vui lòng thử lại.</p>
          )}
          {item.state === "revealed" && (
            <InteractionPanel
              key={`m09-surprise-${surpriseId}`}
              sourceModule="M08"
              targetType="surprise"
              targetId={surpriseId}
              defaultExpanded={false}
            />
          )}
        </>
      )}
    </main>
  );
}
