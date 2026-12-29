"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import Link from "next/link";

type LifecycleStatus = {
  accountId: string;
  accountState: string;
  reportedDeleted: false;
  activeSpace: {
    id: string;
    state: string;
    version: string;
    partnerId: string;
  } | null;
  latestRequest: {
    id: string;
    requestType: "deactivate" | "delete_request";
    status: "active_deactivated" | "pending_policy_lock" | "processing";
    policyLockReason: string | null;
    disconnectedSpaceId: string | null;
    requestedAt: string;
  } | null;
  policyLock: {
    finalPurgeBlocked: boolean;
    policyIds: string[];
    reason: string;
  };
  impact: {
    ownedResources: number;
    sharedPhotobooks: number;
    publishedPhotobooksPreserved: number;
    confirmedObligationsPreserved: number;
    sealedCapsulesPausedOnDelete: number;
    activeSessionsToRevoke: number;
  };
};

type ActionKind = "deactivate" | "delete";

const accountStateLabel = (state: string) => {
  switch (state) {
    case "active":
      return "Đang hoạt động";
    case "deactivated":
      return "Đã tạm ngừng (Deactivated)";
    case "deletion_requested":
      return "Đang chờ xử lý yêu cầu xóa (Chưa xóa vĩnh viễn)";
    case "deletion_processing":
      return "Đang xử lý xóa (Chưa xóa vĩnh viễn)";
    default:
      return state;
  }
};

