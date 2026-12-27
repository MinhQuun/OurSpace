"use client";

import { useEffect, useState } from "react";

export function CapsuleDetailView({ capsuleId }: { capsuleId: string }) {
  const url = `/api/special-moments/capsules/${encodeURIComponent(capsuleId)}`;
  const [state, setState] = useState<"checking" | "ready" | "opening" | "denied">("checking");
  const [letter, setLetter] = useState<{
    title: string;
    content: string | null;
    items?: { position: number; kind: string; text?: string | null; link_url?: string | null }[];
  } | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    void fetch(url, { cache: "no-store", signal: controller.signal })
      .then((response) => setState(response.ok ? "ready" : "denied"))
      .catch(() => { if (!controller.signal.aborted) setState("denied"); });
    return () => controller.abort();
  }, [url]);

  async function open() {
    setState("opening");
    try {
      const response = await fetch(url, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ action: "open", confirmed: true }),
        cache: "no-store",
      });
      if (!response.ok) throw new Error();
      setLetter(await response.json());
    } catch {
      setState("denied");
    }
  }

  return (
    <main className="mx-auto max-w-2xl space-y-5 p-6 [overflow-wrap:anywhere]" aria-live="polite">
      <h1 className="text-2xl font-semibold">
        {letter?.title ?? (state === "denied" ? "Khoảnh khắc hiện không khả dụng"
          : state === "checking" ? "Đang kiểm tra quyền truy cập" : "Hộp thời gian đã đến hẹn")}
      </h1>
      {letter ? (
        <div className="space-y-3">
          {letter.content && <p className="whitespace-pre-wrap">{letter.content}</p>}
          {letter.items && letter.items.length > 0 && (
            <ol className="list-decimal space-y-2 pl-5">
              {letter.items.map((item) => (
                <li key={item.position ?? item.text ?? item.link_url} className="whitespace-pre-wrap">
                  {item.kind === "unavailable" ? "Một phần nội dung không còn khả dụng." :
                    item.kind === "video" ? (
                      <video controls preload="none" aria-label="Video" src={url + "/items/" + item.position} />
                    ) : item.kind === "photo" ? (
                      <a className="underline" href={url + "/items/" + item.position} target="_blank" rel="noreferrer">Xem ảnh</a>
                    ) : item.text ?? item.link_url ?? ""}
                </li>
              ))}
            </ol>
          )}
        </div>
      ) : (state === "ready" || state === "opening") && (
        <button type="button" className="rounded-full bg-rose-800 px-5 py-3 text-white"
          disabled={state === "opening"} onClick={open}>
          {state === "opening" ? "Đang mở…" : "Mở hộp thời gian"}
        </button>
      )}
      <a className="block underline" href="/calendar">Về lịch</a>
    </main>
  );
}
