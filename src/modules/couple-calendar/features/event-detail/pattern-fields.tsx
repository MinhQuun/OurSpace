import { expandRecurrence, validReplacement, type RecurrenceRule } from "../recurrence/recurrence";
import type { CalendarEventDetail } from "../../service.server";
import { projectTime } from "../recurrence/preview";
import styles from "./event-detail.module.css";

const units = { daily: "ngày", weekly: "tuần", monthly: "tháng", yearly: "năm" };

export function previewPattern(anchor: string, rule: RecurrenceRule, cutoff?: string) {
  if (!validReplacement(rule)) return [];
  return expandRecurrence({
    seriesId: "preview", startDate: anchor, rule, from: anchor,
    through: cutoff ?? "9999-12-31", limit: 6,
  });
}

export default function PatternFields({ event, pattern, anchor, cutoff, onChange, disabled }: {
  event: CalendarEventDetail;
  pattern: RecurrenceRule;
  anchor: string;
  cutoff?: string;
  onChange: (pattern: RecurrenceRule) => void;
  disabled: boolean;
}) {
  const preview = previewPattern(anchor, pattern, cutoff);
  const rule = event.recurrence_rule;
  const labels = preview.map(({ originalDate }) => {
    if (!rule || !event.time_zone || !event.series_start_local) return originalDate;
    const time = projectTime(originalDate, event.series_start_local, event.series_end_local ?? null, event.time_zone,
      rule, originalDate === event.series_start ? event.series_offsets : undefined);
    if (!time) return originalDate + " (bỏ qua do giờ không hợp lệ)";
    const shifted = time.start.local.slice(11, 16) !== event.series_start_local.slice(11, 16);
    return originalDate + " " + time.start.local.slice(11, 16) + (shifted ? " (đã dịch giờ)" : "");
  });
  const base = { frequency: pattern.frequency, interval: pattern.interval };
  return (
    <fieldset disabled={disabled} className={styles.responseForm} style={{ minWidth: 0 }}>
      <legend>Quy tắc mới tính từ {anchor}</legend>
      <label className={styles.field}>
        Lặp sau mỗi
        <input type="number" min={1} max={52} value={pattern.interval || ""}
          onChange={e => onChange({ ...pattern, interval: Number(e.target.value) })} />
      </label>
      <label className={styles.field}>
        Đơn vị lặp
        <select value={pattern.frequency}
          onChange={e => onChange({ ...pattern, frequency: e.target.value as RecurrenceRule["frequency"] })}>
          {Object.entries(units).map(([key, name]) => <option key={key} value={key}>{name}</option>)}
        </select>
      </label>
      <label className={styles.field}>
        Giới hạn mới
        <select value={pattern.count !== undefined ? "count" : pattern.endDate !== undefined ? "day" : "open"}
          onChange={e => onChange(e.target.value === "count" ? { ...base, count: 1 }
            : e.target.value === "day" ? { ...base, endDate: cutoff ?? anchor } : base)}>
          <option value="count">Theo số lần</option>
          <option value="day">Đến ngày</option>
          <option value="open">{cutoff ? "Giữ ngày kết thúc" : "Không giới hạn"}</option>
        </select>
      </label>
      {pattern.count !== undefined && <label className={styles.field}>
        Số lần tính từ mốc
        <input type="number" min={1} max={1000} value={pattern.count || ""}
          onChange={e => onChange({ ...base, count: Number(e.target.value) })} />
      </label>}
      {pattern.endDate !== undefined && <label className={styles.field}>
        Ngày cuối của quy tắc
        <input type="date" min={anchor} max={cutoff} value={pattern.endDate}
          onChange={e => onChange({ ...base, endDate: e.target.value })} />
      </label>}
      {cutoff && <p>Chuỗi không vượt quá {cutoff}, kể cả khi chọn nhiều lần hơn.</p>}
      <p aria-live="polite">{preview.length
        ? "Ngày theo quy tắc trước khi áp dụng ngoại lệ — " + labels.join(", ")
        : "Kiểm tra khoảng lặp và giới hạn mới."}</p>
      {event.time_zone && rule && <p>Giờ gốc theo {event.time_zone} trước khi áp dụng những lần đã sửa giờ.
        Khi chuyển giờ mùa hè, giờ không tồn tại sẽ {rule.dstGapPolicy === "shift_forward" ? "dịch về sau" : "bị bỏ qua"},
        giờ lặp lại dùng lần {rule.dstFoldPolicy === "later" ? "sau" : "đầu"}.</p>}
      <p>Giữ ngày gốc của các lần đã dời, hủy, sửa riêng và liên kết. Nếu quy tắc mới bỏ một ngày,
        ngoại lệ và liên kết ngày đó vẫn được lưu nhưng không xuất hiện trên lịch. Lời nhắc của ngày bị bỏ sẽ tắt.
        Nếu ngày đó xuất hiện lại, ngoại lệ vẫn áp dụng và bạn cần đặt lại lời nhắc.</p>
    </fieldset>
  );
}
