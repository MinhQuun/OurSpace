"use client";

import { useCallback, useEffect, useState } from "react";
import Link from "next/link";
import { usePreferences } from "../../preference-runtime";

type SecurityActivityItem = {
  id: string;
  source: "security" | "audit";
  event_type: string;
  outcome: "allowed" | "denied" | "rate_limited";
  summary: string;
  created_at: string;
};

const outcomeLabels: Record<SecurityActivityItem["outcome"], string> = {
  allowed: "Hoàn tất",
  denied: "Bị từ chối",
  rate_limited: "Giới hạn tạm thời",
};

export default function SecurityActivityPanel() {
  const { formatDateTime } = usePreferences();
  const [items, setItems] = useState<SecurityActivityItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [signedIn, setSignedIn] = useState(true);
  const [error, setError] = useState("");

  const load = useCallback(async () => {
    setError("");
    const response = await fetch("/api/auth/security-activity?limit=50", {
      cache: "no-store",
    });
    if (response.status === 401) {
      setSignedIn(false);
      setItems([]);
      return;
    }
    if (!response.ok) {
      throw new Error("Chưa thể tải hoạt động bảo mật. Vui lòng thử lại.");
    }
    const data = (await response.json()) as { events?: SecurityActivityItem[] };
    setSignedIn(true);
    setItems(Array.isArray(data.events) ? data.events : []);
  }, []);

  useEffect(() => {
    let disposed = false;
    Promise.resolve()
      .then(load)
      .catch((err) => {
        if (!disposed) {
          setError(
            err instanceof Error
              ? err.message
              : "Chưa thể tải hoạt động bảo mật. Vui lòng thử lại.",
          );
        }
      })
      .finally(() => {
        if (!disposed) setLoading(false);
      });
    return () => {
      disposed = true;
    };
  }, [load]);

  async function refresh() {
    if (busy) return;
    setBusy(true);
    try {
      await load();
    } catch (err) {
      setError(
        err instanceof Error
          ? err.message
          : "Chưa thể tải hoạt động bảo mật. Vui lòng thử lại.",
      );
    } finally {
      setBusy(false);
    }
  }

  return (
    <section
      className="account-card"
      aria-labelledby="security-activity-title"
      aria-busy={loading || busy}
    >
      <h1 id="security-activity-title">Hoạt động bảo mật</h1>
      <p>
        Chỉ hiển thị lịch sử bảo mật và thay đổi tài khoản của riêng bạn. Mật
        khẩu, mã xác thực, mã khôi phục, token và dữ liệu của người còn lại
        không bao giờ được lưu hoặc hiển thị tại đây.
      </p>
      {error && (
        <p role="alert" className="form-message">
          {error}
        </p>
      )}
      {loading ? (
        <p role="status">Đang tải hoạt động bảo mật…</p>
      ) : !signedIn ? (
        <p>
          <Link href="/account">Đăng nhập để xem hoạt động bảo mật của bạn</Link>
        </p>
      ) : (
        <>
          <button type="button" disabled={busy} onClick={() => void refresh()}>
            Làm mới hoạt động
          </button>
          {items.length === 0 ? (
            <p role="status">Chưa có hoạt động bảo mật nào được ghi nhận.</p>
          ) : (
            <ul aria-label="Danh sách hoạt động bảo mật gần đây">
              {items.map((item) => (
                <li key={`${item.source}:${item.id}`}>
                  <strong>{item.summary}</strong>
                  <br />
                  <span>{outcomeLabels[item.outcome] ?? "Không xác định"}</span>{" "}
                  · <time dateTime={item.created_at}>{formatDateTime(item.created_at)}</time>
                </li>
              ))}
            </ul>
          )}
        </>
      )}
    </section>
  );
}
