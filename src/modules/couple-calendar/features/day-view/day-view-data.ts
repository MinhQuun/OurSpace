import { displayClock } from "../display/display";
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

export function formatDayEventTime(event: WeekEvent, key: string): string {
  if (event.is_all_day) return "Cả ngày";
  if (eventContinuesFromPreviousDay(event, key)) {
    if (event.end_at && !eventContinuesNextDay(event, key)) {
      return `Tiếp diễn · đến ${displayClock(event.end_at, event.time_zone, event.hourCycle)}`;
    }
    return "Tiếp diễn cả ngày";
  }
  if (!event.start_at) return "Giờ chưa xác định";
  const start = displayClock(event.start_at, event.time_zone, event.hourCycle);
  return event.end_at
    ? `${start}–${displayClock(event.end_at, event.time_zone, event.hourCycle)}`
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
