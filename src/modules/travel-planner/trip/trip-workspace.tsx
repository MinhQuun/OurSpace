"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { newCommandId, tripsRequest, TripApiError } from "../client";
import {
  canEditTrip,
  canManageTripOwner,
  DATE_CERTAINTY_LABELS,
  formatTripDateLabel,
  TRIP_KIND_LABELS,
  TRIP_ROLE_LABELS,
  TRIP_STATUSES,
  TRIP_STATUS_LABELS,
  type TripDetail,
  type TripStatus,
} from "../model";
import { RecapPanel } from "../memories/recap-panel";
import { LinkedProgress } from "@/modules/budget-savings/linked-progress";
import { PreparationPanel } from "../preparation/preparation-panel";
import { LogisticsPanel } from "../logistics/logistics-panel";
import { ItineraryPlanner } from "../itinerary/itinerary-planner";
import { RouteStopsPanel } from "../itinerary/route-stops";
import { DuplicateTripDialog } from "./duplicate-dialog";
import { PermissionsPanel } from "./permissions-panel";
import { RescheduleDialog } from "./reschedule-dialog";
import { TripEditor } from "./trip-editor";
import styles from "../travel.module.css";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

type Props = {
  tripId: string;
};

type TabKey =
  | "overview"
  | "itinerary"
  | "calendar"
  | "places"
  | "transport"
  | "stay"
  | "bookings"
  | "checklist"
  | "budget"
  | "memories"
  | "settings";

