"use client";

import { useEffect, useState } from "react";

type SurpriseDetail = {
  title: string | null;
  content: string | null;
  state: "scheduled" | "revealed" | "cancelled";
  teaser_text: string | null;
  anniversary_date: string | null;
};

export function SurpriseDetailView({ surpriseId }: { surpriseId: string }) {
  const [surprise, setSurprise] = useState<SurpriseDetail | null>(null);
  const [unavailable, setUnavailable] = useState(false);

  useEffect(() => {
    let active = true;
    void fetch(`/api/special-moments/surprises/${encodeURIComponent(surpriseId)}`, {
      cache: "no-store",
      credentials: "same-origin",
    }).then(async (response) => {
      if (!response.ok) {
        if (active) setUnavailable(true);
        return;
      }
      const result = await response.json() as { surprise: SurpriseDetail };
      if (active) setSurprise(result.surprise);
    }).catch(() => {
      if (active) setUnavailable(true);
    });
    return () => { active = false; };
  }, [surpriseId]);

  if (unavailable) return <main className="mx-auto max-w-2xl p-6" aria-live="polite">
    <h1 className="text-2xl font-semibold">Khoảnh khắc hiện không khả dụng</h1>
  </main>;
  if (!surprise) return <main className="mx-auto max-w-2xl p-6" aria-busy="true">
    <h1 className="text-2xl font-semibold">Đang kiểm tra quyền truy cập</h1>
  </main>;
  return <main className="mx-auto max-w-2xl space-y-4 p-6">
    <h1 className="text-2xl font-semibold">{surprise.title ?? "Một lời nhắn dành cho bạn"}</h1>
    {surprise.state === "scheduled" ? (
      <p role="status">{surprise.teaser_text}</p>
    ) : (
      <>
        <p className="whitespace-pre-wrap">{surprise.content}</p>
        {surprise.anniversary_date && <p>Ngày kỷ niệm liên kết: {surprise.anniversary_date}</p>}
        <p className="text-sm text-muted-foreground">Đã mở khóa. Nội dung chưa được đánh dấu là đã mở.</p>
      </>
    )}
  </main>;
}
