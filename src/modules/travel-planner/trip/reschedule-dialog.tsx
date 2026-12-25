"use client";

import { useRef, useState } from "react";
import { newCommandId, tripsRequest, TripApiError } from "../client";
import type { ReschedulePreview, TripDetail } from "../model";
import styles from "../travel.module.css";

type Props = {
  trip: TripDetail;
  onApplied: () => void;
  onClose: () => void;
};

export function RescheduleDialog({ trip, onApplied, onClose }: Props) {
  const [startDate, setStartDate] = useState(trip.startDate ?? "");
  const [endDate, setEndDate] = useState(trip.endDate ?? "");
  const [mode, setMode] = useState<"shift_by_offset" | "keep_existing">(
    "shift_by_offset",
  );
  const [preview, setPreview] = useState<ReschedulePreview | null>(null);
  const [confirmed, setConfirmed] = useState(false);
  const [syncCalendar, setSyncCalendar] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const cmdRef = useRef(newCommandId());

  async function loadPreview() {
    setError(null);
    if (!startDate || !endDate || endDate < startDate) {
      setError("Vui lòng chọn khoảng ngày hợp lệ (kết thúc ≥ bắt đầu).");
      return;
    }
    setBusy(true);
    try {
      const result = await tripsRequest<ReschedulePreview>({
        view: "reschedule_preview",
        id: trip.id,
        startDate,
        endDate,
      });
      setPreview(result);
      setConfirmed(false);
    } catch (err) {
      setError(
        err instanceof TripApiError
          ? err.message
          : "Không thể xem trước tác động.",
      );
    } finally {
      setBusy(false);
    }
  }

  async function applyReschedule() {
    if (!preview || !confirmed) return;
    setError(null);
    setBusy(true);
    try {
      await tripsRequest(
        {},
        {
          commandId: cmdRef.current,
          op: "trip.reschedule",
          id: trip.id,
          version: trip.version,
          startDate,
          endDate,
          mode,
          syncCalendar:
            syncCalendar &&
            mode === "shift_by_offset" &&
            preview.calendarLinksCount > 0,
          confirmed: true,
        },
      );
      cmdRef.current = newCommandId();
      onApplied();
    } catch (err) {
      setError(
        err instanceof TripApiError
          ? err.message
          : "Không thể dời ngày chuyến đi.",
      );
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className={styles.modalBackdrop} role="dialog" aria-modal="true">
      <div className={styles.modalCard}>
        <h2>Dời ngày chuyến đi (xem trước tác động)</h2>
        <p className={styles.muted}>
          Ngày hiện tại: {trip.startDate ?? "Chưa chốt"} →{" "}
          {trip.endDate ?? "Chưa chốt"}
        </p>
        {error && (
          <div role="alert" className={styles.alert}>
            {error}
          </div>
        )}
        <div className={styles.formGrid}>
          <label className={styles.field}>
            <span>Ngày bắt đầu mới</span>
            <input
              type="date"
              value={startDate}
              onChange={(e) => {
                setStartDate(e.target.value);
                setPreview(null);
              }}
            />
          </label>
          <label className={styles.field}>
            <span>Ngày kết thúc mới</span>
            <input
              type="date"
              value={endDate}
              onChange={(e) => {
                setEndDate(e.target.value);
                setPreview(null);
              }}
            />
          </label>
        </div>

        <div className={styles.actions}>
          <button
            type="button"
            className={styles.btn}
            onClick={loadPreview}
            disabled={busy}
          >
            Xem trước tác động
          </button>
          <button type="button" className={styles.btn} onClick={onClose}>
            Đóng
          </button>
        </div>

        {preview && (
          <div className={styles.card}>
            <h3>Tóm tắt tác động</h3>
            <p className={styles.muted}>{preview.warning}</p>
            <ul>
              <li>Độ lệch ngày: {preview.dayOffset} ngày</li>
              <li>Ngày lịch trình bị ảnh hưởng: {preview.daysAffected}</li>
              <li>
                Ngày vượt khoảng mới (sẽ chuyển Activity về Unscheduled):{" "}
                {preview.daysOutOfRange}
              </li>
              <li>Hoạt động đã xếp ngày: {preview.activitiesCount}</li>
              <li>Sự kiện M05 đã liên kết: {preview.calendarLinksCount}</li>
              <li>Chặng di chuyển: {preview.transportCount}</li>
              <li>Nơi ở (Stays): {preview.staysCount}</li>
              <li>Mục checklist có hạn: {preview.checklistDueCount}</li>
            </ul>
            {preview.confirmedBookings.length > 0 && (
              <div className={styles.alert}>
                <strong>Booking đã đặt/xác nhận cần kiểm tra thủ công:</strong>
                <ul>
                  {preview.confirmedBookings.map((b) => (
                    <li key={b.id}>
                      {b.title} ({b.status})
                      {b.provider ? ` — ${b.provider}` : ""}
                    </li>
                  ))}
                </ul>
              </div>
            )}
            <label className={styles.field}>
              <span>Cách cập nhật lịch trình</span>
              <select
                value={mode}
                onChange={(e) =>
                  setMode(e.target.value as "shift_by_offset" | "keep_existing")
                }
              >
                <option value="shift_by_offset">
                  Dời các ngày lịch trình theo độ lệch {preview.dayOffset} ngày
                </option>
                <option value="keep_existing">
                  Giữ nguyên ngày chi tiết hiện có để tự chỉnh riêng
                </option>
              </select>
            </label>
            {preview.calendarLinksCount > 0 && mode === "shift_by_offset" && (
              <label className={styles.checkboxLabel}>
                <input
                  type="checkbox"
                  checked={syncCalendar}
                  onChange={(e) => setSyncCalendar(e.target.checked)}
                />
                Dời giờ các sự kiện có quyền sửa. Nếu có xung đột, xem lại trong
                Lịch trình.
              </label>
            )}
            <label className={styles.checkboxLabel}>
              <input
                type="checkbox"
                checked={confirmed}
                onChange={(e) => setConfirmed(e.target.checked)}
              />
              <span>
                Tôi hiểu thay đổi này không tự dời vé/phòng với nhà cung cấp bên
                ngoài
              </span>
            </label>
            <div className={styles.actions}>
              <button
                type="button"
                className={`${styles.btn} ${styles.btnPrimary}`}
                disabled={busy || !confirmed}
                onClick={applyReschedule}
              >
                Xác nhận dời ngày
              </button>
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
