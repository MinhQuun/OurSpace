"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import Link from "next/link";
import { usePreferences } from "../../preference-runtime";

type PrivacyItem = {
  resource_id: string;
  module: string;
  kind: string;
  access_mode: string;
  grant_id: string;
  grantee_id: string;
  recipient_id: string;
  recipient_name: string | null;
  role: string;
  space_id: string;
  space_state: string;
  granted_at: string;
};

const roleLabels: Record<string, string> = {
  editor: "Người chỉnh sửa",
  commenter: "Người bình luận",
  viewer: "Người xem",
};

const spaceStateLabels: Record<string, string> = {
  active: "Đang liên kết",
  disconnecting: "Đang ngừng liên kết",
  frozen: "Đã ngừng liên kết",
  closed: "Đã đóng",
  archived: "Đã lưu trữ",
};

export default function PrivacyCenterPanel() {
  const { formatDateTime } = usePreferences();
  const [items, setItems] = useState<PrivacyItem[]>([]);
  const [hasMore, setHasMore] = useState(false);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [signedIn, setSignedIn] = useState(true);
  const [error, setError] = useState("");
  const seqRef = useRef(0);
  const controllerRef = useRef<AbortController | null>(null);

  const load = useCallback(async (isRefresh: boolean) => {
    controllerRef.current?.abort();
    const controller = new AbortController();
    controllerRef.current = controller;
    const seq = ++seqRef.current;
    if (isRefresh) setBusy(true);
    else setLoading(true);
    setError("");
    try {
      const response = await fetch("/api/permissions/privacy-overview", {
        cache: "no-store",
        signal: controller.signal,
      });
      if (seq !== seqRef.current || controller.signal.aborted) return;
      if (response.status === 401) {
        setSignedIn(false);
        setItems([]);
        setHasMore(false);
        return;
      }
      if (response.status === 429) {
        setItems([]);
        setHasMore(false);
        setError("Bạn đã tải nhiều lần. Vui lòng thử lại sau.");
        return;
      }
      if (!response.ok) {
        setItems([]);
        setHasMore(false);
        setError("Chưa thể tải tổng quan quyền riêng tư. Vui lòng thử lại.");
        return;
      }
      const data = (await response.json()) as {
        items?: PrivacyItem[];
        hasMore?: boolean;
      };
      if (seq !== seqRef.current || controller.signal.aborted) return;
      setSignedIn(true);
      setItems(Array.isArray(data.items) ? data.items : []);
      setHasMore(data.hasMore === true);
    } catch (err) {
      if (
        controller.signal.aborted ||
        (err instanceof DOMException && err.name === "AbortError")
      )
        return;
      if (seq === seqRef.current) {
        setItems([]);
        setHasMore(false);
        setError("Chưa thể tải tổng quan quyền riêng tư. Vui lòng thử lại.");
      }
    } finally {
      if (seq === seqRef.current && !controller.signal.aborted) {
        setLoading(false);
        setBusy(false);
      }
    }
  }, []);

  useEffect(() => {
    void Promise.resolve().then(() => load(false));
    return () => {
      seqRef.current += 1;
      controllerRef.current?.abort();
    };
  }, [load]);

  return (
    <section
      className="account-card"
      aria-labelledby="privacy-center-title"
      aria-busy={loading || busy}
    >
      <h1 id="privacy-center-title">Trung tâm quyền riêng tư</h1>
      <p>
        Mọi dữ liệu trong Our Space mặc định là Private. Chia sẻ mục cha không
        tự động mở quyền cho tài nguyên liên kết Private (ảnh, chi tiêu, nhật
        ký, lịch).
      </p>
      <p>
        <Link href="/account/profile-sharing">
          Quản lý chia sẻ từng trường hồ sơ cá nhân
        </Link>
      </p>
      {error && (
        <p role="alert" className="form-message">
          {error}
        </p>
      )}
      {loading ? (
        <p role="status">Đang tải tổng quan quyền…</p>
      ) : !signedIn ? (
        <p>
          <Link href="/account">Đăng nhập để xem Trung tâm quyền riêng tư</Link>
        </p>
      ) : (
        <>
          <button
            type="button"
            disabled={busy}
            onClick={() => void load(true)}
          >
            Làm mới quyền chia sẻ
          </button>
          <h2>Nội dung bạn đang chia sẻ (M01–M10)</h2>
          {items.length === 0 ? (
            <p role="status">Bạn chưa chia sẻ nội dung nào.</p>
          ) : (
            <>
              <ul aria-label="Danh sách nội dung bạn đang chia sẻ">
                {items.map((item) => (
                  <li key={item.grant_id}>
                    <strong>
                      {item.module} · {item.kind}
                    </strong>
                    {item.access_mode === "conditional" &&
                      " (Có điều kiện riêng)"}
                    <br />
                    <span>
                      Người nhận:{" "}
                      {item.recipient_name ?? "Tài khoản đã được cấp quyền"} ·{" "}
                      {roleLabels[item.role] ?? item.role} ·{" "}
                      {spaceStateLabels[item.space_state] ?? item.space_state}
                    </span>
                    <br />
                    <time dateTime={item.granted_at}>
                      {formatDateTime(item.granted_at)}
                    </time>{" "}
                    ·{" "}
                    <Link href={`/account/permissions/${item.resource_id}`}>
                      Kiểm tra &amp; quản lý quyền
                    </Link>
                  </li>
                ))}
              </ul>
              {hasMore && (
                <p className="field-help" role="status">
                  Đang hiển thị 100 mục chia sẻ gần nhất; còn thêm mục cũ hơn
                  chưa hiển thị.
                </p>
              )}
            </>
          )}
        </>
      )}
    </section>
  );
}
