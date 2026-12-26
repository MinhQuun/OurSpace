"use client";

import { useRef, useState } from "react";
import { newCommandId, tripsRequest, TripApiError } from "../client";
import styles from "../travel.module.css";

type Props = {
  tripId: string;
  tripTitle: string;
  onDuplicated: (newTripId: string) => void;
  onClose: () => void;
};

export function DuplicateTripDialog({
  tripId,
  tripTitle,
  onDuplicated,
  onClose,
}: Props) {
  const [title, setTitle] = useState(`${tripTitle} (Bản sao)`.slice(0, 200));
  const [copyDestinations, setCopyDestinations] = useState(true);
  const [copyItinerary, setCopyItinerary] = useState(true);
  const [copyChecklists, setCopyChecklists] = useState(true);
  const [copyNotes, setCopyNotes] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const cmdRef = useRef(newCommandId());

  async function handleSubmit(event: React.FormEvent) {
    event.preventDefault();
    setError(null);
    setBusy(true);
    try {
      const res = await tripsRequest<{ id: string }>(
        {},
        {
          commandId: cmdRef.current,
          op: "trip.duplicate",
          id: tripId,
          title: title.trim() || undefined,
          copyDestinations,
          copyItinerary,
          copyDays: copyItinerary,
          copyChecklists,
          copyNotes,
        },
      );
      cmdRef.current = newCommandId();
      onDuplicated(res.id);
    } catch (err) {
      setError(
        err instanceof TripApiError
          ? err.message
          : "Không thể nhân bản chuyến đi.",
      );
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className={styles.modalBackdrop} role="dialog" aria-modal="true">
      <form className={styles.modalCard} onSubmit={handleSubmit}>
        <h2>Nhân bản chuyến đi</h2>
        <p className={styles.muted}>
          Bản sao luôn ở chế độ <strong>Riêng tư</strong>, trạng thái{" "}
          <strong>Đang lên kế hoạch</strong> và <strong>Chưa chốt ngày</strong>.
          Hệ thống mặc định <strong>không</strong> sao chép chi phí thực tế M07,
          lượt ghé M03, đặt chỗ/mã vé, tài liệu riêng hay sự kiện Lịch M05.
        </p>

        {error && (
          <div role="alert" className={styles.alert}>
            {error}
          </div>
        )}

        <label className={styles.field}>
          <span>Tên chuyến đi mới</span>
          <input
            type="text"
            value={title}
            maxLength={200}
            onChange={(e) => setTitle(e.target.value)}
            required
          />
        </label>

        <fieldset
          className={styles.field}
          disabled={busy}
          style={{ border: 0, padding: 0, margin: "0.75rem 0" }}
        >
          <legend className={styles.muted}>Chọn nội dung muốn sao chép</legend>
          <label className={styles.checkboxLabel}>
            <input
              type="checkbox"
              checked={copyDestinations}
              onChange={(e) => setCopyDestinations(e.target.checked)}
            />
            <span>Sao chép điểm đến</span>
          </label>
          <label className={styles.checkboxLabel}>
            <input
              type="checkbox"
              checked={copyItinerary}
              onChange={(e) => setCopyItinerary(e.target.checked)}
            />
            <span>Sao chép ngày &amp; hoạt động lịch trình</span>
          </label>
          <label className={styles.checkboxLabel}>
            <input
              type="checkbox"
              checked={copyChecklists}
              onChange={(e) => setCopyChecklists(e.target.checked)}
            />
            <span>
              Sao chép mẫu danh sách chuẩn bị &amp; hành lý (đặt lại chưa hoàn
              thành)
            </span>
          </label>
          <label className={styles.checkboxLabel}>
            <input
              type="checkbox"
              checked={copyNotes}
              onChange={(e) => setCopyNotes(e.target.checked)}
            />
            <span>Sao chép mô tả &amp; ghi chú</span>
          </label>
        </fieldset>

        <div className={styles.actions}>
          <button
            type="submit"
            className={`${styles.btn} ${styles.btnPrimary}`}
            disabled={busy}
          >
            {busy ? "Đang nhân bản…" : "Tạo bản sao chuyến đi"}
          </button>
          <button
            type="button"
            className={styles.btn}
            disabled={busy}
            onClick={onClose}
          >
            Hủy
          </button>
        </div>
      </form>
    </div>
  );
}
