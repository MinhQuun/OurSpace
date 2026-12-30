"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import Link from "next/link";

type BackupJob = {
  id: string;
  scope: string;
  status: string;
  result_ref: string | null;
  created_at: string;
  completed_at: string | null;
};

type RestoreJobDetailed = BackupJob & {
  source_job_id: string;
  requested_by: string;
  space_id: string | null;
  approved_by: string | null;
  approved_at: string | null;
  integrity_verified: boolean;
  can_approve: boolean;
};

const scopeLabel = (s: string) => {
  switch (s) {
    case "personal":
      return "Cá nhân";
    case "shared":
      return "Chia sẻ";
    case "full_system":
      return "Toàn hệ thống";
    default:
      return s;
  }
};

const statusLabel = (s: string, backup = false) => {
  switch (s) {
    case "completed":
      return backup ? "Đã tạo manifest" : "Hoàn tất";
    case "failed":
      return "Thất bại";
    case "pending":
      return backup ? "Chờ tạo manifest" : "Chờ thực thi phục hồi";
    case "pending_approval":
      return "Chờ thành viên còn lại phê duyệt";
    case "approved":
      return "Đã đủ hai chữ ký (chờ thực thi cô lập)";
    default:
      return "Đang xử lý";
  }
};

const formatDate = (value: string | null) =>
  value
    ? new Date(value).toLocaleString("vi-VN", {
        day: "2-digit",
        month: "2-digit",
        year: "numeric",
        hour: "2-digit",
        minute: "2-digit",
      })
    : "—";

