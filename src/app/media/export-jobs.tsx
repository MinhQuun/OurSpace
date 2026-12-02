"use client";

import { useEffect, useState } from "react";
import styles from "./export-jobs.module.css";

type Job = {
  id: string;
  scope: "selection" | "album" | "library";
  status: "queued" | "processing" | "completed" | "failed" | "cancelled" | "expired";
  item_count: number;
  exported_count: number;
  skipped_count: number;
  created_at: string;
  completed_at: string | null;
  expires_at: string | null;
};

const labels: Record<Job["status"], string> = {
  queued: "Đang chờ xử lý",
  processing: "Đang tạo gói ZIP",
  completed: "Đã sẵn sàng",
  failed: "Không thể tạo gói",
  cancelled: "Đã hủy",
  expired: "Đã hết hạn",
};

export default function MediaExportJobs({
  mediaIds,
  albumId,
  library = false,
}: {
  mediaIds?: string[];
  albumId?: string;
  library?: boolean;
}) {
  const [jobs, setJobs] = useState<Job[]>([]);
  const [busy, setBusy] = useState(false);
  const [cancelling, setCancelling] = useState<string | null>(null);
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");
  const [refresh, setRefresh] = useState(0);
  const canCreate = library || (albumId ? true : !!mediaIds?.length && mediaIds.length <= 100);

  useEffect(() => {
    const controller = new AbortController();
    let timer: ReturnType<typeof setTimeout> | undefined;
    const load = async () => {
      try {
        const response = await fetch("/api/media/export", {
          credentials: "same-origin",
          cache: "no-store",
          signal: controller.signal,
        });
        if (!response.ok) throw new Error();
        const data = (await response.json()) as { jobs: Job[] };
        setJobs(data.jobs);
        if (data.jobs.some((job) => job.status === "queued" || job.status === "processing"))
          timer = setTimeout(() => void load(), 2500);
      } catch {
        if (!controller.signal.aborted) setError("Không tải được trạng thái gói xuất.");
      }
    };
    void load();
    return () => {
      controller.abort();
      if (timer) clearTimeout(timer);
    };
  }, [refresh]);

  async function createExport() {
    if (!canCreate || busy) return;
    setBusy(true);
    setError("");
    setMessage("");
    try {
      const response = await fetch("/api/media/export", {
        method: "POST",
        credentials: "same-origin",
        cache: "no-store",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(library
          ? { commandId: crypto.randomUUID(), scope: "library" }
          : albumId
            ? { commandId: crypto.randomUUID(), scope: "album", albumId }
            : { commandId: crypto.randomUUID(), scope: "selection", mediaIds }),
      });
      if (!response.ok) throw new Error();
      setMessage("Đã gửi yêu cầu. Gói sẽ xuất hiện ở trạng thái bên dưới khi sẵn sàng.");
      setRefresh((value) => value + 1);
    } catch {
      setError("Không gửi được yêu cầu xuất. Hãy thử lại sau.");
    } finally {
      setBusy(false);
    }
  }

  async function cancelExport(jobId: string) {
    if (cancelling) return;
    setCancelling(jobId);
    setError("");
    setMessage("");
    try {
      const response = await fetch(`/api/media/export/${jobId}/cancel`, {
        method: "POST",
        credentials: "same-origin",
        cache: "no-store",
      });
      if (!response.ok) throw new Error();
      setMessage("Đã hủy gói xuất.");
      setRefresh((value) => value + 1);
    } catch {
      setError("Không thể hủy gói xuất này.");
    } finally {
      setCancelling(null);
    }
  }

  return (
    <section className={styles.panel} aria-label="Xuất media">
      <div className={styles.actions}>
        <button type="button" disabled={!canCreate || busy} onClick={() => void createExport()}>
          {busy ? "Đang gửi…" : library ? "Xuất toàn bộ thư viện" : albumId ? "Tạo gói ZIP album" : "Tạo gói ZIP media đã chọn"}
        </button>
        {!albumId && mediaIds && mediaIds.length > 100 && (
          <span role="note">Mỗi gói chọn tối đa 100 media. Album có thể xuất tối đa 1.000 mục.</span>
        )}
        {library && (
          <span role="note">
            Gói thư viện hỗ trợ tối đa 65.534 media theo giới hạn mục ZIP32 và 500 MiB; yêu cầu vượt giới hạn bị từ chối, không bị cắt bớt.
          </span>
        )}
      </div>
      {message && <p role="status">{message}</p>}
      {error && <p role="alert">{error}</p>}
      {jobs.length > 0 && (
        <ul className={styles.jobs} aria-label="Các gói xuất gần đây">
          {jobs.slice(0, 5).map((job) => (
            <li key={job.id}>
              <span>{job.scope === "library" ? "Toàn bộ thư viện" : job.scope === "album" ? "Album" : "Media đã chọn"}: {labels[job.status]}</span>
              <span>{job.exported_count}/{job.item_count} đã đóng gói · {job.skipped_count} bỏ qua</span>
              {(job.status === "queued" || job.status === "processing") && (
                <button
                  type="button"
                  disabled={cancelling !== null}
                  onClick={() => void cancelExport(job.id)}
                >
                  {cancelling === job.id ? "Đang hủy…" : "Hủy gói xuất"}
                </button>
              )}
              {job.status === "completed" && (
                <a href={`/api/media/export/${job.id}`} download>
                  Tải gói ZIP
                </a>
              )}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