export function TripWorkspace({ tripId }: Props) {
  const router = useRouter();
  const [trip, setTrip] = useState<TripDetail | null>(null);
  const [tab, setTab] = useState<TabKey>("overview");
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [editing, setEditing] = useState(false);
  const [showReschedule, setShowReschedule] = useState(false);
  const [showDuplicate, setShowDuplicate] = useState(false);

  const [destName, setDestName] = useState("");
  const [destCountry, setDestCountry] = useState("");
  const [dayTitle, setDayTitle] = useState("");
  const [dayDate, setDayDate] = useState("");

  const [reloadTick, setReloadTick] = useState(0);

  const loadTrip = useCallback(() => {
    setLoading(true);
    setReloadTick((v) => v + 1);
  }, []);

  useEffect(() => {
    let active = true;
    Promise.resolve()
      .then(() => {
        if (!active) return null;
        setLoading(true);
        setError(null);
        return tripsRequest<TripDetail>({
          view: "detail",
          id: tripId,
        });
      })
      .then((data) => {
        if (!active || !data) return;
        setTrip(data);
      })
      .catch((err) => {
        if (!active) return;
        setTrip(null);
        setError(
          err instanceof TripApiError
            ? err.message
            : "Không thể tải chuyến đi này.",
        );
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [tripId, reloadTick]);

  async function runAction(
    fields: Record<string, unknown>,
    successText: string,
    onCommitted?: () => void,
  ) {
    // The mutation returns an ID. Only the subsequent detail read supplies
    // the new version for the next write, including writes from other forms.
    if (loading) return;
    setLoading(true);
    setError(null);
    setNotice(null);
    try {
      await tripsRequest({}, { commandId: newCommandId(), ...fields });
      onCommitted?.();
      setNotice(successText);
      loadTrip();
    } catch (err) {
      setLoading(false);
      setError(
        err instanceof TripApiError ? err.message : "Thao tác thất bại.",
      );
    }
  }

  async function handleStatusChange(nextStatus: TripStatus) {
    if (!trip || nextStatus === trip.status) return;
    if (
      !window.confirm(
        `Chuyển trạng thái chuyến đi sang "${TRIP_STATUS_LABELS[nextStatus]}"?`,
      )
    ) {
      return;
    }
    await runAction(
      {
        op: "trip.status",
        id: trip.id,
        version: trip.version,
        status: nextStatus,
        confirmed: true,
      },
      `Đã chuyển trạng thái sang ${TRIP_STATUS_LABELS[nextStatus]}.`,
    );
  }

  async function handleArchiveToggle() {
    if (!trip) return;
    const op = trip.isArchived ? "trip.unarchive" : "trip.archive";
    const msg = trip.isArchived
      ? "Bỏ lưu trữ chuyến đi này?"
      : "Lưu trữ chuyến đi? (Không xóa ảnh, nhật ký hoặc dữ liệu nguồn)";
    if (!window.confirm(msg)) return;
    await runAction(
      { op, id: trip.id, version: trip.version, confirmed: true },
      trip.isArchived ? "Đã bỏ lưu trữ." : "Đã lưu trữ chuyến đi.",
    );
  }

  async function manageData(op: "trip.trash" | "trip.export") {
    if (!trip) return;
    const remove = op === "trip.trash";
    if (
      !window.confirm(
        remove
          ? "Chuyển vào Thùng rác 30 ngày và thu hồi chia sẻ? Khi khôi phục, chuyến đi sẽ ở chế độ riêng tư. Ẩn chuyến đi khỏi Thùng rác vẫn giữ tài liệu và liên kết. Ảnh, nhật ký, địa điểm, lượt ghé, sự kiện và chi tiêu gốc vẫn được giữ."
          : "Xuất JSON theo quyền hiện tại? Bản xuất gồm lịch trình, dịch vụ, danh sách, ngân sách và liên kết được phép xem. Không gồm tệp gốc, tài liệu và mã đặt chỗ.",
      )
    )
      return;
    setError(null);
    setNotice(null);
    try {
      const { id } = await tripsRequest<{ id: string }>(
        {},
        {
          commandId: newCommandId(),
          op,
          tripId: trip.id,
          version: trip.version,
          confirmed: true,
        },
      );
      if (remove) {
        router.replace("/account/trash");
        return;
      }
      const response = await fetch(
        "/api/trips?view=export_download&job=" + id,
        { cache: "no-store" },
      );
      if (!response.ok) throw new Error();
      const link = document.createElement("a");
      link.href = URL.createObjectURL(await response.blob());
      link.download = "trip-" + trip.id + ".json";
      link.click();
      window.setTimeout(() => URL.revokeObjectURL(link.href), 1000);
    } catch (err) {
      setError(
        err instanceof TripApiError
          ? err.message
          : "Không thể hoàn tất. Kiểm tra kết nối và quyền truy cập.",
      );
    }
  }

  async function moveDestination(index: number, delta: -1 | 1) {
    if (!trip) return;
    const targetIndex = index + delta;
    if (targetIndex < 0 || targetIndex >= trip.destinations.length) return;
    const next = [...trip.destinations];
    const [moved] = next.splice(index, 1);
    next.splice(targetIndex, 0, moved);
    await runAction(
      {
        op: "destination.reorder",
        id: trip.id,
        version: trip.version,
        ids: next.map((d) => d.id),
      },
      "Đã cập nhật thứ tự điểm đến.",
    );
  }

  if (loading && !trip) {
    return (
      <main className={styles.shell}>
        <p role="status">Đang tải chuyến đi…</p>
      </main>
    );
  }

  if (!trip) {
    return (
      <main className={styles.shell}>
        <div role="alert" className={styles.alert}>
          {error ?? "Không tìm thấy hoặc bạn không có quyền xem chuyến đi này."}
        </div>
        <Link href="/trips" className={styles.btn}>
          Quay lại Du lịch
        </Link>
      </main>
    );
  }

  const editable = canEditTrip(trip);
  const activeEditable =
    editable && !trip.isArchived && trip.status !== "cancelled";
  const ownerEditable = canManageTripOwner(trip);

  return (
    <main className={styles.shell}>
      <header className={styles.topbar}>
        <div>
          <p className={styles.muted}>
            <Link href="/trips">← Tất cả chuyến đi</Link> ·{" "}
            {TRIP_ROLE_LABELS[trip.role]} ·{" "}
            {trip.isShared ? "Đã chia sẻ" : "Riêng tư"}
          </p>
          <h1>{trip.title}</h1>
          <div className={styles.badgeRow}>
            <span className={styles.badge}>
              {TRIP_STATUS_LABELS[trip.status]}
            </span>
            <span className={styles.badge}>
              {TRIP_KIND_LABELS[trip.tripKind]}
            </span>
            <span className={styles.badge}>
              {DATE_CERTAINTY_LABELS[trip.dateCertainty]}
            </span>
            <span className={styles.badge}>{formatTripDateLabel(trip)}</span>
            <span className={styles.badge}>Múi giờ: {trip.timeZone}</span>
            {trip.isArchived && (
              <span className={styles.badgeWarn}>Đã lưu trữ</span>
            )}
            {trip.frozen && (
              <span className={styles.badgeWarn}>Space đóng băng</span>
            )}
          </div>
        </div>
        <div className={styles.actions}>
          {activeEditable && (
            <>
              <button
                type="button"
                className={styles.btn}
                disabled={loading}
                onClick={() => setEditing((v) => !v)}
              >
                {editing ? "Đóng chỉnh sửa" : "Sửa thông tin"}
              </button>
              <button
                type="button"
                className={styles.btn}
                disabled={loading}
                onClick={() => setShowReschedule(true)}
              >
                Dời ngày chuyến đi
              </button>
            </>
          )}
          <button
            type="button"
            className={styles.btn}
            onClick={() => setShowDuplicate(true)}
          >
            Nhân bản
          </button>
          <button
            type="button"
            className={styles.btn}
            onClick={() => manageData("trip.export")}
          >
            Xuất JSON
          </button>
          {ownerEditable && (
            <button
              type="button"
              className={styles.btn}
              disabled={loading}
              onClick={() => manageData("trip.trash")}
            >
              Chuyển vào Thùng rác
            </button>
          )}
          {ownerEditable && (
            <button
              type="button"
              className={styles.btn}
              disabled={loading}
              onClick={handleArchiveToggle}
            >
              {trip.isArchived ? "Bỏ lưu trữ" : "Lưu trữ"}
            </button>
          )}
        </div>
      </header>

      {trip.missingAfterRestore && (
        <p className={styles.badgeWarn} role="status">
          Một số liên kết khi khôi phục không còn khả dụng hoặc đã thay đổi
          quyền. Kiểm tra lại lịch trình, kỷ niệm và ngân sách.
        </p>
      )}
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

      {editing && activeEditable && (
        <TripEditor
          mode="edit"
          initial={trip}
          onSaved={() => {
            setEditing(false);
            setNotice("Đã lưu thay đổi chuyến đi.");
            loadTrip();
          }}
          onCancel={() => setEditing(false)}
        />
      )}

      {showReschedule && activeEditable && (
        <RescheduleDialog
          trip={trip}
          onApplied={() => {
            setShowReschedule(false);
            setNotice(
              "Đã dời ngày chuyến đi và ghi lịch sử. Xem trạng thái đồng bộ từng sự kiện trong Lịch trình.",
            );
            loadTrip();
          }}
          onClose={() => setShowReschedule(false)}
        />
      )}

      {showDuplicate && (
        <DuplicateTripDialog
          tripId={trip.id}
          tripTitle={trip.title}
          onDuplicated={(newId) => {
            setShowDuplicate(false);
            router.push(`/trips/${newId}`);
          }}
          onClose={() => setShowDuplicate(false)}
        />
      )}

      <nav className={styles.tabs} role="tablist">
        {(
          [
            ["overview", "Tổng quan"],
            ["itinerary", "Lịch trình"],
            ["calendar", "Lịch chuyến đi"],
            ["places", "Địa điểm & chỉ đường"],
            ["transport", "Di chuyển"],
            ["stay", "Chỗ ở"],
            ["bookings", "Đặt chỗ & tài liệu"],
            ["checklist", "Chuẩn bị"],
            ["budget", "Ngân sách"],
            ["memories", "Kỷ niệm & Recap"],
            ["settings", "Quyền & lịch sử"],
          ] as Array<[TabKey, string]>
        ).map(([key, label]) => (
          <button
            key={key}
            type="button"
            role="tab"
            aria-selected={tab === key}
            className={`${styles.tabBtn} ${tab === key ? styles.tabBtnActive : ""}`}
            onClick={() => setTab(key)}
          >
            {label}
          </button>
        ))}
      </nav>

      {tab === "overview" && (
        <div className={styles.twoCol}>
          <section className={styles.card}>
            <h2>Thông tin chuyến đi</h2>
            <p>{trip.description || "Chưa có mô tả."}</p>
            <div className={styles.statGrid}>
              <div className={styles.statCard}>
                <div className={styles.muted}>Số điểm đến</div>
                <div className={styles.statValue}>
                  {trip.destinations.length}
                </div>
              </div>
              <div className={styles.statCard}>
                <div className={styles.muted}>Số ngày</div>
                <div className={styles.statValue}>{trip.days.length}</div>
              </div>
              <div className={styles.statCard}>
                <div className={styles.muted}>Tiền tệ chính</div>
                <div className={styles.statValue}>
                  {trip.mainCurrency ?? "—"}
                </div>
              </div>
            </div>
            {editable && !trip.isArchived && (
              <label className={styles.field}>
                <span>
                  Chuyển trạng thái (thủ công, không tự đổi theo ngày)
                </span>
                <select
                  disabled={loading}
                  value={trip.status}
                  onChange={(e) =>
                    handleStatusChange(e.target.value as TripStatus)
                  }
                >
                  {TRIP_STATUSES.map((s) => (
                    <option key={s} value={s}>
                      {TRIP_STATUS_LABELS[s]}
                    </option>
                  ))}
                </select>
              </label>
            )}
            {editable && trip.isArchived && (
              <p className={styles.muted}>
                Chuyến đi đang lưu trữ. Bỏ lưu trữ để chỉnh sửa hoặc đổi trạng
                thái.
              </p>
            )}
          </section>

          <section className={styles.card}>
            <h2>Điểm đến ({trip.destinations.length})</h2>
            {trip.destinations.length === 0 ? (
              <p className={styles.muted}>Chưa thêm điểm đến.</p>
            ) : (
              <ol>
                {trip.destinations.map((d, idx) => (
                  <li key={d.id} className={styles.listItem}>
                    <div className={styles.actions}>
                      <span>
                        <strong>{d.name}</strong>
                        {d.country ? `, ${d.country}` : ""}
                      </span>
                      {activeEditable && (
                        <>
                          <button
                            type="button"
                            className={styles.btn}
                            aria-label={`Chuyển ${d.name} lên`}
                            disabled={loading || idx === 0}
                            onClick={() => moveDestination(idx, -1)}
                          >
                            Lên
                          </button>
                          <button
                            type="button"
                            className={styles.btn}
                            aria-label={`Chuyển ${d.name} xuống`}
                            disabled={
                              loading || idx === trip.destinations.length - 1
                            }
                            onClick={() => moveDestination(idx, 1)}
                          >
                            Xuống
                          </button>
                          <button
                            type="button"
                            className={styles.btn}
                            disabled={loading}
                            onClick={() =>
                              runAction(
                                {
                                  op: "destination.delete",
                                  id: trip.id,
                                  version: trip.version,
                                  destinationId: d.id,
                                },
                                "Đã gỡ điểm đến.",
                              )
                            }
                          >
                            Gỡ
                          </button>
                        </>
                      )}
                    </div>
                  </li>
                ))}
              </ol>
            )}
            {activeEditable && (
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  if (!destName.trim()) return;
                  runAction(
                    {
                      op: "destination.save",
                      id: trip.id,
                      version: trip.version,
                      name: destName.trim(),
                      country: destCountry.trim(),
                    },
                    "Đã thêm điểm đến.",
                    () => {
                      setDestName("");
                      setDestCountry("");
                    },
                  );
                }}
              >
                <div className={styles.formGrid}>
                  <label className={styles.field}>
                    <span>Tên điểm đến</span>
                    <input
                      disabled={loading}
                      value={destName}
                      onChange={(e) => setDestName(e.target.value)}
                      placeholder="Ví dụ: Kyoto"
                    />
                  </label>
                  <label className={styles.field}>
                    <span>Quốc gia / Vùng</span>
                    <input
                      disabled={loading}
                      value={destCountry}
                      onChange={(e) => setDestCountry(e.target.value)}
                      placeholder="Nhật Bản"
                    />
                  </label>
                </div>
                <button type="submit" disabled={loading} className={styles.btn}>
                  Thêm điểm đến
                </button>
              </form>
            )}
          </section>

          <section className={styles.card}>
            <h2>Ngày trong lịch trình ({trip.days.length})</h2>
            {trip.days.length === 0 ? (
              <p className={styles.muted}>Chưa có ngày logic nào.</p>
            ) : (
              <ul>
                {trip.days.map((d) => (
                  <li key={d.id}>
                    <strong>Ngày {d.dayIndex}</strong>
                    {d.calendarDate
                      ? ` · ${d.calendarDate}`
                      : " · Chưa gắn ngày"}
                    {d.title ? ` — ${d.title}` : ""}
                  </li>
                ))}
              </ul>
            )}
            {activeEditable && (
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  runAction(
                    {
                      op: "day.save",
                      id: trip.id,
                      version: trip.version,
                      title: dayTitle.trim(),
                      calendarDate: dayDate || null,
                    },
                    "Đã thêm ngày lịch trình.",
                    () => {
                      setDayTitle("");
                      setDayDate("");
                    },
                  );
                }}
              >
                <div className={styles.formGrid}>
                  <label className={styles.field}>
                    <span>Tiêu đề ngày (tùy chọn)</span>
                    <input
                      disabled={loading}
                      value={dayTitle}
                      onChange={(e) => setDayTitle(e.target.value)}
                      placeholder="Khám phá trung tâm"
                    />
                  </label>
                  <label className={styles.field}>
                    <span>Ngày lịch (tùy chọn)</span>
                    <input
                      disabled={loading}
                      type="date"
                      value={dayDate}
                      onChange={(e) => setDayDate(e.target.value)}
                    />
                  </label>
                </div>
                <button type="submit" disabled={loading} className={styles.btn}>
                  Thêm ngày
                </button>
              </form>
            )}
          </section>
        </div>
      )}

      {(tab === "itinerary" || tab === "calendar") && (
        <ItineraryPlanner
          key={tab}
          calendarOnly={tab === "calendar"}
          trip={trip}
          editable={editable && !trip.isArchived && trip.status !== "cancelled"}
          onTripChanged={loadTrip}
        />
      )}

      {tab === "places" && <RouteStopsPanel trip={trip} />}

      {(tab === "transport" || tab === "stay" || tab === "bookings") && (
        <LogisticsPanel
          key={tab}
          kind={tab === "bookings" ? "booking" : tab}
          trip={trip}
          editable={editable && !trip.isArchived && trip.status !== "cancelled"}
          changed={loadTrip}
        />
      )}

      {tab === "budget" && (
        <LinkedProgress
          key={trip.id}
          source={trip.id}
          owner={trip.role === "owner" && !trip.isArchived}
        />
      )}
      {(tab === "checklist" || tab === "budget") && (
        <PreparationPanel
          key={tab}
          budget={tab === "budget"}
          tripId={trip.id}
          editable={editable && !trip.isArchived && trip.status !== "cancelled"}
          changed={loadTrip}
        />
      )}
      {tab === "settings" && (
        <div className={styles.twoCol}>
          <PermissionsPanel trip={trip} onChanged={loadTrip} />
          <section className={styles.card}>
            <h2>Lịch sử thay đổi gần đây</h2>
            {trip.history.length === 0 ? (
              <p className={styles.muted}>Chưa có lịch sử.</p>
            ) : (
              <ul>
                {trip.history.map((h) => (
                  <li key={h.id} className={styles.listItem}>
                    <strong>{h.summary}</strong>
                    <div className={styles.muted}>
                      {h.action} · {h.actorRole} ·{" "}
                      {new Date(h.recordedAt).toLocaleString("vi-VN")}
                    </div>
                  </li>
                ))}
              </ul>
            )}
          </section>
        </div>
      )}

      {tab === "memories" && (
        <RecapPanel
          trip={trip}
          editable={editable && !trip.isArchived && trip.status !== "cancelled"}
        />
      )}
      <InteractionPanel
        key={`m09-trip-${trip.id}`}
        sourceModule="M04"
        targetType="trip"
        targetId={trip.id}
        defaultExpanded={false}
        disclaimer="Bình luận không đổi trạng thái chuyến đi, không tạo Booking hay lộ tài liệu riêng."
      />
    </main>
  );
}
