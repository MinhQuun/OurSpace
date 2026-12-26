import { useEffect, useState } from "react";
import { localDate } from "../goals/model";
import type { Filter, Insights } from "../model";
import styles from "../workspace.module.css";

export function InsightsPanel({
  refreshKey,
  onFilter,
}: {
  refreshKey: number;
  onFilter: (patch: Partial<Filter>) => void;
}) {
  const [scope, setScope] = useState<"all" | "personal" | "shared">("all");
  const [year, setYear] = useState("");
  const [category, setCategory] = useState("");
  const [data, setData] = useState<Insights>();
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    const params = new URLSearchParams({
      view: "insights",
      scope,
      today: localDate(),
    });
    if (year.trim()) params.set("year", year.trim());
    if (category.trim()) params.set("category", category.trim());
    fetch("/api/bucket-list?" + params.toString(), {
      cache: "no-store",
      signal: controller.signal,
    })
      .then(async (res) => {
        if (!res.ok) throw new Error(String(res.status));
        const json: Insights = await res.json();
        if (!controller.signal.aborted) {
          setData(json);
          setFailed(false);
        }
      })
      .catch(() => {
        if (!controller.signal.aborted) {
          setData(undefined);
          setFailed(true);
        }
      });
    return () => controller.abort();
  }, [scope, year, category, refreshKey]);

  return (
    <section aria-label="Thống kê theo quyền">
      <h2>Tổng quan & thống kê</h2>
      <p>
        Chỉ tính trên các mục bạn hiện có quyền xem. Không xếp hạng hay suy lộ
        mục riêng tư.
      </p>
      <div className={styles.grid}>
        <label>
          Phạm vi thống kê
          <select
            value={scope}
            onChange={(event) =>
              setScope(event.target.value as "all" | "personal" | "shared")
            }
          >
            <option value="all">Tất cả được phép xem</option>
            <option value="personal">Riêng tư</option>
            <option value="shared">Chia sẻ</option>
          </select>
        </label>
        <label>
          Năm
          <input
            inputMode="numeric"
            placeholder="Tất cả năm"
            value={year}
            maxLength={4}
            onChange={(event) =>
              setYear(event.target.value.replace(/\D/g, "").slice(0, 4))
            }
          />
        </label>
        <label>
          Danh mục thống kê
          <input
            placeholder="Tất cả danh mục"
            value={category}
            onChange={(event) => setCategory(event.target.value)}
          />
        </label>
      </div>
      {failed && (
        <p role="alert">Không tải được thống kê. Vui lòng thử làm mới.</p>
      )}
      {!failed && !data && <p>Đang tính thống kê…</p>}
      {data && (
        <>
          <div className={styles.grid}>
            <button
              type="button"
              className={styles.card}
              onClick={() =>
                onFilter({
                  section: "active",
                  kind: "wish",
                  scope: scope === "all" ? "" : scope,
                })
              }
            >
              <span>Ước muốn</span>
              <strong>{data.wishesTotal}</strong>
              <span>Đã thực hiện: {data.wishesFulfilled}</span>
            </button>
            <button
              type="button"
              className={styles.card}
              onClick={() =>
                onFilter({
                  section: "active",
                  kind: "goal",
                  state: "active",
                  scope: scope === "all" ? "" : scope,
                })
              }
            >
              <span>Mục tiêu đang thực hiện</span>
              <strong>{data.goalsActive}</strong>
              <span>
                Nháp: {data.goalsDraft} · Tạm dừng: {data.goalsPaused}
              </span>
            </button>
            <button
              type="button"
              className={styles.card}
              onClick={() =>
                onFilter({
                  section: "active",
                  kind: "goal",
                  state: "completed",
                  scope: scope === "all" ? "" : scope,
                })
              }
            >
              <span>Mục tiêu đã hoàn thành</span>
              <strong>{data.goalsCompleted}</strong>
              <span>Thành tựu: {data.achievementsTotal}</span>
            </button>
            <button
              type="button"
              className={styles.card}
              onClick={() =>
                onFilter({
                  section: "active",
                  kind: "goal",
                  state: "overdue",
                  scope: scope === "all" ? "" : scope,
                })
              }
            >
              <span>Quá hạn dự kiến</span>
              <strong>{data.goalsOverdue}</strong>
              <span>Mốc sắp tới: {data.milestonesUpcoming}</span>
            </button>
          </div>
          {data.missingMetricGoals > 0 && (
            <p>
              Có {data.missingMetricGoals} mục tiêu đang hoạt động chưa có dữ
              liệu đo hợp lệ hoặc nguồn không khả dụng (không tự quy đổi thành
              0%).
            </p>
          )}
          <p>Lưu trữ được phép xem: {data.archivedTotal}</p>
          {data.categories.length > 0 && (
            <div className={styles.row}>
              {data.categories.map((entry) => (
                <button
                  key={entry.name}
                  type="button"
                  onClick={() =>
                    onFilter({ section: "active", category: entry.name })
                  }
                >
                  {entry.name} ({entry.count})
                </button>
              ))}
            </div>
          )}
        </>
      )}
    </section>
  );
}
