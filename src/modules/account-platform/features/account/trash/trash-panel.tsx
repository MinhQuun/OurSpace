"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import Link from "next/link";
import { canRequestPurge } from "@/modules/account-platform/trash/eligibility";

type TrashedItem = {
  id: string;
  source_module: string;
  source_type: string;
  source_id: string;
  title_key: string;
  trashed_at: string;
  expires_at: string;
  is_expired: boolean;
  is_purgeable: boolean;
};

const moduleLabel = (
  item: Pick<TrashedItem, "source_module" | "source_type">,
) => {
  switch (item.source_module) {
    case "M01":
      return item.source_type === "photobook" ? "Photobook" : "Nhật ký";
    case "M02":
      return "Thư viện phương tiện";
    case "M03":
      return "Địa điểm & kế hoạch hẹn hò";
    case "M04":
      return "Lịch trình du lịch";
    case "M05":
      return "Lịch đôi";
    case "M06":
      return "Danh sách mong muốn & mục tiêu";
    case "M07":
      return "Chi tiêu & tiết kiệm";
    case "M08":
      return "Khoảnh khắc đặc biệt";
    case "M09":
      return "Tương tác đôi";
    default:
      return item.source_module;
  }
};

const formatDate = (value: string) =>
  new Date(value).toLocaleString("vi-VN", {
    day: "2-digit",
    month: "2-digit",
    year: "numeric",
    hour: "2-digit",
    minute: "2-digit",
  });

