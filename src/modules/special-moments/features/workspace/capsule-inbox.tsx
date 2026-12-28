import Link from "next/link";
import { useEffect, useState } from "react";
import { call, list, useCommand, type Row } from "./workspace-client";

const endpoint = "/api/special-moments/capsule-builder";
const filters = [
  ["own", "Hộp của bạn"],
  ["received", "Đã nhận"],
  ["opened", "Đã mở"],
  ["archived", "Đã lưu trữ"],
  ["cancel", "Quản lý hủy hộp"],
] as const;
export type CapsuleView = (typeof filters)[number][0];
const button = "rounded-full border px-4 py-2 text-sm disabled:opacity-50";

export function CapsuleFilters({
  view,
  select,
}: {
  view: CapsuleView;
  select: (v: CapsuleView) => void;
}) {
  return (
    <div
      className="flex flex-wrap gap-2"
      role="group"
      aria-label="Lọc hộp thời gian"
    >
      {filters.map(([value, label]) => (
        <button
          key={value}
          type="button"
          className={
            button + " aria-pressed:bg-rose-800 aria-pressed:text-white"
          }
          aria-pressed={view === value}
          onClick={() => select(value)}
        >
          {label}
        </button>
      ))}
    </div>
  );
}

function Countdown({ seconds }: { seconds: number }) {
  const [elapsed, setElapsed] = useState(0);
  useEffect(() => {
    const start = performance.now();
    const timer = window.setInterval(() => {
      const passed = Math.floor((performance.now() - start) / 1000);
      setElapsed(passed);
      if (passed >= seconds) window.clearInterval(timer);
    }, 1000);
    return () => window.clearInterval(timer);
  }, [seconds]);
  const remaining = Math.max(0, seconds - elapsed);
  const days = Math.floor(remaining / 86400);
  const time = [
    Math.floor(remaining / 3600) % 24,
    Math.floor(remaining / 60) % 60,
    remaining % 60,
  ]
    .map((n) => String(n).padStart(2, "0"))
    .join(":");
  return (
    <p className="tabular-nums text-rose-900">
      {remaining > 0
        ? "Còn " + (days ? days + " ngày " : "") + time
        : "Hãy kiểm tra lại giờ mở với máy chủ."}
    </p>
  );
}

