import { useEffect, useState } from "react";
import type { Goal } from "./model";
import styles from "../workspace.module.css";

const tripStates: Record<string, string> = {
  dreaming: "Đang mơ ước",
  planning: "Đang lên kế hoạch",
  ready: "Sẵn sàng",
  in_progress: "Đang đi",
  completed: "Đã hoàn thành",
  cancelled: "Đã hủy",
  archived: "Đã lưu trữ",
};
export function linkedLabel(goal: Goal) {
  const data = goal.linked;
  if (!data || data.unavailable) return "Nguồn không khả dụng";
  if (goal.metric === "trip")
    return (
      data.name + " · " + (tripStates[data.status ?? ""] ?? "Chưa cập nhật")
    );
  return data.value + "/" + (goal.target ?? "?");
}

type Option = { id: string; name: string };

function SourcePicker({ trip, goal }: { trip: boolean; goal?: Goal }) {
  const [options, setOptions] = useState<Option[]>();
  const [failed, setFailed] = useState(false);
  const [retry, setRetry] = useState(0);
  const existing =
    goal && (goal.metric === "trip") === trip ? goal.linked : null;
  useEffect(() => {
    const request = new AbortController();
    fetch("/api/bucket-list?view=sources&kind=" + (trip ? "trip" : "place"), {
      cache: "no-store",
      signal: request.signal,
    })
      .then(async (response) => {
        if (!response.ok) throw new Error();
        const rows: Option[] = await response.json();
        if (!request.signal.aborted) setOptions(rows);
      })
      .catch(() => {
        if (!request.signal.aborted) setFailed(true);
      });
    return () => request.abort();
  }, [trip, retry]);
  const missing =
    existing?.unavailable ||
    !!(
      options &&
      existing?.id &&
      !options.some((option) => option.id === existing.id)
    );
  if (!options && (trip || existing?.id || existing?.unavailable))
    return (
      <>
        <input type="hidden" name="sourcePending" value="yes" />
        {failed ? (
          <button
            type="button"
            onClick={() => {
              setFailed(false);
              setRetry(retry + 1);
            }}
          >
            Thử tải lại nguồn
          </button>
        ) : (
          <p>Đang tải nguồn…</p>
        )}
      </>
    );
  return (
    <label>
      {trip ? "Chuyến đi M04" : "Địa điểm M03"}
      <select
        name="sourceId"
        defaultValue={missing ? "missing" : (existing?.id ?? "")}
      >
        {missing && (
          <option value="missing">
            Nguồn không còn khả dụng. Chọn lại để thay đổi.
          </option>
        )}
        <option value="">
          {trip ? "Chọn chuyến đi" : "Tất cả địa điểm được phép xem"}
        </option>
        {options?.map((option) => (
          <option key={option.id} value={option.id}>
            {option.name}
          </option>
        ))}
      </select>
      {failed && (
        <button
          type="button"
          onClick={() => {
            setFailed(false);
            setRetry(retry + 1);
          }}
        >
          Thử tải lại nguồn
        </button>
      )}
    </label>
  );
}

export function LinkedFields({ goal }: { goal?: Goal }) {
  const [metric, setMetric] = useState(goal?.metric ?? "places");
  const trip = metric === "trip";
  return (
    <>
      <div className={styles.grid}>
        <label>
          Nguồn dữ liệu
          <select
            name="metric"
            value={metric}
            onChange={(event) => setMetric(event.target.value as typeof metric)}
          >
            <option value="places">Địa điểm khác nhau (M03)</option>
            <option value="visits">Số lần ghé thăm (M03)</option>
            <option value="trip">Trạng thái chuyến đi (M04)</option>
          </select>
        </label>
        <SourcePicker key={trip ? "trip" : "place"} goal={goal} trip={trip} />
        {trip ? (
          <p>Chuyến đi hoàn thành vẫn cần xác nhận mục tiêu.</p>
        ) : (
          <>
            <label>
              Mục tiêu
              <input
                inputMode="decimal"
                name="target"
                defaultValue={goal?.target ?? ""}
              />
            </label>
            <label>
              Từ ngày
              <input
                type="date"
                name="from"
                defaultValue={goal?.from_date ?? ""}
              />
            </label>
            <label>
              Đến ngày
              <input
                type="date"
                name="until"
                defaultValue={goal?.until_date ?? ""}
              />
            </label>
            <label>
              Phạm vi người tham gia
              <select
                name="participant"
                defaultValue={goal?.participant ?? "visible"}
              >
                <option value="visible">Mọi dữ liệu được phép xem</option>
                <option value="owner">Chủ mục tiêu đã xác nhận tham gia</option>
              </select>
            </label>
          </>
        )}
      </div>
      <p>Chỉ tính các bản ghi nguồn mà tài khoản hiện tại được phép đọc.</p>
    </>
  );
}
