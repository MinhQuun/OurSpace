"use client";

import { useEffect, useState } from "react";
import {
  defaultCalendarPreferences,
  type CalendarPreferences,
} from "./use-calendar-display";

const labels: Record<string, string> = {
  0: "Đúng giờ",
  10: "Trước 10 phút",
  30: "Trước 30 phút",
  60: "Trước 1 giờ",
  1440: "Trước 1 ngày",
};

export default function CalendarPreferencesForm() {
  const [value, setValue] = useState<CalendarPreferences>(defaultCalendarPreferences);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState("");

  useEffect(() => {
    const controller = new AbortController();
    fetch("/api/calendar/preferences", { cache: "no-store", signal: controller.signal })
      .then(async (response) => {
        if (!response.ok) throw new Error();
        const data = await response.json();
        setValue({ ...defaultCalendarPreferences, ...data });
      })
      .catch(() => {
        if (!controller.signal.aborted) setMessage("Không thể tải cài đặt lịch.");
      })
      .finally(() => { if (!controller.signal.aborted) setLoading(false); });
    return () => controller.abort();
  }, []);

  function update(patch: Partial<CalendarPreferences>) {
    setValue((current) => ({ ...current, ...patch }));
  }

  async function save(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (saving) return;
    setSaving(true);
    setMessage("");
    try {
      const response = await fetch("/api/calendar/preferences", {
        method: "PATCH",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          commandId: crypto.randomUUID(),
          version: value.version,
          weekStart: value.week_start,
          defaultView: value.default_view,
          showPersonal: value.show_personal,
          showShared: value.show_shared,
          showCounter: value.show_counter,
          defaultReminderOffsets: value.default_reminder_offsets,
        }),
      });
      if (!response.ok) {
        setMessage(response.status === 409 ? "Cài đặt đã đổi ở nơi khác. Hãy tải lại trang." : "Không thể lưu cài đặt.");
        return;
      }
      const result = await response.json();
      setValue((current) => ({ ...current, version: result.version }));
      setMessage("Đã lưu cài đặt lịch trên tài khoản của bạn.");
      window.dispatchEvent(new Event("ourspace:calendar-preferences-changed"));
    } catch {
      setMessage("Chưa xác nhận lưu được. Hãy thử lại.");
    } finally {
      setSaving(false);
    }
  }

  return <form onSubmit={save} aria-busy={loading || saving}>
    <h1>Cài đặt lịch cá nhân</h1>
    <p>Các lựa chọn này chỉ đổi cách hiển thị và lời nhắc mặc định của bạn.</p>
    <fieldset disabled={loading || saving}>
      <legend>Hiển thị lịch</legend>
      <label>Tuần bắt đầu
        <select value={value.week_start} onChange={(e) => update({ week_start: e.target.value as CalendarPreferences["week_start"] })}>
          <option value="monday">Thứ Hai</option><option value="sunday">Chủ nhật</option>
        </select>
      </label>
      <label>Chế độ xem mặc định
        <select value={value.default_view} onChange={(e) => update({ default_view: e.target.value as CalendarPreferences["default_view"] })}>
          <option value="month">Tháng</option><option value="week">Tuần</option><option value="day">Ngày</option><option value="agenda">Agenda</option>
        </select>
      </label>
      <label><input type="checkbox" checked={value.show_personal} onChange={(e) => update({ show_personal: e.target.checked })} /> Hiện Lịch cá nhân</label>
      <label><input type="checkbox" checked={value.show_shared} onChange={(e) => update({ show_shared: e.target.checked })} /> Hiện Lịch chung</label>
      <label><input type="checkbox" checked={value.show_counter} onChange={(e) => update({ show_counter: e.target.checked })} /> Hiện bộ đếm ngày kỷ niệm</label>
    </fieldset>
    <fieldset disabled={loading || saving}>
      <legend>Nhắc mặc định cho Event mới</legend>
      <p>Chọn tối đa 4 mốc nhắc. Bỏ chọn một mốc để đổi sang mốc khác.</p>
      {Object.entries(labels).map(([raw, label]) => {
        const offset = Number(raw);
        return <label key={raw}>
          <input type="checkbox" checked={value.default_reminder_offsets.includes(offset)}
            disabled={value.default_reminder_offsets.length >= 4 && !value.default_reminder_offsets.includes(offset)}
            onChange={(e) => update({ default_reminder_offsets: e.target.checked
              ? [...value.default_reminder_offsets, offset].sort((a,b) => a-b)
              : value.default_reminder_offsets.filter((item) => item !== offset) })} />
          {label}
        </label>;
      })}
    </fieldset>
    <button type="submit" disabled={loading || saving}>{saving ? "Đang lưu…" : "Lưu cài đặt"}</button>
    <p role="status">{message}</p>
  </form>;
}
