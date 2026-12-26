import { useEffect, useState } from "react";
import type { ExportJob } from "../model";
import styles from "../workspace.module.css";

const scopeLabels: Record<ExportJob["scope"], string> = {
  all: "Tất cả mục được xem",
  personal: "Chỉ mục riêng tư",
  shared: "Chỉ mục chia sẻ",
  item: "Một mục cụ thể",
};

export function ExportPanel({ refreshKey }: { refreshKey: number }) {
  const [scope, setScope] = useState<"all" | "personal" | "shared">("all");
  const [jobs, setJobs] = useState<ExportJob[]>([]);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState("");
  const [error, setError] = useState("");
  const [version, setVersion] = useState(0);

  useEffect(() => {
    const controller = new AbortController();
    fetch("/api/bucket-list?view=export_jobs", {
      cache: "no-store",
      signal: controller.signal,
    })
      .then(async (res) => {
        if (!res.ok) throw new Error(String(res.status));
        const list: ExportJob[] = await res.json();
        if (!controller.signal.aborted) setJobs(list);
      })
      .catch(() => {
        if (!controller.signal.aborted) setJobs([]);
      });
    return () => controller.abort();
  }, [refreshKey, version]);

  async function createJob() {
    setBusy(true);
    setStatus("");
    setError("");
    try {
      const response = await fetch("/api/bucket-list", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          commandId: crypto.randomUUID(),
          op: "export.create",
          scope,
          confirmed: true,
        }),
      });
      if (!response.ok) throw new Error(String(response.status));
      setStatus("Đã tạo yêu cầu xuất. Quyền sẽ được kiểm tra lại khi tải.");
      setVersion((value) => value + 1);
    } catch {
      setError("Không tạo được yêu cầu xuất dữ liệu.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section aria-label="Xuất dữ liệu có cấu trúc">
      <h2>Xuất dữ liệu theo quyền</h2>
      <p>
        Tệp JSON chỉ chứa dữ liệu và tham chiếu bạn có quyền xem tại thời điểm
        tải. Không bao gồm tệp gốc M02 hoặc số liệu riêng M07.
      </p>
      <div className={styles.row}>
        <label>
          Phạm vi xuất
          <select
            value={scope}
            onChange={(event) =>
              setScope(event.target.value as "all" | "personal" | "shared")
            }
          >
            <option value="all">Tất cả mục được xem</option>
            <option value="personal">Chỉ mục riêng tư</option>
            <option value="shared">Chỉ mục chia sẻ</option>
          </select>
        </label>
        <button type="button" disabled={busy} onClick={() => void createJob()}>
          {busy ? "Đang tạo…" : "Tạo bản xuất JSON"}
        </button>
        <a href="/api/bucket-list?view=export" download>
          Tải trực tiếp
        </a>
      </div>
      {status && <p role="status">{status}</p>}
      {error && <p role="alert">{error}</p>}
      {jobs.length > 0 && (
        <ul>
          {jobs.map((job) => (
            <li key={job.id}>
              {scopeLabels[job.scope]} ·{" "}
              {new Date(job.createdAt).toLocaleString("vi")} ·{" "}
              <a href={"/api/bucket-list?view=export&job=" + job.id} download>
                Tải tệp JSON
              </a>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
