"use client";

import Link from "next/link";
import { useRef, useState, type FormEvent } from "react";
import { dateKey } from "../month-view/calendar-dates";
import { choices, type CalendarResults, type Filters } from "./calendar-search";
import styles from "./calendar-search.module.css";

const labels = {
  calendar: "Lịch", kind: "Loại dữ liệu", category: "Danh mục", status: "Trạng thái",
  creator: "Người tạo", participant: "Người tham gia", recurrence: "Lặp lại",
  reminder: "Lời nhắc của tôi", module: "Liên kết",
};
const keys = Object.keys(labels) as Array<keyof typeof choices>;

function initialRange() {
  const now = new Date();
  return {
    from: dateKey(new Date(now.getFullYear(), now.getMonth(), 1)),
    through: dateKey(new Date(now.getFullYear(), now.getMonth()+1, 0)),
  };
}

export default function CalendarSearch() {
  const [filters, setFilters] = useState<Filters>(initialRange);
  const [results, setResults] = useState<CalendarResults | null>(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const dialog = useRef<HTMLDialogElement>(null);

  function change(patch: Partial<Filters>) {
    setResults(null);
    setError("");
    setFilters({ ...filters, ...patch });
  }

  async function run(download: boolean) {
    setBusy(true);
    setError("");
    setResults(null);
    try {
      const response = await fetch(download ? "/api/calendar/export" : "/api/calendar/search", {
        method: "POST", cache: "no-store", headers: { "Content-Type": "application/json" },
        body: JSON.stringify(filters),
      });
      if (!response.ok) {
        setError(response.status === 401 ? "Đăng nhập để tra cứu lịch." :
          response.status === 400 ? "Kiểm tra bộ lọc và chọn khoảng ngày cách nhau tối đa 366 ngày." :
          "Không thể đọc lịch. Hãy kiểm tra quyền truy cập và thử lại.");
        return;
      }
      const data: CalendarResults = await response.json();
      if (download) {
        const url = URL.createObjectURL(new Blob([JSON.stringify(data, null, 2)], { type: "application/json" }));
        const link = document.createElement("a");
        link.href = url;
        link.download = "lich-" + filters.from + "-" + filters.through + ".json";
        link.click();
        window.setTimeout(() => URL.revokeObjectURL(url), 1000);
      }
      setResults(data);
    } catch {
      setError("Chưa tải được dữ liệu. Kiểm tra kết nối và thử lại.");
    } finally {
      setBusy(false);
    }
  }

  function submit(event: FormEvent) {
    event.preventDefault();
    void run(false);
  }

  return <main className={styles.page}>
    <Link href="/calendar">← Quay lại lịch</Link>
    <h1>Tìm kiếm và xuất lịch</h1>
    <form onSubmit={submit}>
      <fieldset disabled={busy}>
        <label>Tên sự kiện hoặc ngày kỷ niệm
          <input type="search" maxLength={200} value={filters.query ?? ""}
            onChange={(e) => change({ query: e.target.value })} />
        </label>
        <div className={styles.row}>
          <label>Địa điểm<input type="search" maxLength={300} value={filters.location ?? ""}
            onChange={(e) => change({ location: e.target.value || undefined })} /></label>
          <label>Từ ngày<input type="date" required value={filters.from}
            onChange={(e) => change({ from: e.target.value })} /></label>
          <label>Đến ngày<input type="date" required min={filters.from} value={filters.through}
            onChange={(e) => change({ through: e.target.value })} /></label>
          <button type="button" onClick={() => dialog.current?.showModal()}>Bộ lọc</button>
          <button type="button" onClick={() => { setFilters(initialRange()); setResults(null); setError(""); }}>Xóa tất cả</button>
        </div>
        <dialog ref={dialog} aria-labelledby="filter-title">
          <h2 id="filter-title">Lọc kết quả</h2>
          <div className={styles.grid}>
            {keys.map((key) => <label key={key}>{labels[key]}
              <select value={filters[key] ?? ""} onChange={(e) => change({ [key]: e.target.value || undefined })}>
                <option value="">Tất cả</option>
                {Object.entries(choices[key]).map(([id, title]) => <option key={id} value={id}>{title}</option>)}
              </select>
            </label>)}
          </div>
          <button type="button" onClick={() => dialog.current?.close()}>Áp dụng</button>
        </dialog>
        <div className={styles.row}>
          {keys.map((key) => filters[key] && <button key={key} type="button"
            onClick={() => change({ [key]: undefined })}>
            {labels[key]} · {Object.entries(choices[key]).find(([id]) => id === filters[key])?.[1]} ×
          </button>)}
        </div>
        <div className={styles.row}>
          <button type="submit">Tìm kiếm</button>
          <button type="button" onClick={() => void run(true)}>Xuất lịch JSON</button>
        </div>
      </fieldset>
    </form>
    <p>File chỉ chứa dữ liệu bạn có quyền xem tại thời điểm xuất theo bộ lọc đã chọn.</p>
    {error && <p role="alert">{error}</p>}
    {busy && <p role="status">Đang đọc lịch…</p>}
    {results && <section aria-label="Kết quả">
      {!results.events.length && !results.anniversaries.length && <p role="status">Không tìm thấy kết quả.</p>}
      {results.events.map((item) => <article key={item.id + (item.original_start_date ?? "")}>
        <Link href={"/calendar/events/" + item.id + (item.original_start_date ? "?occurrence=" + item.original_start_date : "")}>
          {item.title}
        </Link>
        {item.location && <span>{item.location}</span>}
        <span>{item.start_date} · {item.start_local ? item.start_local.slice(11,16) + " " + item.time_zone : "Cả ngày"} · {choices.status[item.status as keyof typeof choices.status]}</span>
      </article>)}
      {results.anniversaries.map((item) => <article key={item.id}>
        <details><summary>{item.name}</summary>
          <p>Ngày gốc {item.original_date} · {item.reference_timezone}</p>
        </details>
        <span>Kỷ niệm · {item.occurrences.join(", ")}</span>
      </article>)}
    </section>}
  </main>;
}
