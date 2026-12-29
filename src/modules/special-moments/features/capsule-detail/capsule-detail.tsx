"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

type Capsule = {
  title: string;
  content: string | null;
  items?: {
    position: number;
    kind: string;
    text?: string | null;
    link_url?: string | null;
  }[];
  unlock_at?: string;
  timezone?: string;
};

export function CapsuleDetailView({ capsuleId }: { capsuleId: string }) {
  const url = `/api/special-moments/capsules/${encodeURIComponent(capsuleId)}`;
  const [state, setState] = useState<
    "checking" | "ready" | "opening" | "denied" | "retry"
  >("checking");
  const [letter, setLetter] = useState<Capsule | null>(null);
  const [reload, setReload] = useState(0);
  const request = useRef<AbortController | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    request.current = controller;
    void fetch(url, { cache: "no-store", signal: controller.signal })
      .then((response) => {
        if (!controller.signal.aborted)
          setState(
            response.ok
              ? "ready"
              : response.status === 403
                ? "denied"
                : "retry",
          );
      })
      .catch(() => {
        if (!controller.signal.aborted) setState("retry");
      });
    const clear = () => {
      request.current?.abort();
      setLetter(null);
      setState("checking");
    };
    const check = () => {
      clear();
      setReload((value) => value + 1);
    };
    const visibility = () => {
      if (document.hidden) clear();
      else check();
    };
    const pageshow = (e: PageTransitionEvent) => {
      if (e.persisted) check();
    };
    document.addEventListener("visibilitychange", visibility);
    window.addEventListener("pagehide", clear);
    window.addEventListener("pageshow", pageshow);
    window.addEventListener("online", check);
    return () => {
      request.current?.abort();
      document.removeEventListener("visibilitychange", visibility);
      window.removeEventListener("pagehide", clear);
      window.removeEventListener("pageshow", pageshow);
      window.removeEventListener("online", check);
    };
  }, [url, reload]);

  async function open() {
    request.current?.abort();
    const controller = new AbortController();
    request.current = controller;
    setState("opening");
    const read = async (action: "prepare" | "open") => {
      const response = await fetch(url, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ action, confirmed: true }),
        cache: "no-store",
        signal: controller.signal,
      });
      if (!response.ok)
        throw new Error(response.status === 403 ? "denied" : "retry");
      const data = await response.json();
      if (
        !data ||
        typeof data.title !== "string" ||
        (!data.content && !data.items?.length)
      )
        throw new Error("retry");
      return data;
    };
    try {
      const prepared = await read("prepare");
      if (controller.signal.aborted) return;
      const current = await read("open");
      if (!current.opened) throw new Error("retry");
      if (!controller.signal.aborted)
        setLetter({
          ...current,
          unlock_at: prepared.unlock_at,
          timezone: prepared.timezone,
        });
    } catch (error) {
      if (!controller.signal.aborted)
        setState(
          error instanceof Error && error.message === "denied"
            ? "denied"
            : "retry",
        );
    }
  }

  return (
    <main
      className="mx-auto max-w-2xl space-y-5 p-6 [overflow-wrap:anywhere]"
      aria-live="polite"
    >
      <h1 className="text-2xl font-semibold">
        {letter?.title ??
          (state === "denied"
            ? "Khoảnh khắc hiện không khả dụng"
            : state === "retry"
              ? "Chưa tải được nội dung"
              : state === "checking"
                ? "Đang kiểm tra quyền truy cập"
                : "Hộp thời gian đã đến hẹn")}
      </h1>
      {letter ? (
        <div className="space-y-3">
          {letter.unlock_at && (
            <p className="text-sm">
              Đến hẹn từ{" "}
              {new Date(letter.unlock_at).toLocaleString("vi-VN", {
                timeZone: letter.timezone,
              })}{" "}
              · {letter.timezone}
            </p>
          )}
          {letter.content && (
            <p className="whitespace-pre-wrap">{letter.content}</p>
          )}
          {letter.items && letter.items.length > 0 && (
            <ol className="list-decimal space-y-2 pl-5">
              {letter.items.map((item) => (
                <li key={item.position} className="whitespace-pre-wrap">
                  {item.kind === "unavailable" ? (
                    "Một phần nội dung không còn khả dụng."
                  ) : item.kind === "video" ? (
                    <video
                      controls
                      preload="none"
                      aria-label="Video"
                      src={url + "/items/" + item.position}
                    />
                  ) : item.kind === "photo" ? (
                    <a
                      className="underline"
                      href={url + "/items/" + item.position}
                      target="_blank"
                      rel="noreferrer"
                    >
                      Xem ảnh
                    </a>
                  ) : (
                    (item.text ?? item.link_url ?? "")
                  )}
                </li>
              ))}
            </ol>
          )}
          <InteractionPanel
            key={`m09-capsule-${capsuleId}`}
            sourceModule="M08"
            targetType="time_capsule"
            targetId={capsuleId}
            defaultExpanded={false}
          />
        </div>
      ) : state === "ready" || state === "opening" ? (
        <button
          type="button"
          className="rounded-full bg-rose-800 px-5 py-3 text-white"
          disabled={state === "opening"}
          onClick={open}
        >
          {state === "opening" ? "Đang mở…" : "Mở hộp thời gian"}
        </button>
      ) : (
        (state === "retry" || state === "denied") && (
          <button
            className="rounded-full border px-5 py-3"
            onClick={() => {
              setState("checking");
              setReload((value) => value + 1);
            }}
          >
            Thử tải lại
          </button>
        )
      )}
      <Link className="block underline" href="/special-moments">
        Khoảnh khắc của chúng mình
      </Link>
      <a className="block underline" href="/calendar">
        Về lịch
      </a>
    </main>
  );
}
