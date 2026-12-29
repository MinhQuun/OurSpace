import { useState } from "react";
import {
  call,
  errorText,
  list,
  useCommand,
  type Act,
  type Row,
} from "./workspace-client";

const endpoint = "/api/special-moments/deletion-requests";
const states: Record<string, string> = {
  requested: "Đã tiếp nhận",
  under_review: "Đang xem xét",
  approved: "Đã duyệt",
  partially_approved: "Đã duyệt một phần",
  rejected: "Đã từ chối",
  processing: "Đang xử lý",
  completed: "Đã hoàn tất xử lý",
  failed: "Xử lý không thành công",
};
export function DeletionRequests({
  requests,
  busy,
  act,
}: {
  requests: Row[];
  busy: boolean;
  act: Act;
}) {
  const command = useCommand();
  const [scope, setScope] = useState("personal");
  const [media, setMedia] = useState("");
  const [query, setQuery] = useState("");
  const [choices, setChoices] = useState<Row[] | null>(null);
  const [confirmed, setConfirmed] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  function clear() {
    setMedia("");
    setConfirmed(false);
    setChoices(null);
    setError("");
  }
  async function search() {
    clear();
    setLoading(true);
    try {
      const data = await call(endpoint, {
        action: "search",
        media: query.trim(),
      });
      setChoices(list(data.sources));
    } catch (e) {
      setError(
        errorText[e instanceof Error ? e.message : "unavailable"] ??
          errorText.unavailable,
      );
    } finally {
      setLoading(false);
    }
  }
  const limited = busy || loading;
  const ready = confirmed && (scope === "personal" || !!media);
  return (
    <section className="grid items-start gap-5 lg:grid-cols-2">
      <div className="space-y-4 rounded-xl border p-4">
        <h2 className="font-semibold">Yêu cầu xóa dữ liệu cá nhân</h2>
        <p className="text-sm">
          Bạn có thể yêu cầu xem xét dữ liệu gốc, các bản sao, bản đã niêm phong
          và bản sao lưu liên quan. Yêu cầu này không hủy hộp chung, mở hộp hay
          xóa phần đóng góp của người khác.
        </p>
        <fieldset disabled={limited} className="space-y-3">
          <legend className="font-medium">Phạm vi cần xem xét</legend>
          <label className="flex min-h-11 items-center gap-2">
            <input
              name="scope"
              type="radio"
              checked={scope === "personal"}
              onChange={() => {
                clear();
                setScope("personal");
              }}
            />
            Dữ liệu của tôi trong Khoảnh khắc đặc biệt
          </label>
          <label className="flex min-h-11 items-center gap-2">
            <input
              name="scope"
              type="radio"
              checked={scope === "media"}
              onChange={() => {
                clear();
                setScope("media");
              }}
            />
            Một ảnh hoặc video của tôi
          </label>
          {scope === "media" && (
            <>
              <form
                className="flex flex-wrap items-end gap-2"
                onSubmit={(e) => {
                  e.preventDefault();
                  if (query.trim() && !limited) void search();
                }}
              >
                <label className="min-w-0 flex-1 text-sm">
                  Tên ảnh hoặc video
                  <input
                    className="block min-h-11 w-full rounded border p-2"
                    required
                    maxLength={100}
                    value={query}
                    onChange={(e) => {
                      clear();
                      setQuery(e.target.value);
                    }}
                  />
                </label>
                <button
                  className="min-h-11 rounded border px-3"
                  disabled={!query.trim()}
                >
                  {loading ? "Đang tìm…" : "Tìm tệp"}
                </button>
              </form>
              {error && <p role="alert">{error}</p>}
              {choices?.length === 0 && (
                <p role="status">Không tìm thấy tệp của bạn.</p>
              )}
              {!!choices?.length && (
                <label className="block text-sm">
                  Chọn tệp
                  <select
                    className="block min-h-11 w-full rounded border p-2"
                    value={media}
                    onChange={(e) => {
                      setMedia(e.target.value);
                      setConfirmed(false);
                    }}
                  >
                    <option value="">Chưa chọn</option>
                    {choices.map((c) => (
                      <option key={String(c.id)} value={String(c.id)}>
                        {String(c.title)} · {String(c.id).slice(0, 8)}
                      </option>
                    ))}
                  </select>
                </label>
              )}
            </>
          )}
          <label className="flex min-h-11 items-center gap-2 text-sm">
            <input
              type="checkbox"
              checked={confirmed}
              onChange={(e) => setConfirmed(e.target.checked)}
            />
            Tôi hiểu đây là yêu cầu xem xét. Dữ liệu chưa được xóa.
          </label>
          <button
            type="button"
            className="min-h-11 rounded bg-rose-800 px-4 text-white disabled:opacity-50"
            disabled={!ready}
            onClick={async () => {
              if (
                await act(
                  () =>
                    command(endpoint, {
                      action: "request",
                      scope,
                      mediaId: media || null,
                      confirmed: true,
                    }),
                  "Đã ghi nhận yêu cầu. Dữ liệu chưa được xóa.",
                )
              ) {
                clear();
                setQuery("");
              }
            }}
          >
            Gửi yêu cầu xem xét
          </button>
        </fieldset>
      </div>
      <div className="space-y-3 rounded-xl border p-4">
        <h2 className="font-semibold">Yêu cầu của tôi</h2>
        <p className="text-sm">
          Thời hạn và ngoại lệ đối với bản sao lưu đang chờ phê duyệt. Gửi lại
          cùng phạm vi khi đang chờ sẽ giữ nguyên mã yêu cầu.
        </p>
        {!requests.length && <p>Chưa có yêu cầu nào.</p>}
        {requests.map((row) => (
          <article
            key={String(row.id)}
            className="space-y-1 rounded border p-3 text-sm"
          >
            <h3 className="font-medium">
              {row.scope === "media" ? "Ảnh hoặc video" : "Dữ liệu cá nhân"}
            </h3>
            <p>
              {states[String(row.state)] ?? "Chưa xác định"} ·{" "}
              {new Date(String(row.updated_at)).toLocaleString("vi-VN")}
            </p>
            <p className="break-all text-xs">Mã yêu cầu {String(row.id)}</p>
          </article>
        ))}
      </div>
    </section>
  );
}
