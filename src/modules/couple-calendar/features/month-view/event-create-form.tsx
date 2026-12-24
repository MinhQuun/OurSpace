"use client";

import { useRouter } from "next/navigation";
import { useMemo, useRef, useState, type FormEvent } from "react";
import { checkConflicts, ConflictWarning, type Warning } from "../conflicts/conflict-warning";
import { validateRecurrenceRule } from "../recurrence/recurrence";
import { previewSeries } from "../recurrence/preview";
import { dateFromKey } from "./calendar-dates";
import { possibleOffsetMinutes, resolveLocalDateTime } from "../../time";
import styles from "./event-create-form.module.css";

type Props = {
  defaultDate: string;
  onCreated: () => void;
  onCancel: () => void;
};

type Category =
  | "couple_date"
  | "anniversary"
  | "birthday"
  | "trip"
  | "personal"
  | "appointment"
  | "custom";

function offsetsFor(local: string, timeZone: string): number[] | null {
  if (!local || !timeZone) return null;
  try {
    return possibleOffsetMinutes(local, timeZone);
  } catch {
    return null;
  }
}

function offsetLabel(minutes: number) {
  const sign = minutes < 0 ? "−" : "+";
  const absolute = Math.abs(minutes);
  const hours = String(Math.floor(absolute / 60)).padStart(2, "0");
  const remainder = String(absolute % 60).padStart(2, "0");
  return `UTC${sign}${hours}:${remainder}`;
}

function selectedOffset(offsets: number[] | null, choice: number | null) {
  if (!offsets?.length) return null;
  if (offsets.length === 1) return offsets[0];
  return choice !== null && offsets.includes(choice) ? choice : null;
}

