"use client";

import { useRef, useState } from "react";
import { newCommandId, tripsRequest, TripApiError } from "../client";
import {
  COMMON_CURRENCIES,
  COMMON_TIMEZONES,
  DATE_CERTAINTIES,
  DATE_CERTAINTY_LABELS,
  TRIP_KINDS,
  TRIP_KIND_LABELS,
  tripDraftProblem,
  type DateCertainty,
  type TripCard,
  type TripKind,
} from "../model";
import styles from "../travel.module.css";

type Props = {
  mode: "create" | "edit";
  initial?: TripCard;
  onSaved: (tripId: string) => void;
  onCancel?: () => void;
};

export function TripEditor({ mode, initial, onSaved, onCancel }: Props) {
  const [title, setTitle] = useState(initial?.title ?? "");
  const [description, setDescription] = useState(initial?.description ?? "");
  const [tripKind, setTripKind] = useState<TripKind>(
    initial?.tripKind ?? "weekend",
  );
  const [initialStatus, setInitialStatus] = useState<"dreaming" | "planning">(
    "dreaming",
  );
  const [dateCertainty, setDateCertainty] = useState<DateCertainty>(
    initial?.dateCertainty ?? "unknown",
  );
  const [tentativePeriod, setTentativePeriod] = useState(
    initial?.tentativePeriod ?? "",
  );
  const [startDate, setStartDate] = useState(initial?.startDate ?? "");
  const [endDate, setEndDate] = useState(initial?.endDate ?? "");
  const [timeZone, setTimeZone] = useState(
    initial?.timeZone ?? "Asia/Ho_Chi_Minh",
  );
  const [mainCurrency, setMainCurrency] = useState(
    initial?.mainCurrency ?? "",
  );
  const [destinationText, setDestinationText] = useState("");
  const [visibility, setVisibility] = useState<"private" | "shared">("private");
  const [shareRole, setShareRole] = useState<"editor" | "viewer" | "commenter">(
    "editor",
  );
  const [confirmShare, setConfirmShare] = useState(false);

  // Pin commandId to the current draft so network retries never create duplicates.
  const commandIdRef = useRef<string>(newCommandId());
  const baseSnapshotRef = useRef(
    initial
      ? {
          title: initial.title,
          description: initial.description,
          tripKind: initial.tripKind,
          dateCertainty: initial.dateCertainty,
          tentativePeriod: initial.tentativePeriod,
          timeZone: initial.timeZone,
          mainCurrency: initial.mainCurrency ?? "",
        }
      : null,
  );

  const [saveState, setSaveState] = useState<
    "idle" | "saving" | "saved" | "error" | "conflict"
  >("idle");
  const [error, setError] = useState<string | null>(null);

  async function handleSubmit(event: React.FormEvent) {
    event.preventDefault();
    setError(null);

    const payload: Record<string, unknown> =
      mode === "create"
        ? {
            op: "trip.create",
            title,
            description,
            tripKind,
            status: initialStatus,
            dateCertainty,
            tentativePeriod:
              dateCertainty === "tentative" ? tentativePeriod : "",
            startDate: dateCertainty === "confirmed" ? startDate : null,
            endDate: dateCertainty === "confirmed" ? endDate : null,
            timeZone,
            mainCurrency: mainCurrency || null,
            visibility,
            role: shareRole,
            confirmed: visibility === "shared" ? confirmShare : undefined,
            destinations: destinationText
              .split(",")
              .map((s) => s.trim())
              .filter(Boolean)
              .map((name) => ({ name })),
          }
        : {
            op: "trip.save",
            id: initial!.id,
            version: initial!.version,
            title,
            description,
            tripKind,
            dateCertainty,
            tentativePeriod:
              dateCertainty === "tentative" ? tentativePeriod : "",
            timeZone,
            mainCurrency: mainCurrency || null,
            base: baseSnapshotRef.current,
          };

    const problem = tripDraftProblem(payload);
    if (problem) {
      setError(problem);
      setSaveState("error");
      return;
    }
    if (mode === "create" && visibility === "shared" && !confirmShare) {
      setError("Vui lòng xác nhận trước khi chia sẻ chuyến đi.");
      setSaveState("error");
      return;
    }

    setSaveState("saving");
    try {
      const result = await tripsRequest<{ id: string }>(
        {},
        { commandId: commandIdRef.current, ...payload },
      );
      commandIdRef.current = newCommandId();
      setSaveState("saved");
      onSaved(result.id);
    } catch (err) {
      if (err instanceof TripApiError) {
        setError(err.message);
        setSaveState(err.status === 409 ? "conflict" : "error");
      } else {
        setError("Chưa nhận được xác nhận từ máy chủ. Thay đổi chưa được lưu.");
        setSaveState("error");
      }
    }
  }

  return (
    <form className={styles.card} onSubmit={handleSubmit}>
      <h2>{mode === "create" ? "Tạo chuyến đi mới" : "Chỉnh sửa chuyến đi"}</h2>
      {mode === "create" && (
        <p className={styles.muted}>
          Mặc định ở chế độ Riêng tư. Có thể tạo Dream Trip chỉ với tên chuyến đi,
          không cần nhập ngày hoặc booking ngay.
        </p>
      )}
      {error && (
        <div role="alert" className={styles.alert}>
          {error}
        </div>
      )}
      {saveState === "saving" && (
        <p role="status" className={styles.muted}>
          Đang lưu…
        </p>
      )}
      {saveState === "saved" && (
        <p role="status" className={styles.notice}>
          Đã lưu thành công.
        </p>
      )}

      <div className={styles.formGrid}>
        <label className={styles.field}>
          <span>Tên chuyến đi *</span>
          <input
            type="text"
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            placeholder="Ví dụ: Đà Lạt cuối tuần"
            maxLength={200}
            required
          />
        </label>

        <label className={styles.field}>
          <span>Loại chuyến đi</span>
          <select
            value={tripKind}
            onChange={(e) => setTripKind(e.target.value as TripKind)}
          >
            {TRIP_KINDS.map((k) => (
              <option key={k} value={k}>
                {TRIP_KIND_LABELS[k]}
              </option>
            ))}
          </select>
        </label>

        {mode === "create" && (
          <label className={styles.field}>
            <span>Trạng thái ban đầu</span>
            <select
              value={initialStatus}
              onChange={(e) =>
                setInitialStatus(e.target.value as "dreaming" | "planning")
              }
            >
              <option value="dreaming">Đang mơ ước (Dreaming)</option>
              <option value="planning">Đang lên kế hoạch (Planning)</option>
            </select>
          </label>
        )}

        <label className={styles.field}>
          <span>Độ chính xác ngày</span>
          <select
            value={dateCertainty}
            onChange={(e) =>
              setDateCertainty(e.target.value as DateCertainty)
            }
          >
            {DATE_CERTAINTIES.map((c) => (
              <option key={c} value={c}>
                {DATE_CERTAINTY_LABELS[c]}
              </option>
            ))}
          </select>
        </label>

        {dateCertainty === "tentative" && (
          <label className={styles.field}>
            <span>Khoảng thời gian dự kiến</span>
            <input
              type="text"
              value={tentativePeriod}
              onChange={(e) => setTentativePeriod(e.target.value)}
              placeholder="Ví dụ: Tháng 4/2027"
              maxLength={120}
            />
          </label>
        )}

        {mode === "create" && dateCertainty === "confirmed" && (
          <>
            <label className={styles.field}>
              <span>Ngày bắt đầu</span>
              <input
                type="date"
                value={startDate}
                onChange={(e) => setStartDate(e.target.value)}
                required
              />
            </label>
            <label className={styles.field}>
              <span>Ngày kết thúc</span>
              <input
                type="date"
                value={endDate}
                onChange={(e) => setEndDate(e.target.value)}
                required
              />
            </label>
          </>
        )}

        <label className={styles.field}>
          <span>Múi giờ chính</span>
          <select
            value={timeZone}
            onChange={(e) => setTimeZone(e.target.value)}
          >
            {COMMON_TIMEZONES.map((tz) => (
              <option key={tz} value={tz}>
                {tz}
              </option>
            ))}
          </select>
        </label>

        <label className={styles.field}>
          <span>Tiền tệ hiển thị chính (tùy chọn)</span>
          <select
            value={mainCurrency}
            onChange={(e) => setMainCurrency(e.target.value)}
          >
            <option value="">Chưa chọn</option>
            {COMMON_CURRENCIES.map((c) => (
              <option key={c} value={c}>
                {c}
              </option>
            ))}
          </select>
        </label>
      </div>

      {mode === "create" && (
        <label className={styles.field}>
          <span>Điểm đến (phân tách bằng dấu phẩy, tùy chọn)</span>
          <input
            type="text"
            value={destinationText}
            onChange={(e) => setDestinationText(e.target.value)}
            placeholder="Ví dụ: Kyoto, Osaka, Tokyo"
          />
        </label>
      )}

      <label className={styles.field}>
        <span>Mô tả / Ghi chú</span>
        <textarea
          rows={3}
          value={description}
          onChange={(e) => setDescription(e.target.value)}
          maxLength={4000}
          placeholder="Ý tưởng chung, lưu ý hoặc mục tiêu chuyến đi..."
        />
      </label>

      {mode === "create" && (
        <div className={styles.formGrid}>
          <label className={styles.field}>
            <span>Quyền hiển thị</span>
            <select
              value={visibility}
              onChange={(e) => {
                setVisibility(e.target.value as "private" | "shared");
                setConfirmShare(false);
              }}
            >
              <option value="private">Riêng tư (chỉ mình tôi)</option>
              <option value="shared">Chia sẻ với người đồng hành</option>
            </select>
          </label>
          {visibility === "shared" && (
            <>
              <label className={styles.field}>
                <span>Vai trò người đồng hành</span>
                <select
                  value={shareRole}
                  onChange={(e) =>
                    setShareRole(
                      e.target.value as "editor" | "viewer" | "commenter",
                    )
                  }
                >
                  <option value="editor">Người chỉnh sửa</option>
                  <option value="commenter">Người bình luận</option>
                  <option value="viewer">Người xem</option>
                </select>
              </label>
              <label className={styles.checkboxLabel}>
                <input
                  type="checkbox"
                  checked={confirmShare}
                  onChange={(e) => setConfirmShare(e.target.checked)}
                />
                <span>
                  Xác nhận chia sẻ Trip (không tự chia sẻ tài liệu/chi phí Riêng
                  tư)
                </span>
              </label>
            </>
          )}
        </div>
      )}

      {mode === "edit" && (
        <p className={styles.muted}>
          Để thay đổi ngày bắt đầu/kết thúc đã chốt, vui lòng dùng nút{" "}
          <strong>Dời ngày chuyến đi</strong> để xem trước tác động.
        </p>
      )}

      <div className={styles.actions}>
        <button
          type="submit"
          className={`${styles.btn} ${styles.btnPrimary}`}
          disabled={saveState === "saving"}
        >
          {saveState === "saving"
            ? "Đang lưu…"
            : mode === "create"
              ? "Lưu chuyến đi"
              : "Lưu thay đổi"}
        </button>
        {onCancel && (
          <button type="button" className={styles.btn} onClick={onCancel}>
            Hủy
          </button>
        )}
      </div>
    </form>
  );
}
