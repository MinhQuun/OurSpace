"use client";

import { useRef, useState } from "react";
import { possibleOffsetMinutes } from "@/domain/calendar-time";
import { newCommandId, tripsRequest, TripApiError } from "../client";
import { COMMON_CURRENCIES, COMMON_TIMEZONES, type TripDay } from "../model";
import {
  ACTIVITY_TYPES,
  ACTIVITY_TYPE_LABELS,
  isReadablePlace,
  type ActivityItem,
  type ItineraryData,
  type ActivityType,
  type PlaceOption,
} from "./model";
import { PlacePicker } from "./place-picker";
import styles from "../travel.module.css";

type Props = {
  tripId: string;
  tripTimeZone: string;
  tripShared: boolean;
  days: TripDay[];
  defaultDayId: string | null;
  initial?: ActivityItem;
  onSaved: () => void;
  onCancel: () => void;
};

export function ActivityEditor({
  tripId,
  tripTimeZone,
  tripShared,
  days,
  defaultDayId,
  initial,
  onSaved,
  onCancel,
}: Props) {
  const [title, setTitle] = useState(initial?.title ?? "");
  const [activityType, setActivityType] = useState<ActivityType>(
    initial?.activityType ?? "custom",
  );
  const [dayId, setDayId] = useState<string>(
    initial ? (initial.dayId ?? "") : (defaultDayId ?? ""),
  );
  const [hasTime, setHasTime] = useState(Boolean(initial?.startLocal));
  const [startLocal, setStartLocal] = useState(initial?.startLocal ?? "");
  const [endLocal, setEndLocal] = useState(initial?.endLocal ?? "");
  const [timeZone, setTimeZone] = useState(initial?.timeZone ?? tripTimeZone);
  const [startOffset, setStartOffset] = useState<number | undefined>(
    initial?.startOffsetMinutes ?? undefined,
  );
  const [endOffset, setEndOffset] = useState<number | undefined>(
    initial?.endOffsetMinutes ?? undefined,
  );
  const [notes, setNotes] = useState(initial?.notes ?? "");
  const [estimatedCost, setEstimatedCost] = useState(
    initial?.estimatedCost !== null && initial?.estimatedCost !== undefined
      ? String(initial.estimatedCost)
      : "",
  );
  const [estimatedCurrency, setEstimatedCurrency] = useState(
    initial?.estimatedCurrency ?? "",
  );
  const initialPlaceId = isReadablePlace(initial?.place ?? null)
    ? (initial!.place as { id: string }).id
    : null;
  const initialPlaceName = isReadablePlace(initial?.place ?? null)
    ? (initial!.place as { name: string }).name
    : null;
  const [placeId, setPlaceId] = useState<string | null>(initialPlaceId);
  const [placeName, setPlaceName] = useState<string | null>(initialPlaceName);
  const [confirmPrivatePlace, setConfirmPrivatePlace] = useState(false);
  const [showPicker, setShowPicker] = useState(false);

  const [saveState, setSaveState] = useState<
    "idle" | "saving" | "saved" | "error" | "conflict"
  >("idle");
  const [error, setError] = useState<string | null>(null);
  const cmdRef = useRef(newCommandId());
  const [latest, setLatest] = useState<ActivityItem | null>(null);
  const [participants, setParticipants] = useState(initial?.participants ?? []);
  const [duration, setDuration] = useState(
    String(initial?.durationMinutes ?? ""),
  );
  const [actual, setActual] = useState(initial?.actualTimeNote ?? "");
  const [completion, setCompletion] = useState(initial?.completionNote ?? "");

  function getOffsets(localValue: string) {
    if (!localValue || !timeZone) return [];
    try {
      return possibleOffsetMinutes(localValue, timeZone);
    } catch {
      return [];
    }
  }

  const startOffsets = hasTime && startLocal ? getOffsets(startLocal) : [];
  const endOffsets = hasTime && endLocal ? getOffsets(endLocal) : [];

  async function handleSubmit(event: React.FormEvent) {
    event.preventDefault();
    setError(null);
    if (!title.trim()) {
      setError("Vui lòng nhập tên hoạt động.");
      setSaveState("error");
      return;
    }

    const payload: Record<string, unknown> = {
      op: "activity.save",
      tripId,
      ...(initial ? { id: initial.id, base: initial } : {}),
      title: title.trim(),
      activityType,
      dayId: dayId || null,
      ...(placeId !== initialPlaceId ? { placeId } : {}),
      confirmPrivatePlace,
      participants,
      durationMinutes: duration ? Number(duration) : null,
      actualTimeNote: actual,
      completionNote: completion,
      notes,
      estimatedCost: estimatedCost.trim() ? estimatedCost.trim() : null,
      estimatedCurrency: estimatedCurrency || null,
    };

    if (hasTime) {
      if (!startLocal) {
        setError("Vui lòng chọn giờ bắt đầu hoặc tắt tùy chọn đặt giờ.");
        setSaveState("error");
        return;
      }
      if (startOffsets.length === 0) {
        setError(
          "Giờ bắt đầu không tồn tại do chuyển đổi giờ mùa hè (DST) tại múi giờ này.",
        );
        setSaveState("error");
        return;
      }
      if (startOffsets.length > 1 && startOffset === undefined) {
        setError(
          "Giờ bắt đầu bị lặp do DST. Vui lòng chọn đúng độ lệch múi giờ.",
        );
        setSaveState("error");
        return;
      }
      if (endLocal) {
        if (endOffsets.length === 0) {
          setError("Giờ kết thúc không hợp lệ do chuyển đổi giờ mùa hè (DST).");
          setSaveState("error");
          return;
        }
        if (endOffsets.length > 1 && endOffset === undefined) {
          setError(
            "Giờ kết thúc bị lặp do DST. Vui lòng chọn đúng độ lệch múi giờ.",
          );
          setSaveState("error");
          return;
        }
      }
      payload.timing = {
        kind: "timed",
        startLocal,
        ...(endLocal ? { endLocal } : {}),
        timeZone,
        ...(startOffset !== undefined
          ? { startOffsetMinutes: startOffset }
          : {}),
        ...(endLocal && endOffset !== undefined
          ? { endOffsetMinutes: endOffset }
          : {}),
      };
    } else if (initial) {
      payload.clearTime = true;
    }

    if (initial) {
      // Send only changed fields so that unrelated edits can merge on the server.
      for (const key of [
        "dayId",
        "estimatedCurrency",
        "durationMinutes",
        "participants",
        "actualTimeNote",
        "completionNote",
      ] as const) {
        if (JSON.stringify(initial[key]) === JSON.stringify(payload[key]))
          delete payload[key];
      }
      if (String(initial.estimatedCost ?? "") === estimatedCost)
        delete payload.estimatedCost;
      if (
        hasTime === Boolean(initial.startLocal) &&
        (!hasTime ||
          (initial.startLocal === startLocal &&
            (initial.endLocal ?? "") === endLocal &&
            initial.timeZone === timeZone &&
            (initial.startOffsetMinutes ?? undefined) === startOffset &&
            (initial.endOffsetMinutes ?? undefined) === endOffset))
      ) {
        delete payload.timing;
        delete payload.clearTime;
      }
    }
    setSaveState("saving");
    try {
      await tripsRequest({}, { commandId: cmdRef.current, ...payload });
      cmdRef.current = newCommandId();
      setSaveState("saved");
      onSaved();
    } catch (err) {
      if (err instanceof TripApiError) {
        setError(err.message);
        if (initial && err.status === 409) {
          const current = await tripsRequest<ItineraryData>({
            view: "itinerary",
            id: tripId,
          }).catch(() => null);
          setLatest(
            current?.activities.find((item) => item.id === initial.id) ?? null,
          );
        }
        setSaveState(err.status === 409 ? "conflict" : "error");
      } else {
        setError("Chưa nhận được xác nhận từ máy chủ. Thay đổi chưa được lưu.");
        setSaveState("error");
      }
    }
  }

  return (
    <form className={styles.card} onSubmit={handleSubmit}>
      <h3>{initial ? "Chỉnh sửa hoạt động" : "Thêm hoạt động mới"}</h3>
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
      {saveState === "conflict" && (
        <p role="status" className={styles.alert}>
          Phát hiện xung đột đồng thời. Dữ liệu nháp vẫn được giữ để bạn kiểm
          tra và tải lại trước khi lưu.
        </p>
      )}

      {latest && (
        <aside className={styles.alert}>
          <strong>Bản đã lưu trên máy chủ</strong>
          <p>
            {latest.title} · {latest.startLocal} – {latest.endLocal}{" "}
            {latest.timeZone}
          </p>
          <p>{latest.notes}</p>
          <p>
            Giữ lại nội dung cần thiết rồi hủy bản nháp và mở lại để sửa trên
            phiên bản mới.
          </p>
        </aside>
      )}
      <div className={styles.formGrid}>
        <label className={styles.field}>
          <span>Tên hoạt động *</span>
          <input
            type="text"
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            placeholder="Ví dụ: Uống cafe sáng"
            maxLength={200}
            required
          />
        </label>
        <label className={styles.field}>
          <span>Loại hoạt động</span>
          <select
            value={activityType}
            onChange={(e) => setActivityType(e.target.value as ActivityType)}
          >
            {ACTIVITY_TYPES.map((t) => (
              <option key={t} value={t}>
                {ACTIVITY_TYPE_LABELS[t]}
              </option>
            ))}
          </select>
        </label>
        <label className={styles.field}>
          <span>Ngày xếp lịch</span>
          <select value={dayId} onChange={(e) => setDayId(e.target.value)}>
            <option value="">Chưa xếp ngày (Unscheduled)</option>
            {days.map((d) => (
              <option key={d.id} value={d.id}>
                Ngày {d.dayIndex}
                {d.calendarDate ? ` (${d.calendarDate})` : ""}
              </option>
            ))}
          </select>
        </label>
      </div>

      <label className={styles.checkboxLabel}>
        <input
          type="checkbox"
          checked={hasTime}
          onChange={(e) => setHasTime(e.target.checked)}
        />
        <span>Đặt giờ địa phương cụ thể (để trống nếu chưa chọn giờ)</span>
      </label>

      {hasTime && (
        <div className={styles.formGrid}>
          <label className={styles.field}>
            <span>Múi giờ điểm đến</span>
            <select
              value={timeZone}
              onChange={(e) => {
                setTimeZone(e.target.value);
                setStartOffset(undefined);
                setEndOffset(undefined);
              }}
            >
              {COMMON_TIMEZONES.map((tz) => (
                <option key={tz} value={tz}>
                  {tz}
                </option>
              ))}
            </select>
          </label>
          <label className={styles.field}>
            <span>Giờ bắt đầu (local)</span>
            <input
              type="datetime-local"
              value={startLocal}
              onChange={(e) => {
                setStartLocal(e.target.value);
                setStartOffset(undefined);
              }}
            />
          </label>
          {startOffsets.length > 1 && (
            <label className={styles.field}>
              <span>Chọn offset DST bắt đầu</span>
              <select
                value={startOffset ?? ""}
                onChange={(e) =>
                  setStartOffset(
                    e.target.value ? Number(e.target.value) : undefined,
                  )
                }
              >
                <option value="">-- Chọn --</option>
                {startOffsets.map((o) => (
                  <option key={o} value={o}>
                    UTC{o >= 0 ? "+" : ""}
                    {o / 60}
                  </option>
                ))}
              </select>
            </label>
          )}
          <label className={styles.field}>
            <span>Giờ kết thúc (tùy chọn, hỗ trợ qua đêm)</span>
            <input
              type="datetime-local"
              value={endLocal}
              onChange={(e) => {
                setEndLocal(e.target.value);
                setEndOffset(undefined);
              }}
            />
          </label>
          {endOffsets.length > 1 && (
            <label className={styles.field}>
              <span>Chọn offset DST kết thúc</span>
              <select
                value={endOffset ?? ""}
                onChange={(e) =>
                  setEndOffset(
                    e.target.value ? Number(e.target.value) : undefined,
                  )
                }
              >
                <option value="">-- Chọn --</option>
                {endOffsets.map((o) => (
                  <option key={o} value={o}>
                    UTC{o >= 0 ? "+" : ""}
                    {o / 60}
                  </option>
                ))}
              </select>
            </label>
          )}
        </div>
      )}

      <div className={styles.actions}>
        <span className={styles.muted}>
          Địa điểm M03:{" "}
          <strong>{placeName ?? "Chưa gắn địa điểm (tùy chọn)"}</strong>
        </span>
        <button
          type="button"
          className={styles.btn}
          onClick={() => setShowPicker((v) => !v)}
        >
          {showPicker ? "Ẩn Place Picker" : "Chọn Place M03"}
        </button>
      </div>

      {showPicker && (
        <PlacePicker
          tripShared={tripShared}
          selectedId={placeId}
          onSelect={(place: PlaceOption | null, confirmPriv: boolean) => {
            setPlaceId(place?.id ?? null);
            setPlaceName(place?.name ?? null);
            setConfirmPrivatePlace(confirmPriv);
            if (place && !title.trim()) setTitle("Điểm dừng");
            setShowPicker(false);
          }}
        />
      )}

      <div className={styles.formGrid}>
        <label className={styles.field}>
          <span>Chi phí dự kiến (không phải Expense thực tế M07)</span>
          <input
            type="number"
            min="0"
            step="0.01"
            value={estimatedCost}
            onChange={(e) => setEstimatedCost(e.target.value)}
            placeholder="0"
          />
        </label>
        <label className={styles.field}>
          <span>Tiền tệ dự kiến</span>
          <select
            value={estimatedCurrency}
            onChange={(e) => setEstimatedCurrency(e.target.value)}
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

      <fieldset className={styles.actions}>
        <legend>Người tham gia dự kiến</legend>
        {["owner", "partner"].map((person) => (
          <label key={person}>
            <input
              type="checkbox"
              checked={participants.includes(person)}
              onChange={(e) =>
                setParticipants(
                  e.target.checked
                    ? [...participants, person]
                    : participants.filter((p) => p !== person),
                )
              }
            />
            {person === "owner" ? "Chủ chuyến đi" : "Người đồng hành"}
          </label>
        ))}
      </fieldset>
      <label className={styles.field}>
        Thời lượng dự kiến (phút)
        <input
          type="number"
          min="1"
          value={duration}
          onChange={(e) => setDuration(e.target.value)}
        />
      </label>
      {initial && (
        <div className={styles.formGrid}>
          <label className={styles.field}>
            Thời gian thực tế (ghi rõ múi giờ)
            <input
              maxLength={200}
              value={actual}
              onChange={(e) => setActual(e.target.value)}
            />
          </label>
          <label className={styles.field}>
            Ghi chú hoàn thành
            <input
              maxLength={2000}
              value={completion}
              onChange={(e) => setCompletion(e.target.value)}
            />
          </label>
        </div>
      )}
      <label className={styles.field}>
        <span>Ghi chú hoạt động</span>
        <textarea
          rows={3}
          value={notes}
          onChange={(e) => setNotes(e.target.value)}
          maxLength={4000}
        />
      </label>

      <div className={styles.actions}>
        <button
          type="submit"
          className={`${styles.btn} ${styles.btnPrimary}`}
          disabled={saveState === "saving"}
        >
          {saveState === "saving" ? "Đang lưu…" : "Lưu hoạt động"}
        </button>
        <button type="button" className={styles.btn} onClick={onCancel}>
          Hủy
        </button>
      </div>
    </form>
  );
}
