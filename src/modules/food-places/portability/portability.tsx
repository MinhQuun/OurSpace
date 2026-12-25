"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { request } from "../client";
import styles from "../places.module.css";

type Job = {
  id: string;
  purpose: "backup" | "export" | "restore";
  scope: "personal" | "shared";
  created: string;
  outcome?: {
    restored: number;
    unavailable: number;
    missingMedia: number;
    withheldGrants: number;
    permissions: string;
  };
};

export function PlacePortability() {
  const [jobs, setJobs] = useState<Job[]>([]);
  const [scope, setScope] = useState<"personal" | "shared">("personal");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const retry = useRef<{ key: string; id: string } | null>(null);
  async function load() {
    const r = await request<{ jobs: Job[] }>({ view: "portability" });
    setJobs(r.jobs);
  }
  useEffect(() => {
    void request<{ jobs: Job[] }>({ view: "portability" })
      .then((r) => setJobs(r.jobs))
      .catch(() => setError("Chưa thể tải lịch sử."));
  }, []);
  async function create(purpose: Job["purpose"], source?: Job) {
    if (
      busy ||
      !confirm(
        purpose === "restore"
          ? "Khôi phục các mục còn thiếu từ bản sao lưu? Quyền hiện tại được giữ nguyên."
          : "Xác nhận tạo " +
              (purpose === "backup" ? "bản sao lưu" : "bản xuất") +
              " M03?",
      )
    )
      return;
    const body = {
      op: "portability." + purpose,
      scope: source?.scope ?? scope,
      source: source?.id,
      confirmed: true,
    };
    const key = JSON.stringify(body);
    if (retry.current?.key !== key)
      retry.current = { key, id: crypto.randomUUID() };
    setBusy(true);
    setError("");
    try {
      await request({}, { ...body, commandId: retry.current.id });
      retry.current = null;
      await load();
    } catch (e) {
      setError(e instanceof Error ? e.message : "Chưa thể xử lý yêu cầu.");
    } finally {
      setBusy(false);
    }
  }
  async function download(job: Job) {
    setBusy(true);
    setError("");
    try {
      const data = await request<unknown>({ view: "export", job: job.id });
      const url = URL.createObjectURL(
        new Blob([JSON.stringify(data, null, 2)], { type: "application/json" }),
      );
      const a = document.createElement("a");
      a.href = url;
      a.download = "ourspace-food-places-" + job.scope + ".json";
      a.click();
      window.setTimeout(() => URL.revokeObjectURL(url), 1000);
    } catch (e) {
      setError(e instanceof Error ? e.message : "Chưa thể tải bản xuất.");
    } finally {
      setBusy(false);
    }
  }
  return (
    <main className={styles.shell}>
      <Link href="/places">Địa điểm và hẹn hò</Link>
      <h1>Sao lưu và xuất dữ liệu M03</h1>
      <p>
        Bản xuất kiểm tra quyền hiện tại. Phục hồi giữ dữ liệu hiện có và quyền
        đang áp dụng.
      </p>
      <label>
        Phạm vi
        <select
          value={scope}
          onChange={(e) => setScope(e.target.value as typeof scope)}
        >
          <option value="personal">Cá nhân</option>
          <option value="shared">Chia sẻ được phép xem</option>
        </select>
      </label>
      <button disabled={busy} onClick={() => void create("backup")}>
        Tạo bản sao lưu M03
      </button>
      <button disabled={busy} onClick={() => void create("export")}>
        Tạo bản xuất M03
      </button>
      <p>
        <Link href="/account/trash">Thùng rác và khôi phục</Link>
      </p>
      {error && <p role="alert">{error}</p>}
      <h2>Lịch sử</h2>
      <ul>
        {jobs.map((job) => (
          <li key={job.id}>
            {job.purpose === "backup"
              ? "Sao lưu"
              : job.purpose === "export"
                ? "Xuất"
                : "Phục hồi"}
            {" · "}
            {job.scope === "personal" ? "Cá nhân" : "Chia sẻ"} ·{" "}
            {new Date(job.created).toLocaleString("vi-VN")}
            {job.purpose === "backup" && (
              <button
                disabled={busy}
                onClick={() => void create("restore", job)}
              >
                Phục hồi bản này
              </button>
            )}
            {job.purpose === "export" && (
              <button disabled={busy} onClick={() => void download(job)}>
                Tải JSON
              </button>
            )}
            {job.outcome && (
              <p>
                Đã khôi phục {job.outcome.restored} mục.{" "}
                {job.outcome.unavailable} mục và {job.outcome.missingMedia}{" "}
                Media không khả dụng. {job.outcome.withheldGrants} quyền cũ chưa
                được cấp lại.
              </p>
            )}
          </li>
        ))}
      </ul>
    </main>
  );
}