export default function AccountLifecyclePanel() {
  const [status, setStatus] = useState<LifecycleStatus | null>(null);
  const [loading, setLoading] = useState(true);
  const [expired, setExpired] = useState(false);
  const [busy, setBusy] = useState(false);
  const [action, setAction] = useState<ActionKind>("deactivate");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [mfaCode, setMfaCode] = useState("");
  const [mfaMethod, setMfaMethod] = useState<"totp" | "recovery">("totp");
  const [needsMfa, setNeedsMfa] = useState(false);
  const [confirmed, setConfirmed] = useState(false);
  const [message, setMessage] = useState("");
  const [isError, setIsError] = useState(false);
  const seqRef = useRef(0);
  const abortRef = useRef<AbortController | null>(null);
  const commandRef = useRef<{ kind: ActionKind; id: string }>({
    kind: "deactivate",
    id: "",
  });

  const load = useCallback(async () => {
    abortRef.current?.abort();
    const controller = new AbortController();
    abortRef.current = controller;
    const seq = ++seqRef.current;
    try {
      const response = await fetch("/api/account/lifecycle", {
        cache: "no-store",
        signal: controller.signal,
      });
      if (seq !== seqRef.current) return;
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (response.status === 429) {
        setIsError(true);
        setMessage("Yêu cầu quá nhanh. Vui lòng thử lại sau.");
        return;
      }
      if (!response.ok) throw new Error();
      setStatus((await response.json()) as LifecycleStatus);
    } catch {
      if (!controller.signal.aborted && seq === seqRef.current) {
        setIsError(true);
        setMessage("Không thể tải trạng thái tài khoản.");
      }
    } finally {
      if (!controller.signal.aborted && seq === seqRef.current) {
        setLoading(false);
      }
    }
  }, []);

  useEffect(() => {
    void Promise.resolve().then(() => load());
    return () => {
      abortRef.current?.abort();
    };
  }, [load]);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    if (busy || !confirmed) return;
    setBusy(true);
    setMessage("");
    setIsError(false);
    try {
      if (commandRef.current.kind !== action || !commandRef.current.id) {
        commandRef.current = { kind: action, id: crypto.randomUUID() };
      }
      const payload: Record<string, unknown> = {
        commandId: commandRef.current.id,
        email: email.trim(),
        password,
        confirmed: true,
      };
      if (needsMfa && mfaCode.trim()) {
        payload.factor = { method: mfaMethod, code: mfaCode.trim() };
      }
      const endpoint =
        action === "deactivate"
          ? "/api/account/deactivate"
          : "/api/account/delete";
      const response = await fetch(endpoint, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
        },
        body: JSON.stringify(payload),
      });
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (response.status === 429) {
        setIsError(true);
        setMessage("Yêu cầu quá nhanh. Vui lòng thử lại sau.");
        return;
      }
      const data = await response.json().catch(() => ({}));
      if (response.status === 403 && data?.error === "mfa_required") {
        setNeedsMfa(true);
        setIsError(true);
        setMessage(
          "Tài khoản đang bật MFA. Vui lòng nhập mã TOTP hoặc mã khôi phục để tiếp tục.",
        );
        return;
      }
      if (response.status === 403) {
        setIsError(true);
        setMessage("Xác thực lại không thành công. Kiểm tra email, mật khẩu hoặc MFA.");
        return;
      }
      if (response.status === 409) {
        commandRef.current = { kind: action, id: "" };
        setIsError(true);
        setMessage("Trạng thái tài khoản đã thay đổi. Vui lòng tải lại.");
        await load();
        return;
      }
      if (!response.ok) {
        setIsError(true);
        setMessage("Không thể thực hiện yêu cầu. Vui lòng thử lại.");
        return;
      }
      commandRef.current = { kind: action, id: "" };
      setPassword("");
      setMfaCode("");
      setConfirmed(false);
      setExpired(true);
      setIsError(false);
      setMessage(
        action === "deactivate"
          ? "Tài khoản đã chuyển sang trạng thái tạm ngừng (Deactivated). Toàn bộ phiên đã được thu hồi; dữ liệu Partner và nghĩa vụ tài chính đã xác nhận vẫn được giữ nguyên."
          : `Đã ghi nhận yêu cầu xóa tài khoản ở trạng thái chờ xử lý (Pending / Deletion Requested — CHƯA xóa vĩnh viễn). ${data?.disconnectedSpaceId ? "Không gian chung đã chuyển Frozen, " : ""}toàn bộ phiên đã bị thu hồi, và bước xóa vĩnh viễn cuối đang khóa chờ quyết định PO (OP-01 / OP-02).`,
      );
    } catch {
      setIsError(true);
      setMessage("Không thể kết nối máy chủ. Vui lòng thử lại.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className="account-card" aria-busy={loading || busy}>
      <h1>Tạm ngừng &amp; Yêu cầu xóa tài khoản (ST-23)</h1>
      <p>
        OurSpace tách biệt rõ 4 hành động vòng đời:
      </p>
      <ul>
        <li>
          <strong>Đăng xuất (Log Out):</strong> Chỉ kết thúc phiên hiện tại trên
          thiết bị này. Quản lý tại <Link href="/account">Tài khoản</Link>.
        </li>
        <li>
          <strong>Ngắt kết nối Couple Space (Disconnect):</strong> Đóng băng
          không gian chung trong 30 ngày, giữ nguyên cả hai tài khoản. Quản lý
          tại <Link href="/account/spaces">Space và ngừng liên kết</Link>.
        </li>
        <li>
          <strong>Tạm ngừng tài khoản (Deactivate):</strong> Chuyển tài khoản
          sang trạng thái tạm ngừng và thu hồi toàn bộ phiên đăng nhập. Không
          xóa dữ liệu Partner hay nghĩa vụ tài chính M07 đã xác nhận.
        </li>
        <li>
          <strong>Yêu cầu xóa tài khoản (Delete Account):</strong> Bắt buộc xác
          thực tăng cường (mật khẩu + MFA nếu đã bật). Tự động đóng băng Space
          đang hoạt động, tạm dừng Capsule/Thư chưa mở theo D35, bảo toàn đóng
          góp Partner/Photobook đã xuất bản/nghĩa vụ M07 đã xác nhận. Yêu cầu
          được ghi nhận ở trạng thái <strong>Pending / Deletion Requested</strong>{" "}
          (không bao giờ báo Đã xóa khi đang chờ xử lý).
        </li>
      </ul>

      <div role="note" className="form-message">
        <strong>Khóa chính sách (OP-01 / OP-02 POLICY_BLOCKED):</strong> Thời
        hạn xóa vĩnh viễn (full purge) bản snapshot/derivative/backup và thẩm
        quyền hủy Capsule tranh chấp đang chờ Product Owner phê duyệt. Hệ thống
        không tự động xóa vĩnh viễn và không báo Đã xóa khi yêu cầu đang chờ.
      </div>

      {message && (
        <p
          role={isError ? "alert" : "status"}
          className={isError ? "form-message form-error" : "form-message"}
        >
          {message}
        </p>
      )}

      {loading && !expired && <p>Đang tải trạng thái tài khoản…</p>}

      {!loading && status && !expired && (
        <>
          <h2>Trạng thái hiện tại</h2>
          <ul>
            <li>
              <strong>Tài khoản:</strong>{" "}
              {accountStateLabel(status.accountState)}
            </li>
            <li>
              <strong>Không gian chung:</strong>{" "}
              {status.activeSpace
                ? status.activeSpace.state === "active"
                  ? "Đang hoạt động"
                  : status.activeSpace.state === "frozen"
                    ? "Đã đóng băng (Frozen)"
                    : status.activeSpace.state === "disconnecting"
                      ? "Đang ngắt kết nối"
                      : status.activeSpace.state
                : "Chưa liên kết"}
            </li>
            <li>
              <strong>Tài nguyên sở hữu:</strong>{" "}
              {status.impact.ownedResources}
            </li>
            <li>
              <strong>Photobook đã xuất bản được bảo toàn:</strong>{" "}
              {status.impact.publishedPhotobooksPreserved}
            </li>
            <li>
              <strong>Nghĩa vụ M07 đã xác nhận được bảo toàn:</strong>{" "}
              {status.impact.confirmedObligationsPreserved}
            </li>
            <li>
              <strong>Capsule niêm phong sẽ chuyển Pause nếu xóa:</strong>{" "}
              {status.impact.sealedCapsulesPausedOnDelete}
            </li>
            <li>
              <strong>Phiên đăng nhập sẽ bị thu hồi:</strong>{" "}
              {status.impact.activeSessionsToRevoke}
            </li>
          </ul>
          {status.latestRequest && (
            <p>
              Yêu cầu gần nhất: <strong>{status.latestRequest.requestType}</strong>{" "}
              — trạng thái <strong>{status.latestRequest.status}</strong>
              {status.latestRequest.policyLockReason
                ? ` (${status.latestRequest.policyLockReason})`
                : ""}
            </p>
          )}

          <form onSubmit={submit}>
            <h2>Thực hiện yêu cầu (yêu cầu xác thực lại)</h2>
            <fieldset>
              <legend>Chọn hành động</legend>
              <label>
                <input
                  type="radio"
                  name="lifecycle-action"
                  value="deactivate"
                  checked={action === "deactivate"}
                  onChange={() => {
                    setAction("deactivate");
                    setConfirmed(false);
                  }}
                />{" "}
                Tạm ngừng tài khoản (Deactivate)
              </label>
              <br />
              <label>
                <input
                  type="radio"
                  name="lifecycle-action"
                  value="delete"
                  checked={action === "delete"}
                  onChange={() => {
                    setAction("delete");
                    setConfirmed(false);
                  }}
                />{" "}
                Yêu cầu xóa tài khoản (Pending — OP-01/OP-02 POLICY_BLOCKED)
              </label>
            </fieldset>

            <div>
              <label htmlFor="lifecycle-email">Email xác nhận</label>
              <input
                id="lifecycle-email"
                type="email"
                autoComplete="email"
                required
                value={email}
                onChange={(e) => setEmail(e.target.value)}
              />
            </div>

            <div>
              <label htmlFor="lifecycle-password">Mật khẩu hiện tại</label>
              <input
                id="lifecycle-password"
                type="password"
                autoComplete="current-password"
                required
                value={password}
                onChange={(e) => setPassword(e.target.value)}
              />
            </div>

            {needsMfa && (
              <div>
                <label htmlFor="lifecycle-mfa-method">Phương thức MFA</label>
                <select
                  id="lifecycle-mfa-method"
                  value={mfaMethod}
                  onChange={(e) =>
                    setMfaMethod(e.target.value as "totp" | "recovery")
                  }
                >
                  <option value="totp">Mã TOTP</option>
                  <option value="recovery">Mã khôi phục</option>
                </select>
                <label htmlFor="lifecycle-mfa-code">Mã xác thực</label>
                <input
                  id="lifecycle-mfa-code"
                  type="text"
                  required
                  value={mfaCode}
                  onChange={(e) => setMfaCode(e.target.value)}
                />
              </div>
            )}

            <div>
              <label>
                <input
                  type="checkbox"
                  checked={confirmed}
                  onChange={(e) => setConfirmed(e.target.checked)}
                />{" "}
                {action === "deactivate"
                  ? "Tôi hiểu toàn bộ phiên sẽ bị thu hồi và tài khoản sẽ chuyển sang trạng thái tạm ngừng."
                  : "Tôi hiểu Space đang hoạt động sẽ đóng băng, phiên sẽ bị thu hồi, dữ liệu Partner được bảo toàn, và yêu cầu sẽ ở trạng thái chờ (Deletion Requested — chưa xóa vĩnh viễn do OP-01/OP-02)."}
              </label>
            </div>

            <button
              type="submit"
              className="button primary"
              disabled={busy || !confirmed}
            >
              {busy
                ? "Đang xử lý…"
                : action === "deactivate"
                  ? "Xác nhận tạm ngừng tài khoản"
                  : "Gửi yêu cầu xóa tài khoản"}
            </button>
          </form>
        </>
      )}

      {expired && (
        <p>
          <Link href="/account">Quay lại trang Đăng nhập</Link>
        </p>
      )}
    </section>
  );
}