export default function EventCreateForm({
  defaultDate,
  onCreated,
  onCancel,
}: Props) {
  const router = useRouter();
  const [title, setTitle] = useState("");
  const [location, setLocation] = useState("");
  const [status, setStatus] = useState("tentative");
  const [share, setShare] = useState(false);
  const [category, setCategory] = useState<Category>("personal");
  const [description, setDescription] = useState("");
  const [repeatFrequency, setRepeatFrequency] = useState("none");
  const [repeatInterval, setRepeatInterval] = useState("1");
  const [repeatCount, setRepeatCount] = useState("");
  const [repeatEndDate, setRepeatEndDate] = useState("");
  const [repeatUnit, setRepeatUnit] = useState<"day" | "week" | "month" | "year">("week");
  const [monthlyMode, setMonthlyMode] = useState<"date" | "weekday">("date");
  const [monthlyWeekOfMonth, setMonthlyWeekOfMonth] = useState("1");
  const [dstGapPolicy, setDstGapPolicy] = useState<"skip" | "shift_forward">("skip");
  const [dstFoldPolicy, setDstFoldPolicy] = useState<"earlier" | "later">("earlier");
  const [kind, setKind] = useState<"all_day" | "timed">("all_day");
  const [startDate, setStartDate] = useState(defaultDate);
  const [endDate, setEndDate] = useState("");
  const [startLocal, setStartLocal] = useState(`${defaultDate}T19:00`);
  const [endLocal, setEndLocal] = useState("");
  const [timeZone, setTimeZone] = useState(
    () => Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC",
  );
  const [startOffsetChoice, setStartOffsetChoice] = useState<number | null>(
    null,
  );
  const [endOffsetChoice, setEndOffsetChoice] = useState<number | null>(null);
  const [titleError, setTitleError] = useState("");
  const [error, setError] = useState("");
  const [saving, setSaving] = useState(false);
  const [warning, setWarning] = useState<Warning | null>(null);
  const [dirty, setDirty] = useState(false);
  const intent = useRef<{ fingerprint: string; commandId: string } | null>(
    null,
  );

  const startOffsets = useMemo(
    () => offsetsFor(startLocal, timeZone),
    [startLocal, timeZone],
  );
  const endOffsets = useMemo(
    () => offsetsFor(endLocal, timeZone),
    [endLocal, timeZone],
  );
  const startChoice = selectedOffset(startOffsets, startOffsetChoice);
  const endChoice = selectedOffset(endOffsets, endOffsetChoice);

  const recurrenceRule = useMemo(() => {
    if (repeatFrequency === "none") return undefined;
    const rule = {
      frequency: repeatFrequency,
      interval: Number(repeatInterval),
      ...(repeatFrequency === "custom" ? { unit: repeatUnit } : {}),
      ...(repeatFrequency === "weekly"
        ? { weekdays: [new Date(`${kind === "all_day" ? startDate : startLocal.slice(0, 10)}T00:00:00Z`).getUTCDay()] }
        : {}),
      ...(repeatFrequency === "monthly"
        ? monthlyMode === "date"
          ? { dayOfMonth: Number((kind === "all_day" ? startDate : startLocal.slice(0, 10)).slice(8)) }
          : {
              weekOfMonth: monthlyWeekOfMonth === "last" ? -1 : Number(monthlyWeekOfMonth),
              weekdays: [new Date(`${kind === "all_day" ? startDate : startLocal.slice(0, 10)}T00:00:00Z`).getUTCDay()],
            }
        : {}),
      ...(kind === "timed" ? { dstGapPolicy, dstFoldPolicy } : {}),
      ...(repeatCount ? { count: Number(repeatCount) } : repeatEndDate ? { endDate: repeatEndDate } : {}),
    };
    return validateRecurrenceRule(rule) ? rule : undefined;
  }, [repeatFrequency, repeatInterval, repeatUnit, kind, startDate, startLocal, monthlyMode,
    monthlyWeekOfMonth, dstGapPolicy, dstFoldPolicy, repeatCount, repeatEndDate]);
  const preview = useMemo(() => {
    if (!recurrenceRule) return [];
    try {
      return previewSeries(kind === "all_day" ? startDate : startLocal, endLocal, timeZone, recurrenceRule, {
        start: startChoice, end: endChoice,
      });
    } catch {
      return [];
    }
  }, [recurrenceRule, kind, startDate, startLocal, endLocal, timeZone, startChoice, endChoice]);

  function changed() {
    setWarning(null);
    setDirty(true);
    setError("");
    setTitleError("");
  }

  function cancel() {
    if (dirty && !window.confirm("Bỏ các thay đổi chưa lưu của sự kiện này?"))
      return;
    onCancel();
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const cleanTitle = title.trim();
    if (!cleanTitle) {
      setTitleError("Nhập tiêu đề sự kiện.");
      return;
    }

    let timing:
      | { kind: "all_day"; startDate: string; endDate?: string }
      | {
          kind: "timed";
          startLocal: string;
          endLocal?: string;
          timeZone: string;
          startOffsetMinutes?: number;
          endOffsetMinutes?: number;
        };

    if (kind === "all_day") {
      if (!dateFromKey(startDate)) {
        setError("Chọn ngày bắt đầu hợp lệ.");
        return;
      }
      if (endDate && (!dateFromKey(endDate) || endDate < startDate)) {
        setError("Ngày kết thúc phải bằng hoặc sau ngày bắt đầu.");
        return;
      }
      timing = { kind, startDate, ...(endDate ? { endDate } : {}) };
    } else {
      if (!startLocal || startOffsets === null) {
        setError("Nhập giờ bắt đầu và múi giờ IANA hợp lệ.");
        return;
      }
      if (startOffsets.length === 0) {
        setError(
          "Giờ bắt đầu này không tồn tại do đổi giờ mùa hè. Chọn giờ khác.",
        );
        return;
      }
      if (startChoice === null) {
        setError("Chọn độ lệch UTC cho lần xuất hiện của giờ bắt đầu này.");
        return;
      }

      let startInstant: string;
      try {
        startInstant = resolveLocalDateTime(
          startLocal,
          timeZone,
          startChoice,
        ).instant;
      } catch {
        setError("Kiểm tra ngày, giờ và múi giờ bắt đầu.");
        return;
      }

      if (!endLocal) {
        setError("Chọn giờ kết thúc để kiểm tra trùng lịch.");
        return;
      }
      if (endLocal) {
        if (endOffsets === null) {
          setError("Nhập giờ kết thúc và múi giờ hợp lệ.");
          return;
        }
        if (endOffsets.length === 0) {
          setError(
            "Giờ kết thúc này không tồn tại do đổi giờ mùa hè. Chọn giờ khác.",
          );
          return;
        }
        if (endChoice === null) {
          setError("Chọn độ lệch UTC cho lần xuất hiện của giờ kết thúc này.");
          return;
        }
        try {
          const endInstant = resolveLocalDateTime(
            endLocal,
            timeZone,
            endChoice,
          ).instant;
          if (Date.parse(endInstant) <= Date.parse(startInstant)) {
            setError("Giờ kết thúc phải sau giờ bắt đầu theo thời điểm thực.");
            return;
          }
        } catch {
          setError("Kiểm tra ngày, giờ và múi giờ kết thúc.");
          return;
        }
      }

      timing = {
        kind,
        startLocal,
        ...(endLocal ? { endLocal } : {}),
        timeZone,
        startOffsetMinutes: startChoice,
        ...(endLocal ? { endOffsetMinutes: endChoice! } : {}),
      };
    }

    if (repeatFrequency !== "none" && (!recurrenceRule || !preview.length)) {
      setError("Kiểm tra lại chu kỳ, thời gian và ngày kết thúc.");
      return;
    }
    const command = {
      title: cleanTitle,
      category, status, location: location.trim() || null,
      ...(description.trim() ? { description: description.trim() } : {}),
      timing,
      ...(recurrenceRule ? { recurrenceRule } : {}),
    };
    const fingerprint = JSON.stringify(command);
    if (intent.current?.fingerprint !== fingerprint) {
      intent.current = {
        fingerprint,
        commandId: window.crypto.randomUUID(),
      };
    }

    setSaving(true);
    setError("");
    try {
      if (kind === "timed" && warning?.fingerprint !== fingerprint) {
        const request = recurrenceRule
          ? { intervals: preview.flatMap((row) => row.interval ? [row.interval] : []) }
          : {
              start: resolveLocalDateTime(startLocal, timeZone, startChoice!).instant,
              end: resolveLocalDateTime(endLocal, timeZone, endChoice!).instant,
            };
        const next = await checkConflicts(request, timeZone, fingerprint);
        if (next) {
          setWarning(next);
          return;
        }
      }
      const response = await fetch("/api/calendar/events", {
        method: "POST",
        cache: "no-store",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          ...command,
          commandId: intent.current.commandId,
        }),
      });
      if (!response.ok) {
        const message =
          response.status === 401
            ? "Đăng nhập lại để lưu sự kiện."
            : response.status === 403
              ? "Bạn không có quyền tạo sự kiện này."
              : response.status === 409
                ? "Lệnh lưu bị xung đột. Kiểm tra thông tin rồi thử lại."
                : response.status === 400
                  ? "Ngày, giờ hoặc thông tin sự kiện chưa hợp lệ."
                  : "Chưa xác nhận lưu được. Dữ liệu vẫn còn trên form; hãy thử lại.";
        setError(message);
        return;
      }
      const result: unknown = await response.json();
      if (
        !result ||
        typeof result !== "object" ||
        !("event" in result) ||
        !result.event ||
        typeof result.event !== "object" ||
        !("id" in result.event) ||
        typeof result.event.id !== "string"
      ) {
        setError(
          "Phản hồi lưu chưa xác nhận được. Dữ liệu vẫn còn trên form; hãy thử lại.",
        );
        return;
      }
      if (share) router.push("/calendar/events/" + result.event.id + "#sharing");
      else onCreated();
    } catch {
      setError(
        "Chưa xác nhận lưu được. Dữ liệu vẫn còn trên form; hãy thử lại.",
      );
    } finally {
      setSaving(false);
    }
  }

  return (
    <section className={styles.panel} aria-labelledby="create-event-title">
      <div className={styles.heading}>
        <div>
          <p className={styles.kicker}>TẠO SỰ KIỆN</p>
          <h4 id="create-event-title">Thêm vào ngày {defaultDate}</h4>
        </div>
        <span className={styles.private}>🔒 Riêng tư</span>
      </div>
      <p className={styles.privacyNote}>
        Chỉ tài khoản của bạn có thể xem cho đến khi bạn chủ động chia sẻ.
      </p>

      <form onChangeCapture={() => setWarning(null)} onSubmit={(event) => void submit(event)} noValidate>
        <label className={styles.field} htmlFor="calendar-event-title">
          Tiêu đề <span aria-hidden="true">*</span>
          <input
            id="calendar-event-title"
            value={title}
            maxLength={200}
            required
            aria-invalid={Boolean(titleError)}
            aria-describedby={
              titleError ? "calendar-event-title-error" : undefined
            }
            onChange={(event) => {
              setTitle(event.target.value);
              changed();
            }}
          />
          {titleError && (
            <span id="calendar-event-title-error" className={styles.fieldError}>
              {titleError}
            </span>
          )}
        </label>

        <label className={styles.field} htmlFor="calendar-event-category">
          Loại sự kiện
          <select
            id="calendar-event-category"
            value={category}
            onChange={(event) => {
              setCategory(event.target.value as Category);
              changed();
            }}
          >
            <option value="personal">Cá nhân</option>
            <option value="couple_date">Hẹn hò</option>
            <option value="anniversary">Kỷ niệm</option>
            <option value="birthday">Sinh nhật</option>
            <option value="trip">Chuyến đi</option>
            <option value="appointment">Cuộc hẹn</option>
            <option value="custom">Khác</option>
          </select>
        </label>

        <label className={styles.field}>Địa điểm
          <input value={location} maxLength={300} onChange={(e) => { setLocation(e.target.value); changed(); }} />
        </label>
        <label className={styles.field}>Trạng thái
          <select value={status} onChange={(e) => { setStatus(e.target.value); changed(); }}>
            <option value="tentative">Dự kiến</option>
            <option value="confirmed">Đã xác nhận</option>
          </select>
        </label>
        <label className={styles.field}>Lịch lưu sự kiện
          <select value={share ? "shared" : "mine"} onChange={(e) => setShare(e.target.value === "shared")}>
            <option value="mine">Lịch cá nhân</option>
            <option value="shared">Lịch chung</option>
          </select>
        </label>
        {share && <p>Sự kiện được lưu riêng tư trước. Chọn người nhận và xác nhận quyền ở bước tiếp theo để đưa vào lịch chung.</p>}
        <label className={styles.field} htmlFor="calendar-event-description">
          Ghi chú <span className={styles.optional}>(không bắt buộc)</span>
          <textarea
            id="calendar-event-description"
            value={description}
            maxLength={2000}
            rows={3}
            onChange={(event) => {
              setDescription(event.target.value);
              changed();
            }}
          />
        </label>

        <fieldset className={styles.timingChoices}>
          <legend>Thời gian</legend>
          <label>
            <input
              type="radio"
              name="calendar-event-kind"
              value="all_day"
              checked={kind === "all_day"}
              onChange={() => {
                setKind("all_day");
                changed();
              }}
            />
            Sự kiện cả ngày
          </label>
          <label>
            <input
              type="radio"
              name="calendar-event-kind"
              value="timed"
              checked={kind === "timed"}
              onChange={() => {
                setKind("timed");
                changed();
              }}
            />
            Sự kiện có giờ
          </label>
        </fieldset>

        {kind === "all_day" ? (
          <div className={styles.timingGrid}>
            <label className={styles.field} htmlFor="calendar-event-start-date">
              Ngày bắt đầu
              <input
                id="calendar-event-start-date"
                type="date"
                value={startDate}
                onChange={(event) => {
                  setStartDate(event.target.value);
                  changed();
                }}
              />
            </label>
            <label className={styles.field} htmlFor="calendar-event-end-date">
              Ngày kết thúc{" "}
              <span className={styles.optional}>(không bắt buộc)</span>
              <input
                id="calendar-event-end-date"
                type="date"
                value={endDate}
                min={startDate}
                onChange={(event) => {
                  setEndDate(event.target.value);
                  changed();
                }}
              />
              <span className={styles.help}>
                Ngày kết thúc được tính gồm cả ngày đã chọn.
              </span>
            </label>
          </div>
        ) : (
          <>
            <label className={styles.field} htmlFor="calendar-event-time-zone">
              Múi giờ IANA
              <input
                id="calendar-event-time-zone"
                value={timeZone}
                maxLength={100}
                autoComplete="off"
                spellCheck={false}
                onChange={(event) => {
                  setTimeZone(event.target.value);
                  setStartOffsetChoice(null);
                  setEndOffsetChoice(null);
                  changed();
                }}
              />
              <span className={styles.help}>
                Ví dụ: Asia/Ho_Chi_Minh hoặc Europe/Paris.
              </span>
            </label>
            <div className={styles.timingGrid}>
              <label
                className={styles.field}
                htmlFor="calendar-event-start-local"
              >
                Bắt đầu
                <input
                  id="calendar-event-start-local"
                  type="datetime-local"
                  value={startLocal}
                  onChange={(event) => {
                    setStartLocal(event.target.value);
                    setStartOffsetChoice(null);
                    changed();
                  }}
                />
              </label>
              <label
                className={styles.field}
                htmlFor="calendar-event-end-local"
              >
                Kết thúc
                <input
                  id="calendar-event-end-local"
                  type="datetime-local"
                  value={endLocal}
                  min={startLocal}
                  onChange={(event) => {
                    setEndLocal(event.target.value);
                    setEndOffsetChoice(null);
                    changed();
                  }}
                />
              </label>
            </div>
            {startOffsets?.length === 0 && startLocal && (
              <p className={styles.fieldError} role="status">
                Giờ bắt đầu này không tồn tại do đổi giờ mùa hè.
              </p>
            )}
            {startOffsets && startOffsets.length > 1 && (
              <fieldset className={styles.offsetChoices}>
                <legend>Chọn độ lệch UTC cho giờ bắt đầu lặp</legend>
                {startOffsets.map((offset, index) => (
                  <label key={offset}>
                    <input
                      type="radio"
                      name="calendar-start-offset"
                      checked={startOffsetChoice === offset}
                      onChange={() => {
                        setStartOffsetChoice(offset);
                        changed();
                      }}
                    />
                    {offsetLabel(offset)} · lần {index + 1}
                  </label>
                ))}
              </fieldset>
            )}
            {endOffsets?.length === 0 && endLocal && (
              <p className={styles.fieldError} role="status">
                Giờ kết thúc này không tồn tại do đổi giờ mùa hè.
              </p>
            )}
            {endOffsets && endOffsets.length > 1 && (
              <fieldset className={styles.offsetChoices}>
                <legend>Chọn độ lệch UTC cho giờ kết thúc lặp</legend>
                {endOffsets.map((offset, index) => (
                  <label key={offset}>
                    <input
                      type="radio"
                      name="calendar-end-offset"
                      checked={endOffsetChoice === offset}
                      onChange={() => {
                        setEndOffsetChoice(offset);
                        changed();
                      }}
                    />
                    {offsetLabel(offset)} · lần {index + 1}
                  </label>
                ))}
              </fieldset>
            )}
          </>
        )}

        <fieldset className={styles.timingChoices}>
          <legend>Lặp lại</legend>
          <label className={styles.field} htmlFor="calendar-event-repeat-frequency">
            Chu kỳ
            <select
              id="calendar-event-repeat-frequency"
              value={repeatFrequency}
              onChange={(event) => {
                setRepeatFrequency(event.target.value);
                changed();
              }}
            >
              <option value="none">Không lặp</option>
              <option value="daily">Hằng ngày</option>
              <option value="weekly">Hằng tuần</option>
              <option value="monthly">Hằng tháng</option>
              <option value="yearly">Hằng năm</option>
              <option value="custom">Khoảng tùy chỉnh</option>
            </select>
          </label>
          {repeatFrequency !== "none" && (
            <div className={styles.timingGrid}>
              <label className={styles.field} htmlFor="calendar-event-repeat-interval">
                Lặp mỗi
                <input
                  id="calendar-event-repeat-interval"
                  type="number"
                  min={1}
                  max={52}
                  value={repeatInterval}
                  onChange={(event) => {
                    setRepeatInterval(event.target.value);
                    changed();
                  }}
                />
              </label>
              {repeatFrequency === "custom" && (
                <label className={styles.field} htmlFor="calendar-event-repeat-unit">
                  Đơn vị
                  <select id="calendar-event-repeat-unit" value={repeatUnit} onChange={(event) => setRepeatUnit(event.target.value as typeof repeatUnit)}>
                    <option value="day">Ngày</option>
                    <option value="week">Tuần</option>
                    <option value="month">Tháng</option>
                    <option value="year">Năm</option>
                  </select>
                </label>
              )}
              {repeatFrequency === "monthly" && (
                <>
                  <label className={styles.field} htmlFor="calendar-event-monthly-mode">
                    Lặp theo
                    <select id="calendar-event-monthly-mode" value={monthlyMode} onChange={(event) => setMonthlyMode(event.target.value as typeof monthlyMode)}>
                      <option value="date">Ngày trong tháng</option>
                      <option value="weekday">Thứ trong tháng</option>
                    </select>
                  </label>
                  {monthlyMode === "weekday" && (
                    <label className={styles.field} htmlFor="calendar-event-monthly-ordinal">
                      Vị trí thứ trong tháng
                      <select id="calendar-event-monthly-ordinal" value={monthlyWeekOfMonth} onChange={(event) => setMonthlyWeekOfMonth(event.target.value)}>
                        <option value="1">Lần thứ nhất</option>
                        <option value="2">Lần thứ hai</option>
                        <option value="3">Lần thứ ba</option>
                        <option value="4">Lần thứ tư</option>
                        <option value="5">Lần thứ năm</option>
                        <option value="last">Lần cuối</option>
                      </select>
                    </label>
                  )}
                </>
              )}
              <label className={styles.field} htmlFor="calendar-event-repeat-count">
                Số lần <span className={styles.optional}>(để trống nếu dùng ngày kết thúc)</span>
                <input
                  id="calendar-event-repeat-count"
                  type="number"
                  min={1}
                  max={1000}
                  value={repeatCount}
                  onChange={(event) => {
                    setRepeatCount(event.target.value);
                    if (event.target.value) setRepeatEndDate("");
                    changed();
                  }}
                />
              </label>
              {!repeatCount && (
                <label className={styles.field} htmlFor="calendar-event-repeat-end">
                  Kết thúc vào ngày
                  <input id="calendar-event-repeat-end" type="date" min={kind === "all_day" ? startDate : startLocal.slice(0, 10)} value={repeatEndDate} onChange={(event) => { setRepeatEndDate(event.target.value); changed(); }} />
                </label>
              )}
              {kind === "timed" && (
                <>
                  <label className={styles.field} htmlFor="calendar-event-dst-gap">
                    Giờ không tồn tại khi đổi DST
                    <select id="calendar-event-dst-gap" value={dstGapPolicy} onChange={(event) => setDstGapPolicy(event.target.value as typeof dstGapPolicy)}>
                      <option value="skip">Bỏ qua occurrence đó</option>
                      <option value="shift_forward">Dịch tới giờ hợp lệ kế tiếp</option>
                    </select>
                  </label>
                  <label className={styles.field} htmlFor="calendar-event-dst-fold">
                    Giờ bị lặp khi đổi DST
                    <select id="calendar-event-dst-fold" value={dstFoldPolicy} onChange={(event) => setDstFoldPolicy(event.target.value as typeof dstFoldPolicy)}>
                      <option value="earlier">Dùng lần đầu</option>
                      <option value="later">Dùng lần sau</option>
                    </select>
                  </label>
                </>
              )}
            </div>
          )}
        </fieldset>

        {!!preview.length && (
          <section aria-label="Xem trước lịch lặp">
            <strong>Các lần sắp tới{kind === "timed" ? " · " + timeZone : ""}</strong>
            <ol>{preview.slice(0, 5).map(({ label }) => <li key={label}>{label}</li>)}</ol>
            {kind === "timed" && <p>Khi lưu, kiểm tra trùng lịch cho {preview.length} lần trong bản xem trước, tối đa 12 lần.</p>}
          </section>
        )}
        {warning && <div className={styles.error}><ConflictWarning warning={warning} zone={timeZone} /></div>}
        {error && (
          <p className={styles.error} role="alert">
            {error}
          </p>
        )}
        <div className={styles.actions}>
          <button
            className={styles.saveButton}
            type="submit"
            disabled={saving}
            aria-busy={saving}
          >
            {saving ? "Đang xử lý…" : warning ? "Vẫn lưu sự kiện" : share ? "Lưu và chọn quyền chia sẻ" : "Lưu sự kiện riêng tư"}
          </button>
          <button
            className={styles.cancelButton}
            type="button"
            onClick={cancel}
            disabled={saving}
          >
            Bỏ qua
          </button>
        </div>
      </form>
    </section>
  );
}
