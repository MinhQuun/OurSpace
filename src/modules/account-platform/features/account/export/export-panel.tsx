"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import Link from "next/link";

type ExportJob = {
  id: string;
  scope: string;
  status: string;
  result_ref?: string | null;
  created_at?: string;
  completed_at?: string | null;
};

export default function ExportPanel() {
  const [jobs, setJobs] = useState<ExportJob[]>([]);
  const [loadingJobs, setLoadingJobs] = useState(true);
  const [busy, setBusy] = useState(false);
  const [expired, setExpired] = useState(false);
  const [message, setMessage] = useState("");
  const [isError, setIsError] = useState(false);
  const command = useRef<string | null>(null);
  const artifact = useRef<string | null>(null);
  const scopeCommands = useRef<{ personal: string | null; shared: string | null }>({
    personal: null,
    shared: null,
  });
  const running = useRef(false);
  const seqRef = useRef(0);

  const loadJobs = useCallback(async (signal?: AbortSignal) => {
    const seq = ++seqRef.current;
    try {
      const response = await fetch("/api/export/list", {
        cache: "no-store",
        signal,
      });
      if (seq !== seqRef.current) return;
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (!response.ok) throw new Error();
      const data = await response.json();
      if (seq !== seqRef.current) return;
      setJobs(data.jobs ?? []);
    } catch {
      if (!signal?.aborted && seq === seqRef.current) {
        setIsError(true);
        setMessage("Không thể tải lịch sử xuất.");
      }
    } finally {
      if (!signal?.aborted && seq === seqRef.current) {
        setLoadingJobs(false);
      }
    }
  }, []);

  useEffect(() => {
    const controller = new AbortController();
    void Promise.resolve().then(() => loadJobs(controller.signal));
    return () => controller.abort();
  }, [loadJobs]);

  async function download() {
    if (running.current) return;
    running.current = true;
    setBusy(true);
    setMessage("");
    setIsError(false);
    try {
      if (!artifact.current) {
        command.current ??= crypto.randomUUID();
        const response = await fetch("/api/export/account_create", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Origin: window.location.origin,
          },
          body: JSON.stringify({ commandId: command.current }),
          cache: "no-store",
        });
        if (response.status === 401) {
          setExpired(true);
          setJobs([]);
          return;
        }
        if (response.status === 429) {
          setIsError(true);
          setMessage("Yêu cầu quá nhanh. Vui lòng thử lại sau.");
          return;
        }
        if (!response.ok) throw new Error();
        const data = await response.json();
        if (typeof data.artifactId !== "string") throw new Error();
        artifact.current = data.artifactId;
      }
      const response = await fetch(
        "/api/export/account_download?artifactId=" +
          encodeURIComponent(artifact.current!),
        { cache: "no-store" },
      );
      if (response.status === 401) {
        setExpired(true);
        setJobs([]);
        artifact.current = null;
        return;
      }
      if (response.status === 404) {
        artifact.current = null;
        command.current = null;
        setIsError(true);
        setMessage("Bản xuất đã hết hạn hoặc không còn khả dụng. Hãy tạo lại.");
        return;
      }
      if (response.status === 429) {
        setIsError(true);
        setMessage("Yêu cầu quá nhanh. Vui lòng thử lại sau.");
        return;
      }
      if (!response.ok) throw new Error();
      const url = URL.createObjectURL(await response.blob());
      const link = document.createElement("a");
      link.href = url;
      link.download = "ourspace-profile-preferences.json";
      document.body.appendChild(link);
      link.click();
      link.remove();
      window.setTimeout(() => URL.revokeObjectURL(url), 1000);
      artifact.current = null;
      command.current = null;
      setIsError(false);
      setMessage("Đã chuyển tệp hồ sơ và thiết lập cho trình duyệt tải xuống.");
    } catch {
      setIsError(true);
      setMessage("Không thể tải tệp. Vui lòng thử lại.");
    } finally {
      running.current = false;
      setBusy(false);
    }
  }

  async function createScopeExport(scope: "personal" | "shared") {
    if (running.current) return;
    running.current = true;
    setBusy(true);
    setMessage("");
    setIsError(false);
    try {
      scopeCommands.current[scope] ??= crypto.randomUUID();
      const response = await fetch("/api/export/create", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({
          commandId: scopeCommands.current[scope],
          scope,
        }),
        cache: "no-store",
      });
      if (response.status === 401) {
        setExpired(true);
        setJobs([]);
        return;
      }
      if (response.status === 403) {
        setIsError(true);
        setMessage(
          scope === "shared"
            ? "Bạn chưa có không gian chung hợp lệ để xuất dữ liệu chia sẻ."
            : "Không có quyền tạo bản xuất.",
        );
        return;
      }
      if (response.status === 409) {
        scopeCommands.current[scope] = null;
        setIsError(true);
        setMessage("Xung đột yêu cầu xuất dữ liệu. Vui lòng thử lại.");
        return;
      }
      if (response.status === 429) {
        setIsError(true);
        setMessage("Yêu cầu quá nhanh. Vui lòng thử lại sau.");
        return;
      }
      if (!response.ok) throw new Error();
      scopeCommands.current[scope] = null;
      await loadJobs();
      setIsError(false);
      setMessage(
        scope === "personal"
          ? "Đã tạo gói xuất dữ liệu cá nhân."
          : "Đã tạo gói xuất dữ liệu chia sẻ.",
      );
    } catch {
      setIsError(true);
      setMessage("Không thể tạo bản xuất. Vui lòng thử lại.");
    } finally {
      running.current = false;
      setBusy(false);
    }
  }

  async function downloadScopeJob(jobId: string, scope: string) {
    if (running.current) return;
    running.current = true;
    setBusy(true);
    setMessage("");
    setIsError(false);
    try {
      const response = await fetch(
        `/api/export/download?jobId=${encodeURIComponent(jobId)}`,
        { cache: "no-store" },
      );
      if (response.status === 401) {
        setExpired(true);
        setJobs([]);
        return;
      }
      if (response.status === 404) {
        setIsError(true);
        setMessage("Bản xuất đã hết hạn hoặc không còn khả dụng.");
        return;
      }
      if (response.status === 429) {
        setIsError(true);
        setMessage("Yêu cầu quá nhanh. Vui lòng thử lại sau.");
        return;
      }
      if (!response.ok) throw new Error();
      const url = URL.createObjectURL(await response.blob());
      const link = document.createElement("a");
      link.href = url;
      link.download = `ourspace-export-${scope}.json`;
      document.body.appendChild(link);
      link.click();
      link.remove();
      window.setTimeout(() => URL.revokeObjectURL(url), 1000);
      setIsError(false);
      setMessage("Đã tải gói dữ liệu đã kiểm tra lại quyền truy cập.");
    } catch {
      setIsError(true);
      setMessage("Không thể tải gói xuất. Vui lòng thử lại.");
    } finally {
      running.current = false;
      setBusy(false);
    }
  }

  return (
    <section className="account-card" aria-busy={busy}>
      <h1>Xuất dữ liệu</h1>
      <h2>Hồ sơ và thiết lập cá nhân</h2>
      <p>
        Tệp JSON gồm tên hiển thị, biệt danh, ngày sinh, giới thiệu và thiết lập
        giao diện của bạn. Không gồm ảnh, nội dung các phân hệ hoặc dữ liệu
        Partner.
      </p>
      <p>
        Bản xuất có thể tải trong một giờ kể từ khi tạo. Mỗi lần tải cần phiên
        đăng nhập hợp lệ và kiểm tra lại quyền thực tế.
      </p>
      {message && (
        <p
          role={isError ? "alert" : "status"}
          className={isError ? "form-message form-error" : "form-message"}
        >
          {message}
        </p>
      )}
      {expired ? (
        <Link href="/account">Đăng nhập lại</Link>
      ) : (
        <div className="session-actions">
          <button
            type="button"
            className="button primary"
            disabled={busy}
            onClick={() => void download()}
          >
            {busy ? "Đang chuẩn bị…" : "Tải hồ sơ và thiết lập"}
          </button>
          <button
            type="button"
            className="button"
            disabled={busy}
            onClick={() => void createScopeExport("personal")}
          >
            Tạo bản xuất dữ liệu cá nhân
          </button>
          <button
            type="button"
            className="button"
            disabled={busy}
            onClick={() => void createScopeExport("shared")}
          >
            Tạo bản xuất dữ liệu chia sẻ
          </button>
        </div>
      )}
      <h2>Xuất dữ liệu M01–M09 theo quyền</h2>
      <p>
        Mỗi gói xuất kèm manifest kiểm kê số mục, tự động loại trừ dữ liệu
        Private của Partner, mật khẩu/token/MFA/mã khôi phục và nội dung
        Sealed/Secret chưa được phép mở. Quyền được kiểm tra lại cả khi tạo lẫn
        khi tải.
      </p>
      {!expired && (
        <>
          <h2>Lịch sử yêu cầu xuất toàn bộ</h2>
          {loadingJobs ? (
            <p>Đang tải lịch sử…</p>
          ) : jobs.length === 0 ? (
            <p>Chưa có yêu cầu xuất nào.</p>
          ) : (
            <ul>
              {jobs.map((job) => (
                <li key={job.id}>
                  <strong>
                    {job.scope === "personal" ? "Cá nhân" : "Chia sẻ"}
                  </strong>
                  :{" "}
                  {job.status === "failed"
                    ? "Thất bại"
                    : job.status === "completed"
                      ? "Hoàn tất"
                      : "Đang xử lý"}{" "}
                  {job.status === "completed" && job.result_ref && (
                    <button
                      type="button"
                      className="button"
                      disabled={busy}
                      onClick={() => void downloadScopeJob(job.id, job.scope)}
                    >
                      Tải gói JSON
                    </button>
                  )}
                </li>
              ))}
            </ul>
          )}
        </>
      )}
    </section>
  );
}
