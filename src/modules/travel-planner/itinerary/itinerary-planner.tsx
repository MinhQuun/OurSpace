"use client";

import { useCallback, useEffect, useState } from "react";
import { newCommandId, tripsRequest, TripApiError } from "../client";
import {
  buildDirectionsUrl,
  formatLocalDateTime,
  type TripDetail,
} from "../model";
import { SourceLinks } from "./source-links";
import { ActivityEditor } from "./activity-editor";
import {
  ACTIVITY_STATUSES,
  ACTIVITY_STATUS_LABELS,
  ACTIVITY_TYPE_LABELS,
  isReadablePlace,
  type ActivityItem,
  type ActivityStatus,
  type ItineraryData,
} from "./model";
import styles from "../travel.module.css";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

type Props = {
  trip: TripDetail;
  calendarOnly?: boolean;
  editable: boolean;
  onTripChanged: () => void;
};

export function ItineraryPlanner({
  trip,
  editable,
  onTripChanged,
  calendarOnly,
}: Props) {
  const [data, setData] = useState<ItineraryData | null>(null);
  const [mode, setMode] = useState<"planning" | "timeline">("planning");
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [addingForDay, setAddingForDay] = useState<string | null | undefined>(
    undefined,
  );
  const [editingActivity, setEditingActivity] = useState<ActivityItem | null>(
    null,
  );
  const [online, setOnline] = useState(true);
  const [dayFilter, setDayFilter] = useState("");
  const [reloadTick, setReloadTick] = useState(0);

  const reload = useCallback(() => {
    setReloadTick((v) => v + 1);
  }, []);

  useEffect(() => {
    function connected() {
      setOnline(true);
      reload();
    }
    function disconnected() {
      setOnline(false);
      setNotice(null);
    }
    window.addEventListener("online", connected);
    window.addEventListener("offline", disconnected);
    window.addEventListener("focus", reload);
    return () => {
      window.removeEventListener("online", connected);
      window.removeEventListener("offline", disconnected);
      window.removeEventListener("focus", reload);
    };
  }, [reload]);

  useEffect(() => {
    let active = true;
    Promise.resolve()
      .then(() => {
        if (!active) return null;
        setLoading(true);
        setError(null);
        return tripsRequest<ItineraryData>({
          view: "itinerary",
          id: trip.id,
        });
      })
      .then((res) => {
        if (active && res) setData(res);
      })
      .catch((err) => {
        if (active) {
          if (err instanceof TripApiError && [401, 403].includes(err.status))
            setData(null);
          setError(
            err instanceof TripApiError
              ? err.message
              : "Không thể tải lịch trình.",
          );
        }
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [trip.id, reloadTick]);

  async function runOp(fields: Record<string, unknown>, successMsg: string) {
    setError(null);
    setNotice(null);
    try {
      await tripsRequest({}, { commandId: newCommandId(), ...fields });
      setNotice(successMsg);
      reload();
      onTripChanged();
    } catch (err) {
      setError(
        err instanceof TripApiError ? err.message : "Thao tác thất bại.",
      );
    }
  }

  async function moveOrder(
    list: ActivityItem[],
    index: number,
    delta: -1 | 1,
    dayId: string | null,
  ) {
    const target = index + delta;
    if (target < 0 || target >= list.length) return;
    const next = [...list];
    const [moved] = next.splice(index, 1);
    next.splice(target, 0, moved);
    await runOp(
      {
        op: "activity.reorder",
        tripId: trip.id,
        dayId,
        baseOrder: list.map((item) => item.id),
        ids: next.map((item) => item.id),
      },
      "Đã cập nhật thứ tự hoạt động.",
    );
  }

  function renderActivityRow(
    act: ActivityItem,
    list: ActivityItem[],
    index: number,
    dayId: string | null,
  ) {
    const place = act.place;
    const directions = isReadablePlace(place)
      ? buildDirectionsUrl({
          address: place.address,
          coordinates: place.coordinates,
        })
      : null;

    return (
      <article key={act.id} className={styles.listItem}>
        <div className={styles.badgeRow}>
          <strong>{act.title}</strong>
          <span className={styles.badge}>
            {ACTIVITY_TYPE_LABELS[act.activityType]}
          </span>
          <span className={styles.badge}>
            {ACTIVITY_STATUS_LABELS[act.status]}
          </span>
          <span className={styles.badge}>
            {formatLocalDateTime(act.startLocal, act.timeZone)}
            {act.endLocal
              ? ` → ${act.endLocal.replace("T", " ").slice(0, 16)}`
              : ""}
          </span>
        </div>

        {place && "unavailable" in place && (
          <p className={styles.muted}>Địa điểm không còn khả dụng.</p>
        )}
        {isReadablePlace(place) && (
          <p className={styles.muted}>
            Địa điểm M03: <strong>{place.name}</strong>
            {place.address ? ` · ${place.address}` : ""}
            {directions && (
              <>
                {" · "}
                <a href={directions} target="_blank" rel="noopener noreferrer">
                  Chỉ đường
                </a>
              </>
            )}
          </p>
        )}
        {act.durationMinutes && <p>Dự kiến {act.durationMinutes} phút</p>}
        {act.completionNote && (
          <p>
            {act.completionNote} {act.actualTimeNote}
          </p>
        )}
        {act.notes && <p>{act.notes}</p>}
        <SourceLinks
          act={act}
          editable={editable}
          changed={() => {
            reload();
            onTripChanged();
          }}
        />

        {editable && (
          <div className={styles.actions}>
            <button
              type="button"
              className={styles.btn}
              onClick={() => {
                setAddingForDay(undefined);
                setEditingActivity(act);
              }}
            >
              Sửa
            </button>
            <button
              type="button"
              className={styles.btn}
              disabled={mode === "timeline" || index === 0}
              onClick={() => moveOrder(list, index, -1, dayId)}
            >
              Lên
            </button>
            <button
              type="button"
              className={styles.btn}
              disabled={mode === "timeline" || index === list.length - 1}
              onClick={() => moveOrder(list, index, 1, dayId)}
            >
              Xuống
            </button>
            <select
              aria-label={`Chuyển ngày cho ${act.title}`}
              value={act.dayId ?? ""}
              onChange={(e) =>
                (!act.startLocal ||
                  window.confirm(
                    "Giữ nguyên giờ và ngày địa phương đã nhập khi chuyển nhóm? Để đổi thời gian, chọn Hủy rồi chọn Sửa.",
                  )) &&
                runOp(
                  {
                    op: "activity.move",
                    tripId: trip.id,
                    id: act.id,
                    version: act.version,
                    dayId: e.target.value || null,
                  },
                  "Đã chuyển ngày (giữ nguyên ID, ghi chú và liên kết).",
                )
              }
            >
              <option value="">Unscheduled</option>
              {data?.days.map((d) => (
                <option key={d.id} value={d.id}>
                  Ngày {d.dayIndex}
                  {d.calendarDate ? ` (${d.calendarDate})` : ""}
                </option>
              ))}
            </select>
            <select
              aria-label={`Trạng thái cho ${act.title}`}
              value={act.status}
              onChange={(e) =>
                runOp(
                  {
                    op: "activity.status",
                    tripId: trip.id,
                    id: act.id,
                    version: act.version,
                    status: e.target.value as ActivityStatus,
                  },
                  "Đã cập nhật trạng thái hoạt động (không tự tạo Visit M03).",
                )
              }
            >
              {ACTIVITY_STATUSES.filter(
                (s) =>
                  !act.calendarLink || s !== "cancelled" || act.status === s,
              ).map((s) => (
                <option key={s} value={s}>
                  {ACTIVITY_STATUS_LABELS[s]}
                </option>
              ))}
            </select>
            <button
              type="button"
              className={styles.btn}
              onClick={() =>
                runOp(
                  {
                    op: "activity.duplicate",
                    tripId: trip.id,
                    id: act.id,
                    version: act.version,
                  },
                  "Đã nhân bản hoạt động.",
                )
              }
            >
              Nhân bản
            </button>
            <button
              type="button"
              className={`${styles.btn} ${styles.btnDanger}`}
              onClick={() => {
                if (
                  window.confirm(
                    "Xóa hoạt động này? (Không xóa Place M03, Media M02, Event M05 hay Expense M07 nguồn)",
                  )
                ) {
                  runOp(
                    {
                      op: "activity.delete",
                      tripId: trip.id,
                      id: act.id,
                      version: act.version,
                      confirmed: true,
                    },
                    "Đã xóa hoạt động.",
                  );
                }
              }}
            >
              Xóa
            </button>
          </div>
        )}
        <InteractionPanel
          key={`m09-activity-${act.id}`}
          sourceModule="M04"
          targetType="activity"
          targetId={act.id}
          defaultExpanded={false}
        />
      </article>
    );
  }

  if (calendarOnly) {
    const rows = [...(data?.activities ?? [])].sort((a, b) =>
      (a.startAt ?? "~").localeCompare(b.startAt ?? "~"),
    );
    return (
      <section className={styles.card}>
        <div className={styles.topbar}>
          <h2>Lịch chuyến đi</h2>
          <button type="button" className={styles.btn} onClick={reload}>
            Làm mới Lịch
          </button>
        </div>
        <p>
          Giờ địa phương của từng hoạt động. Chỉ các sự kiện bạn có quyền xem
          mới xuất hiện ở đây.
        </p>
        {error && <p role="alert">{error}</p>}
        {loading && <p role="status">Đang tải…</p>}
        {data && !rows.length && (
          <p>Thêm hoạt động trong Lịch trình để bắt đầu.</p>
        )}
        {rows.map((a) => (
          <article key={a.id} className={styles.listItem}>
            <h3>{a.title}</h3>
            <p>
              {a.startLocal
                ? formatLocalDateTime(a.startLocal, a.timeZone)
                : "Chưa có giờ"}{" "}
              · {ACTIVITY_STATUS_LABELS[a.status]}
            </p>
            <SourceLinks
              act={a}
              editable={editable}
              changed={() => {
                reload();
                onTripChanged();
              }}
            />
          </article>
        ))}
      </section>
    );
  }
  const unscheduled = data?.activities.filter((a) => a.dayId === null) ?? [];

  return (
    <section>
      {!online && (
        <p role="alert">
          Mất kết nối. Bản nháp chưa đồng bộ. Hãy kiểm tra lại khi có mạng.
        </p>
      )}
      <div className={styles.card}>
        <div className={styles.topbar}>
          <div>
            <h2>Lịch trình chuyến đi</h2>
            <p className={styles.muted}>
              Chuyển đổi giữa Planning View và Timeline View trên cùng dữ liệu.
            </p>
          </div>
          <div className={styles.actions}>
            <button
              type="button"
              className={`${styles.tabBtn} ${mode === "planning" ? styles.tabBtnActive : ""}`}
              onClick={() => setMode("planning")}
            >
              Planning View
            </button>
            <button
              type="button"
              className={`${styles.tabBtn} ${mode === "timeline" ? styles.tabBtnActive : ""}`}
              onClick={() => setMode("timeline")}
            >
              Timeline View
            </button>
            <label className={styles.field}>
              Chi tiết ngày
              <select
                value={dayFilter}
                onChange={(e) => setDayFilter(e.target.value)}
              >
                <option value="">Tất cả các ngày</option>
                {data?.days.map((day) => (
                  <option key={day.id} value={day.id}>
                    Ngày {day.dayIndex}
                  </option>
                ))}
              </select>
            </label>
            <button type="button" className={styles.btn} onClick={reload}>
              Tải lại lịch trình
            </button>
            {editable && (
              <button
                type="button"
                className={`${styles.btn} ${styles.btnPrimary}`}
                onClick={() => {
                  setEditingActivity(null);
                  setNotice(null);
                  setAddingForDay(null);
                }}
              >
                Thêm hoạt động
              </button>
            )}
          </div>
        </div>

        {error && (
          <div role="alert" className={styles.alert}>
            {error}
          </div>
        )}
        {notice && (
          <div role="status" className={styles.notice}>
            {notice}
          </div>
        )}
        {data && data.overlaps.length > 0 && (
          <div role="status" className={styles.alert}>
            <strong>Cảnh báo trùng giờ:</strong>{" "}
            {data.overlaps
              .map((o) => `${o.firstTitle} ↔ ${o.secondTitle}`)
              .join(", ")}{" "}
            (hệ thống vẫn giữ nguyên để bạn điều chỉnh).
          </div>
        )}
      </div>

      {addingForDay !== undefined && editable && (
        <ActivityEditor
          tripId={trip.id}
          tripTimeZone={trip.timeZone}
          tripShared={trip.isShared}
          days={data?.days ?? trip.days}
          defaultDayId={addingForDay}
          onSaved={() => {
            setAddingForDay(undefined);
            setNotice("Đã lưu hoạt động mới.");
            reload();
            onTripChanged();
          }}
          onCancel={() => setAddingForDay(undefined)}
        />
      )}

      {editingActivity && editable && (
        <ActivityEditor
          key={editingActivity.id}
          tripId={trip.id}
          tripTimeZone={trip.timeZone}
          tripShared={trip.isShared}
          days={data?.days ?? trip.days}
          defaultDayId={editingActivity.dayId}
          initial={editingActivity}
          onSaved={() => {
            setEditingActivity(null);
            setNotice("Đã cập nhật hoạt động.");
            reload();
            onTripChanged();
          }}
          onCancel={() => {
            setEditingActivity(null);
            reload();
          }}
        />
      )}

      {loading && <p role="status">Đang tải lịch trình…</p>}

      {!loading && data && (
        <>
          <section className={styles.card}>
            <div className={styles.topbar}>
              <h3>Chưa xếp ngày (Unscheduled · {unscheduled.length})</h3>
              {editable && (
                <button
                  type="button"
                  className={styles.btn}
                  onClick={() => {
                    setEditingActivity(null);
                    setAddingForDay(null);
                  }}
                >
                  + Thêm vào Unscheduled
                </button>
              )}
            </div>
            {unscheduled.length === 0 ? (
              <p className={styles.muted}>Chưa có hoạt động chưa xếp ngày.</p>
            ) : (
              unscheduled.map((a, idx) =>
                renderActivityRow(a, unscheduled, idx, null),
              )
            )}
          </section>

          <div className={mode === "planning" ? styles.twoCol : undefined}>
            {data.days
              .filter((day) => !dayFilter || day.id === dayFilter)
              .map((day) => {
                const items = data.activities.filter((a) => a.dayId === day.id);
                const ordered =
                  mode === "timeline"
                    ? [...items].sort((a, b) => {
                        const at = a.startAt ? Date.parse(a.startAt) : Infinity;
                        const bt = b.startAt ? Date.parse(b.startAt) : Infinity;
                        return at - bt || a.position - b.position;
                      })
                    : items;
                return (
                  <section key={day.id} className={styles.card}>
                    <div className={styles.topbar}>
                      <div>
                        <h3>
                          Ngày {day.dayIndex}
                          {day.calendarDate ? ` · ${day.calendarDate}` : ""}
                          {day.title ? ` — ${day.title}` : ""}
                        </h3>
                        {day.notes && <p>{day.notes}</p>}
                        {day.timeZone && (
                          <p className={styles.muted}>
                            Múi giờ: {day.timeZone}
                          </p>
                        )}
                      </div>
                      {editable && (
                        <button
                          type="button"
                          className={styles.btn}
                          onClick={() => {
                            setEditingActivity(null);
                            setAddingForDay(day.id);
                          }}
                        >
                          + Hoạt động
                        </button>
                      )}
                    </div>
                    {ordered.length === 0 ? (
                      <p className={styles.muted}>
                        Chưa có hoạt động trong ngày này.
                      </p>
                    ) : (
                      ordered.map((a, idx) =>
                        renderActivityRow(a, ordered, idx, day.id),
                      )
                    )}
                  </section>
                );
              })}
          </div>
        </>
      )}
    </section>
  );
}
