import { dateKey } from "../month-view/calendar-dates";
import {
  eventContinuesFromPreviousDay,
  eventContinuesNextDay,
  type WeekEvent,
} from "../week-view/week-dates";

export function dayRange(date: Date): { from: string; through: string } {
  const key = dateKey(date);
  return { from: key, through: key };
}

function formatClock(value: string, timeZone: string | null): string {
  try {
    return new Intl.DateTimeFormat("vi-VN", {
      hour: "2-digit",
      minute: "2-digit",
      timeZone: timeZone ?? undefined,
    }).format(new Date(value));
  } catch {
    return "Giờ địa phương";
  }
}

export function formatDayEventTime(event: WeekEvent, key: string): string {
  if (event.is_all_day) return "Cả ngày";
  if (eventContinuesFromPreviousDay(event, key)) {
    if (event.end_at && !eventContinuesNextDay(event, key)) {
      return `Tiếp diễn · đến ${formatClock(event.end_at, event.time_zone)}`;
    }
    return "Tiếp diễn cả ngày";
  }
  if (!event.start_at) return "Giờ chưa xác định";
  const start = formatClock(event.start_at, event.time_zone);
  return event.end_at
    ? `${start}–${formatClock(event.end_at, event.time_zone)}`
    : start;
}

export function dayEventDescription(event: WeekEvent, key: string): string {
  if (event.status === "cancelled") return "Đã hủy";
  if (
    eventContinuesFromPreviousDay(event, key) ||
    eventContinuesNextDay(event, key)
  ) {
    return "Sự kiện kéo dài qua ngày";
  }
  return event.category;
}