export default function TrashPanel() {
  const [items, setItems] = useState<TrashedItem[]>([]);
  const [busy, setBusy] = useState(false);
  const [expired, setExpired] = useState(false);
  const [message, setMessage] = useState("");
  const [failed, setFailed] = useState(false);
  const [pending, setPending] = useState<{
    kind: "restore" | "purge";
    itemId: string;
    commandId: string;
  } | null>(null);
  const running = useRef(false);
  const loadSeqRef = useRef(0);

  const load = useCallback(async (preserveMessage = false) => {
    const seq = ++loadSeqRef.current;
    try {
      const response = await fetch("/api/trash/list", { cache: "no-store" });
      if (seq !== loadSeqRef.current) return;
      if (response.status === 401) {
        setExpired(true);
        setItems([]);
        setFailed(false);
        return;
      }
      if (!response.ok) {
        setFailed(true);
        setMessage("Không thể tải thùng rác.");
        return;
      }
      const data = await response.json();
      if (seq !== loadSeqRef.current) return;
      if (!Array.isArray(data?.items)) {
        setFailed(true);
        setMessage("Dữ liệu thùng rác không hợp lệ.");
        return;
      }
      setItems(data.items as TrashedItem[]);
      if (!preserveMessage) {
        setFailed(false);
        setMessage("");
      }
    } catch {
      if (seq !== loadSeqRef.current) return;
      setFailed(true);
      setMessage("Không thể kết nối. Vui lòng thử lại.");
    }
  }, []);
  useEffect(() => {
    void Promise.resolve().then(() => load());
    return () => {
      loadSeqRef.current += 1;
    };
  }, [load]);
  useEffect(() => {
    const unload = (event: BeforeUnloadEvent) => {
      if (pending) {
        event.preventDefault();
        event.returnValue = "";
      }
    };
    const click = (event: MouseEvent) => {
      if (
        pending &&
        event.target instanceof Element &&
        event.target.closest("a[href]") &&
        !window.confirm(
          "Rời trang khi thao tác chưa được xác minh? Yêu cầu có thể đã được xử lý.",
        )
      ) {
        event.preventDefault();
        event.stopPropagation();
      }
    };
    window.addEventListener("beforeunload", unload);
    document.addEventListener("click", click, true);
    return () => {
      window.removeEventListener("beforeunload", unload);
      document.removeEventListener("click", click, true);
    };
  }, [pending]);

  async function mutate(kind: "restore" | "purge", itemId: string) {
    if (
      running.current ||
      busy ||
      (pending && (pending.kind !== kind || pending.itemId !== itemId))
    )
      return;
    if (
      kind === "purge" &&
      !pending &&
      !window.confirm(
        "Ẩn mục này khỏi Thùng rác? Dữ liệu vẫn được lưu trên hệ thống. Bạn sẽ không thể khôi phục mục này từ Thùng rác.",
      )
    )
      return;
    const command = pending ?? { kind, itemId, commandId: crypto.randomUUID() };
    const { commandId } = command;
    running.current = true;
    setPending(command);
    setBusy(true);
    setMessage("");
    setFailed(false);
    try {
      const response = await fetch("/api/trash/" + kind, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({ itemId, commandId }),
      });
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (response.status === 409 || response.status === 403) {
        setPending(null);
        setFailed(true);
        setMessage("Mục đã thay đổi, hết hạn hoặc không đủ điều kiện xử lý. Hãy tải lại.");
        return;
      }
      if (response.status === 429) {
        setFailed(true);
        setMessage("Thao tác quá nhanh. Hãy thử lại sau.");
        return;
      }
      if (response.status === 400) {
        setPending(null);
        setFailed(true);
        setMessage("Mã yêu cầu không hợp lệ.");
        return;
      }
      if (!response.ok) throw new Error();
      const result = (await response.json()) as Record<string, unknown>;
      if (result[kind === "restore" ? "restored" : "purged"] !== itemId)
        throw new Error("uncertain result");
      setPending(null);
      setItems((list) => list.filter((item) => item.id !== itemId));
      const restored = items.find((item) => item.id === itemId);
      let warning = "";
      if (kind === "restore" && restored?.source_module === "M02" && restored.source_type === "media") {
        try {
          const check = await fetch("/api/media/detail/" + restored.source_id, { cache: "no-store" });
          if (!check.ok) throw new Error();
          const { missingTypes } = await check.json() as { missingTypes: string[] };
          if (missingTypes.length) {
            const { describeUsage } = await import("@/modules/media-library/features/media/viewer/usage");
            warning = " Không thể khôi phục liên kết đã xóa với " + describeUsage(missingTypes) + ".";
          }
        } catch {
          warning = " Chưa kiểm tra được các liên kết. Hãy mở lại media để kiểm tra.";
        }
      }
      setMessage(
        kind === "restore"
          ? "Đã khôi phục nội dung." + warning
          : "Đã ẩn mục khỏi Thùng rác. Dữ liệu vẫn được lưu trên hệ thống.",
      );
    } catch {
      setFailed(true);
      setMessage(
        "Chưa xác nhận được kết quả. Thử lại sẽ gửi đúng thao tác cũ.",
      );
    } finally {
      running.current = false;
      setBusy(false);
    }
  }

  async function purgeExpired() {
    if (busy || pending || running.current || !expiredIds.length) return;
    if (!window.confirm(
      `Ẩn ${expiredIds.length} mục hết hạn khỏi Thùng rác? Dữ liệu vẫn được lưu trên hệ thống.`,
    )) return;
    running.current = true;
    setBusy(true);
    setMessage("");
    setFailed(false);
    try {
      const response = await fetch("/api/trash/purge_expired", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({ itemIds: expiredIds }),
      });
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (!response.ok) throw new Error();
      const data = await response.json();
      if (!Number.isSafeInteger(data.purged) || data.purged < 0)
        throw new Error("invalid cleanup result");
      setMessage(`Đã ẩn ${data.purged} mục đã hết hạn. Dữ liệu vẫn được lưu trên hệ thống.`);
      await load(true);
    } catch {
      setFailed(true);
      setMessage("Không thể kết nối. Vui lòng thử lại.");
    } finally {
      running.current = false;
      setBusy(false);
    }
  }

  // Up to 100 UUIDs fit the 4,000-byte JSON request body.
  const expiredIds = items.filter(
    (item) =>
      item.is_purgeable === true &&
      !(item.source_module === "M02" && item.source_type === "media"),
  ).slice(0, 100).map((item) => item.id);

  return (
    <section className="account-card" aria-busy={busy}>
      <h1>Thùng rác</h1>
      <p className="intro">
        Bạn có thể khôi phục nội dung trong 30 ngày theo quyền của từng mục.
        Sau khi hết hạn, bạn có thể ẩn các mục đủ điều kiện khỏi Thùng rác.
        Dữ liệu vẫn được lưu trên hệ thống.
      </p>
      {message && (
        <p
          className={failed ? "form-message form-error" : "form-message"}
          role={failed ? "alert" : "status"}
        >
          {message}
        </p>
      )}
      {pending && !expired && (
        <button
          type="button"
          disabled={busy}
          onClick={() => void mutate(pending.kind, pending.itemId)}
        >
          Thử lại thao tác chưa xác nhận
        </button>
      )}
      {expired ? (
        <Link href="/account">Đăng nhập lại</Link>
      ) : (
        <>
          <div
            style={{
              display: "flex",
              gap: "0.75rem",
              flexWrap: "wrap",
              marginBottom: "1rem",
            }}
          >
            <button
              type="button"
              className="button"
              disabled={busy || !!pending || expiredIds.length === 0}
              onClick={purgeExpired}
            >
              Ẩn mục hết hạn ({expiredIds.length})
            </button>
            <button
              type="button"
              className="button"
              disabled={busy || !!pending}
              onClick={() => load()}
            >
              Tải lại
            </button>
          </div>
          {items.length === 0 ? (
            <p role="status">Thùng rác trống.</p>
          ) : (
            <ul
              style={{
                listStyle: "none",
                padding: 0,
                marginTop: "0.5rem",
                display: "grid",
                gap: "0.75rem",
              }}
            >
              {items.map((item) => (
                <li
                  key={item.id}
                  style={{
                    border: "1px solid var(--line)",
                    borderRadius: "0.5rem",
                    padding: "0.75rem",
                    display: "flex",
                    flexDirection: "column",
                    gap: "0.5rem",
                  }}
                >
                  <div
                    style={{
                      display: "flex",
                      justifyContent: "space-between",
                      gap: "0.5rem",
                      flexWrap: "wrap",
                    }}
                  >
                    <div>
                      <strong>{item.title_key}</strong>
                      {item.source_module === "M04" &&
                        item.source_type === "trip" && (
                          <p>
                            Khôi phục ở chế độ riêng tư. Ẩn chuyến đi vẫn giữ
                            tài liệu và liên kết gốc.
                          </p>
                        )}
                      <span style={{ opacity: 0.7, marginLeft: "0.5rem" }}>
                        {moduleLabel(item)}
                      </span>
                    </div>
                    <div style={{ fontSize: "0.875rem", opacity: 0.7 }}>
                      {formatDate(item.trashed_at)} • hết hạn{" "}
                      {formatDate(item.expires_at)}
                    </div>
                  </div>
                  <div
                    style={{ display: "flex", gap: "0.5rem", flexWrap: "wrap" }}
                  >
                    <button
                      type="button"
                      className="button"
                      disabled={
                        busy ||
                        !!pending ||
                        item.is_expired !== false
                      }
                      onClick={() => mutate("restore", item.id)}
                    >
                      Khôi phục
                    </button>
                    <button
                      type="button"
                      className="button"
                      disabled={busy || !!pending || !canRequestPurge(item)}
                      onClick={() => mutate("purge", item.id)}
                    >
                      Ẩn khỏi Thùng rác
                    </button>
                  </div>
                </li>
              ))}
            </ul>
          )}
        </>
      )}
    </section>
  );
}