export function CapsuleInbox({ view }: { view: CapsuleView }) {
  const [cards, setCards] = useState<Row[] | null>(null);
  const [revision, setRevision] = useState(0);
  const [result, setResult] = useState("");
  const [message, setMessage] = useState("");
  const [busy, setBusy] = useState(false);
  const command = useCommand();
  const refresh = () => {
    setCards(null);
    setMessage("");
    setResult("");
    setRevision((n) => n + 1);
  };
  useEffect(() => {
    let active = true;
    const clear = () => {
      active = false;
      setCards(null);
    };
    const visibility = () => {
      if (document.hidden) clear();
      else refresh();
    };
    const restore = (event: PageTransitionEvent) => {
      if (event.persisted) refresh();
    };
    window.addEventListener("pagehide", clear);
    window.addEventListener("pageshow", restore);
    window.addEventListener("online", refresh);
    document.addEventListener("visibilitychange", visibility);
    if (!document.hidden)
      void call(endpoint + (view === "cancel" ? "?cancellation=1" : "?inbox=1"))
        .then((data) => {
          if (!Array.isArray(data.cards)) throw new Error();
          if (active) setCards(list(data.cards));
        })
        .catch(() => {
          if (active)
            setMessage("Chưa xác minh được quyền xem. Hãy kiểm tra lại.");
        });
    return () => {
      active = false;
      window.removeEventListener("pagehide", clear);
      window.removeEventListener("pageshow", restore);
      window.removeEventListener("online", refresh);
      document.removeEventListener("visibilitychange", visibility);
    };
  }, [revision, view]);

  async function archive(id: string) {
    setBusy(true);
    try {
      await command(endpoint, { action: "archive", id });
      refresh();
    } catch {
      setCards(null);
      setMessage("Chưa xác nhận được kết quả lưu trữ. Hãy kiểm tra lại.");
    } finally {
      setBusy(false);
    }
  }
  async function decide(card: Row, approve: boolean) {
    setBusy(true);
    setResult("");
    try {
      const receipt = await command(endpoint, {
        action: "decideCancellation",
        id: card.id,
        space: card.space,
        revision: Number(card.revision),
        requestId: card.request_id,
        approve,
        confirmed: true,
      });
      if (!receipt.recorded) throw new Error();
      refresh();
      setResult(
        receipt.replayed
          ? "Đã nhận yêu cầu trước đó. Hãy xem trạng thái hiện tại."
          : receipt.cancelled
            ? "Đã hủy hộp thời gian."
            : receipt.kept
              ? "Đã giữ nguyên hộp."
              : "Đang chờ người đồng sáng tác xác nhận.",
      );
    } catch {
      setCards(null);
      setMessage(
        "Chưa xác nhận được kết quả. Kiểm tra lại trước khi tiếp tục.",
      );
    } finally {
      setBusy(false);
    }
  }
  const heading =
    view === "cancel" ? "Hủy hộp trước giờ mở" : "Hộp dành cho bạn";
  const shown =
    view === "cancel"
      ? cards
      : cards?.filter((card) =>
          view === "received"
            ? card.status !== "archived"
            : card.status === view,
        );
  return (
    <section className="space-y-4" aria-label={heading}>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 className="font-semibold">{heading}</h2>
        <button
          type="button"
          className={button}
          disabled={busy}
          onClick={refresh}
        >
          Kiểm tra lại
        </button>
      </div>
      {result && <p role="status">{result}</p>}
      {!cards && <p role="status">{message || "Đang kiểm tra quyền xem…"}</p>}
      {shown?.length === 0 && <p>Chưa có hộp nào trong mục này.</p>}
      <div className="grid gap-3 md:grid-cols-2">
        {shown?.map((card, index) => {
          const instant = new Date(String(card.unlock_at));
          return (
            <article
              key={String(card.id ?? index)}
              className="min-w-0 space-y-3 rounded-2xl border bg-white p-4 [overflow-wrap:anywhere]"
            >
              <h3 className="font-semibold">
                {String(
                  card.title ??
                    (card.status === "countdown"
                      ? "Hộp đang đếm ngược"
                      : "Hộp đã đến hẹn"),
                )}
              </h3>
              <p className="text-sm">
                Giờ mở ·{" "}
                <time dateTime={instant.toISOString()}>
                  {instant.toLocaleString("vi-VN", { timeZone: "UTC" })} UTC
                </time>
              </p>
              {view === "cancel" ? (
                <fieldset disabled={busy} className="space-y-3 text-sm">
                  <legend>Bản niêm phong v{String(card.revision)}</legend>
                  <p>
                    Hủy sẽ dừng mở hộp và thông báo. Tệp gốc được giữ nguyên.
                    Yêu cầu xóa dữ liệu cá nhân được xử lý riêng.
                  </p>
                  {Boolean(card.joint) && (
                    <p>
                      Hộp chung chỉ bị hủy khi cả hai cùng đồng ý. Khi chưa đủ
                      xác nhận, lịch mở vẫn được giữ.
                    </p>
                  )}
                  {Boolean(card.mine && card.request_id) ? (
                    <p>Đang chờ xác nhận của người đồng sáng tác.</p>
                  ) : (
                    <details>
                      <summary className="cursor-pointer py-2 font-medium text-rose-900">
                        {!card.mine
                          ? "Xem yêu cầu hủy"
                          : card.joint
                            ? "Đề nghị hủy"
                            : "Hủy hộp"}
                      </summary>
                      <button
                        className={button + " bg-rose-800 text-white"}
                        onClick={() => void decide(card, true)}
                      >
                        {card.mine && card.joint
                          ? "Gửi đề nghị hủy"
                          : "Xác nhận hủy hộp"}
                      </button>
                    </details>
                  )}
                  {Boolean(card.request_id) && (
                    <button
                      className={button}
                      onClick={() => void decide(card, false)}
                    >
                      {card.mine ? "Rút đề nghị" : "Không đồng ý, giữ hộp"}
                    </button>
                  )}
                </fieldset>
              ) : card.status === "countdown" ? (
                <Countdown seconds={Number(card.seconds)} />
              ) : (
                <div className="flex flex-wrap items-center gap-3">
                  <Link
                    prefetch={false}
                    className="py-2 font-medium text-rose-900 underline"
                    href={"/special-moments/capsules/" + card.id}
                  >
                    {card.status === "available"
                      ? "Đến trang mở hộp"
                      : "Xem lại hộp"}
                  </Link>
                  {card.status === "opened" && (
                    <button
                      type="button"
                      className={button}
                      disabled={busy}
                      onClick={() => void archive(String(card.id))}
                    >
                      Lưu trữ cho riêng tôi
                    </button>
                  )}
                </div>
              )}
            </article>
          );
        })}
      </div>
    </section>
  );
}