export default function BackupPanel() {
  const [backups, setBackups] = useState<BackupJob[]>([]);
  const [restores, setRestores] = useState<RestoreJobDetailed[]>([]);
  const [createScope, setCreateScope] = useState<
    "personal" | "shared" | "full_system"
  >("personal");
  const [restoreSource, setRestoreSource] = useState<string>("");
  const [restoreScope, setRestoreScope] = useState<
    "personal" | "shared" | "full_system"
  >("personal");
  const [busy, setBusy] = useState(false);
  const [expired, setExpired] = useState(false);
  const [message, setMessage] = useState("");
  const [failed, setFailed] = useState(false);
  const retry = useRef({ payload: "", commandId: "" });
  const approveCommands = useRef<Record<string, string>>({});
  const seqRef = useRef(0);
  const abortRef = useRef<AbortController | null>(null);

  const load = useCallback(async () => {
    abortRef.current?.abort();
    const controller = new AbortController();
    abortRef.current = controller;
    const seq = ++seqRef.current;
    try {
      const [bRes, rRes] = await Promise.all([
        fetch("/api/backup/backups_list", {
          cache: "no-store",
          signal: controller.signal,
        }),
        fetch("/api/backup/restores_list", {
          cache: "no-store",
          signal: controller.signal,
        }),
      ]);
      if (seq !== seqRef.current) return;
      if (bRes.status === 401 || rRes.status === 401) {
        setExpired(true);
        return;
      }
      if (!bRes.ok || !rRes.ok) {
        setFailed(true);
        setMessage("Không thể tải lịch sử sao lưu/phục hồi.");
        return;
      }
      const [bData, rData] = await Promise.all([bRes.json(), rRes.json()]);
      if (seq !== seqRef.current) return;
      const bJobs = (bData?.jobs ?? []) as BackupJob[];
      setBackups(bJobs);
      setRestores((rData?.jobs ?? []) as RestoreJobDetailed[]);
      setRestoreSource((prev) =>
        prev && bJobs.some((j) => j.id === prev && j.status === "completed")
          ? prev
          : (bJobs.find((j) => j.status === "completed")?.id ?? ""),
      );
    } catch {
      if (!controller.signal.aborted && seq === seqRef.current) {
        setFailed(true);
        setMessage("Không thể kết nối. Vui lòng thử lại.");
      }
    }
  }, []);

  const invalidate = useCallback(() => {
    seqRef.current++;
    abortRef.current?.abort();
  }, []);

  useEffect(() => {
    void Promise.resolve().then(() => load());
    return invalidate;
  }, [load, invalidate]);

  async function createJob(kind: "backup" | "restore") {
    if (busy) return;
    const scope = kind === "backup" ? createScope : restoreScope;
    const bodyObj =
      kind === "backup" ? { scope } : { scope, sourceJobId: restoreSource };
    const serialized = JSON.stringify({ kind, ...bodyObj });
    if (retry.current.payload !== serialized) {
      retry.current = { payload: serialized, commandId: crypto.randomUUID() };
    }
    setBusy(true);
    setMessage("");
    setFailed(false);
    try {
      const response = await fetch(
        "/api/backup/" +
          (kind === "backup" ? "backups_create" : "restores_create"),
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Origin: window.location.origin,
          },
          body: JSON.stringify({
            ...bodyObj,
            commandId: retry.current.commandId,
          }),
        },
      );
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (response.status === 403) {
        setFailed(true);
        setMessage("Không đủ quyền hoặc cần không gian chung đang hoạt động.");
        return;
      }
      if (response.status === 409) {
        setFailed(true);
        setMessage("Bản sao lưu không hợp lệ, bị hỏng hoặc đã được xử lý.");
        return;
      }
      if (response.status === 429) {
        setFailed(true);
        setMessage("Yêu cầu quá nhanh. Hãy thử lại sau.");
        return;
      }
      if (response.status === 400) {
        setFailed(true);
        setMessage("Tham số yêu cầu không hợp lệ.");
        return;
      }
      if (!response.ok) throw new Error();
      retry.current = { payload: "", commandId: "" };
      await load();
      setFailed(false);
      setMessage(
        kind === "backup"
          ? "Đã tạo manifest sao lưu."
          : scope === "personal"
            ? "Đã xác minh manifest. Dữ liệu cá nhân chưa được phục hồi."
            : "Đã tạo yêu cầu phục hồi chờ thành viên còn lại phê duyệt.",
      );
    } catch {
      setFailed(true);
      setMessage("Không thể kết nối. Vui lòng thử lại.");
    } finally {
      setBusy(false);
    }
  }

  async function approveRestore(restoreJobId: string) {
    if (busy) return;
    setBusy(true);
    setMessage("");
    setFailed(false);
    try {
      const commandId =
        approveCommands.current[restoreJobId] ?? crypto.randomUUID();
      approveCommands.current[restoreJobId] = commandId;
      const response = await fetch("/api/backup/restores_approve", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({
          commandId,
          restoreJobId,
        }),
      });
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (response.status === 403) {
        setFailed(true);
        setMessage("Bạn không thể tự phê duyệt yêu cầu do chính mình tạo.");
        return;
      }
      if (response.status === 409) {
        delete approveCommands.current[restoreJobId];
        setFailed(true);
        setMessage(
          "Yêu cầu phục hồi đã thay đổi trạng thái hoặc bản sao lưu không hợp lệ. Vui lòng tải lại danh sách.",
        );
        await load();
        return;
      }
      if (response.status === 429) {
        setFailed(true);
        setMessage("Yêu cầu quá nhanh. Hãy thử lại sau.");
        return;
      }
      if (!response.ok) {
        setFailed(true);
        setMessage("Không thể phê duyệt yêu cầu phục hồi.");
        return;
      }
      delete approveCommands.current[restoreJobId];
      await load();
      setFailed(false);
      setMessage("Đã phê duyệt yêu cầu phục hồi hai bên (D31).");
    } catch {
      setFailed(true);
      setMessage("Không thể kết nối. Vui lòng thử lại.");
    } finally {
      setBusy(false);
    }
  }

  const completedBackups = backups.filter((b) => b.status === "completed");

  return (
    <section className="account-card" aria-busy={busy}>
      <h1>Sao lưu &amp; phục hồi</h1>
      <p className="intro">
        Phân biệt rõ: <strong>Xuất dữ liệu</strong> (tải tệp đọc được tại{" "}
        <Link href="/account/export">Xuất dữ liệu</Link>),{" "}
        <strong>Khôi phục từng mục</strong> (tại{" "}
        <Link href="/account/trash">Thùng rác</Link>), và{" "}
        <strong>Sao lưu / Phục hồi hệ thống (D31)</strong>. Phục hồi chung và
        toàn hệ thống bắt buộc cả hai thành viên đồng thuận, không một ai có thể
        đơn phương ghi đè dữ liệu chung hay hồi sinh quyền đã thu hồi.
        Manifest chỉ ghi nhận danh mục và mã kiểm tra. Tạo manifest chưa sao chép
        dữ liệu hoặc tệp.
      </p>
      {message && (
        <p
          className={failed ? "form-message form-error" : "form-message"}
          role={failed ? "alert" : "status"}
        >
          {message}
        </p>
      )}
      {expired ? (
        <Link href="/account">Đăng nhập lại</Link>
      ) : (
        <>
          <section style={{ marginTop: "1rem" }}>
            <h2>Tạo manifest sao lưu</h2>
            <form
              className="account-form"
              onSubmit={(event) => {
                event.preventDefault();
                void createJob("backup");
              }}
            >
              <label className="field">
                Phạm vi sao lưu
                <select
                  value={createScope}
                  disabled={busy}
                  onChange={(e) =>
                    setCreateScope(
                      e.target.value as "personal" | "shared" | "full_system",
                    )
                  }
                >
                  <option value="personal">Cá nhân</option>
                  <option value="shared">Chia sẻ</option>
                  <option value="full_system">Toàn hệ thống</option>
                </select>
              </label>
              <button className="button primary" type="submit" disabled={busy}>
                Tạo sao lưu
              </button>
            </form>
          </section>

          <section style={{ marginTop: "1rem" }}>
            <h2>Yêu cầu phục hồi có kiểm soát (D31)</h2>
            <form
              className="account-form"
              onSubmit={(event) => {
                event.preventDefault();
                void createJob("restore");
              }}
            >
              <label className="field">
                Bản sao lưu nguồn
                <select
                  value={restoreSource}
                  disabled={busy || completedBackups.length === 0}
                  onChange={(e) => setRestoreSource(e.target.value)}
                >
                  {completedBackups.length === 0 ? (
                    <option value="">Chưa có manifest sao lưu</option>
                  ) : (
                    completedBackups.map((b) => (
                      <option key={b.id} value={b.id}>
                        {scopeLabel(b.scope)} · {formatDate(b.created_at)}
                      </option>
                    ))
                  )}
                </select>
              </label>
              <label className="field">
                Phạm vi phục hồi
                <select
                  value={restoreScope}
                  disabled={busy}
                  onChange={(e) =>
                    setRestoreScope(
                      e.target.value as "personal" | "shared" | "full_system",
                    )
                  }
                >
                  <option value="personal">Cá nhân</option>
                  <option value="shared">Chia sẻ (cần hai bên duyệt)</option>
                  <option value="full_system">
                    Toàn hệ thống (cần hai bên duyệt)
                  </option>
                </select>
              </label>
              <button
                className="button primary"
                type="submit"
                disabled={busy || !restoreSource}
              >
                Tạo yêu cầu phục hồi
              </button>
            </form>
          </section>

          <div
            style={{
              marginTop: "1rem",
              display: "flex",
              gap: "0.75rem",
              flexWrap: "wrap",
            }}
          >
            <button
              type="button"
              className="button"
              disabled={busy}
              onClick={() => void load()}
            >
              Tải lại
            </button>
          </div>

          <section style={{ marginTop: "1rem" }}>
            <h2>Lịch sử sao lưu</h2>
            {backups.length === 0 ? (
              <p role="status">Chưa có bản sao lưu nào.</p>
            ) : (
              <ul>
                {backups.map((job) => (
                  <li key={job.id}>
                    <strong>{scopeLabel(job.scope)}</strong> ·{" "}
                    {statusLabel(job.status, true)} · {formatDate(job.created_at)}
                    {job.result_ref && (
                      <p style={{ margin: "0.25rem 0", fontSize: "0.875rem" }}>
                        SHA-256: <code>{job.result_ref.slice(0, 16)}…</code>
                      </p>
                    )}
                  </li>
                ))}
              </ul>
            )}
          </section>

          <section style={{ marginTop: "1rem" }}>
            <h2>Lịch sử phục hồi</h2>
            {restores.length === 0 ? (
              <p role="status">Chưa có yêu cầu phục hồi nào.</p>
            ) : (
              <ul>
                {restores.map((job) => (
                  <li key={job.id}>
                    <strong>{scopeLabel(job.scope)}</strong> ·{" "}
                    {statusLabel(job.status)} ·{" "}
                    {job.integrity_verified
                      ? "Đã xác minh toàn vẹn"
                      : "Chưa xác minh"}{" "}
                    · {formatDate(job.created_at)}
                    {job.can_approve && (
                      <div>
                        <button
                          type="button"
                          className="button primary"
                          disabled={busy}
                          onClick={() => void approveRestore(job.id)}
                        >
                          Phê duyệt phục hồi
                        </button>
                      </div>
                    )}
                  </li>
                ))}
              </ul>
            )}
          </section>
        </>
      )}
    </section>
  );
}
