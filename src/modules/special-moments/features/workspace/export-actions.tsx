import { useEffect, useRef, useState } from "react";
import { list, type Row } from "./workspace-client";

const labels: Record<string, string> = {
  "export.create": "Tạo bản xuất",
  "backup.create": "Tạo bản sao lưu",
  "backup.restore": "Khôi phục từ bản sao lưu",
  "trash.item.create": "Chuyển vào thùng rác",
  "trash.item.restore": "Khôi phục từ thùng rác",
  "capsule.ask": "Đề nghị hủy hộp",
  "capsule.keep": "Giữ hộp thời gian",
  "capsule.cancel": "Hủy hộp thời gian",
  "capsule.open": "Mở hộp thời gian",
  "capsule.archive": "Lưu trữ hộp thời gian",
  "capsule.seal.full": "Niêm phong hộp thời gian",
  "letter.schedule": "Hẹn giờ trao thư",
  "letter.deliver": "Trao thư",
  "letter.cancel": "Hủy trao thư",
  "letter.open": "Mở thư",
  "moment.create": "Tạo khoảnh khắc",
  "moment.update": "Cập nhật khoảnh khắc",
  "moment.share": "Chia sẻ khoảnh khắc",
  "moment.revoke": "Thu hồi quyền",
  "moment.perspective": "Ghi cảm nhận",
  "story.attach": "Thêm liên kết",
  "story.detach": "Gỡ liên kết",
  "item.resume": "Xác nhận tiếp tục",
};
const button = "rounded-full border px-3 py-2 text-sm disabled:opacity-50";

export function ExportActions({ jobs }: { jobs: Row[] }) {
  const [preview, setPreview] = useState<Row | null>(null);
  const [history, setHistory] = useState<Row[] | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const request = useRef<AbortController | null>(null);
  useEffect(() => {
    function clear() {
      request.current?.abort();
      setPreview(null);
      setHistory(null);
      setBusy(false);
    }
    function visibility() {
      if (document.hidden) clear();
    }
    document.addEventListener("visibilitychange", visibility);
    window.addEventListener("pagehide", clear);
    return () => {
      request.current?.abort();
      document.removeEventListener("visibilitychange", visibility);
      window.removeEventListener("pagehide", clear);
    };
  }, []);

  async function read(id?: unknown, download = false) {
    request.current?.abort();
    const current = new AbortController();
    request.current = current;
    setBusy(true);
    setPreview(null);
    setHistory(null);
    setError("");
    try {
      const query = id
        ? "job=" +
          encodeURIComponent(String(id)) +
          (download ? "&download=1" : "")
        : "history=1";
      const response = await fetch("/api/special-moments/export?" + query, {
        cache: "no-store",
        signal: current.signal,
      });
      if (!response.ok)
        throw new Error(response.status === 403 ? "denied" : "unavailable");
      if (download) {
        if (
          !response.headers
            .get("content-disposition")
            ?.startsWith("attachment;")
        )
          throw new Error();
        const file = await response.blob();
        if (current.signal.aborted) return;
        const link = document.createElement("a");
        link.href = URL.createObjectURL(file);
        link.download = "ourspace-moments.json";
        link.click();
        window.setTimeout(() => URL.revokeObjectURL(link.href), 0);
      } else {
        const result = await response.json();
        if (current.signal.aborted) return;
        if (!id && Array.isArray(result.history))
          setHistory(list(result.history));
        else if (id && result.payload) setPreview(result.payload);
        else throw new Error();
      }
    } catch (e) {
      if (!current.signal.aborted)
        setError(
          e instanceof Error && e.message === "denied"
            ? "Bản xuất không còn khả dụng. Hãy tạo bản mới theo quyền hiện tại."
            : "Chưa tải được dữ liệu. Hãy thử lại.",
        );
    } finally {
      if (!current.signal.aborted) setBusy(false);
    }
  }
  return (
    <>
      <p className="text-sm text-neutral-600">
        Chỉ xuất hộp bạn đã mở và còn quyền xem. Bản JSON không chứa tệp ảnh,
        video hoặc bất ngờ bí mật. Thu hồi quyền không xóa bản đã tải về.
      </p>
      {jobs.map((job) => (
        <div
          key={String(job.id)}
          className="flex flex-wrap items-center justify-between gap-2 rounded border p-3 text-sm"
        >
          <span>
            {String(job.scope)} ·{" "}
            {new Date(String(job.created_at)).toLocaleString("vi-VN")}
          </span>
          <div className="flex gap-2">
            <button
              type="button"
              className={button}
              disabled={busy}
              onClick={() => void read(job.id)}
            >
              Xem
            </button>
            <button
              type="button"
              className={button}
              disabled={busy}
              onClick={() => void read(job.id, true)}
            >
              Tải JSON
            </button>
          </div>
        </div>
      ))}
      {preview && (
        <>
          <button
            type="button"
            className={button}
            onClick={() => setPreview(null)}
          >
            Đóng bản xem
          </button>
          <pre className="max-h-72 overflow-auto whitespace-pre-wrap rounded bg-neutral-100 p-2 text-xs [overflow-wrap:anywhere]">
            {JSON.stringify(preview, null, 2)}
          </pre>
        </>
      )}
      <div className="border-t pt-3">
        <button
          type="button"
          className={button}
          disabled={busy}
          onClick={() => (history ? setHistory(null) : void read())}
        >
          {history ? "Đóng lịch sử" : "Xem lịch sử cá nhân"}
        </button>
        {busy && <p role="status">Đang kiểm tra quyền…</p>}
        {error && <p role="alert">{error}</p>}
        {history && (
          <section aria-label="Lịch sử cá nhân">
            <p className="py-2 text-sm">
              Tối đa 50 thao tác gần nhất, đã ẩn nội dung và tên riêng.
            </p>
            {!history.length && <p>Chưa có thao tác.</p>}
            <ol className="max-h-80 divide-y overflow-auto text-sm">
              {history.map((row, i) => (
                <li
                  key={i}
                  className="flex flex-wrap justify-between gap-2 py-2"
                >
                  <span>{labels[String(row.action)] ?? "Cập nhật"}</span>
                  <time dateTime={String(row.recorded_at)}>
                    {new Date(String(row.recorded_at)).toLocaleString("vi-VN")}
                  </time>
                </li>
              ))}
            </ol>
          </section>
        )}
      </div>
    </>
  );
}
