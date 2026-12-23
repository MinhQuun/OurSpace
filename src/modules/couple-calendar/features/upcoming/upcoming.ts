import type { Anniversary, CalendarEvent } from "../../service.server";
import { anniversaryOccurrence } from "../anniversary/anniversary-date";
import { displayDate, displayRange } from "../display/display";

export function addDays(day: string, count: number) {
  return new Date(Date.parse(day) + count * 86_400_000).toISOString().slice(0, 10);
}

export function upcomingEvents(events: CalendarEvent[], now: Date, timezone: string) {
  const today = displayDate(now, timezone);
  const through = addDays(today, 29);
  const tomorrow = addDays(today, 1);
  const sunday = addDays(today, (7 - new Date(today).getUTCDay()) % 7);
  return displayRange(events, today, through, timezone)
    .filter((event) => ["confirmed", "tentative"].includes(event.status) &&
      (event.is_all_day || +(event.end_at ?? event.start_at ?? 0) > +now))
    .map((event) => {
      const day = event.start_date < today ? today : event.start_date;
      const group = day === today ? "Hôm nay" : day === tomorrow ? "Ngày mai"
        : day <= sunday ? "Tuần này" : "Sắp tới";
      return {
        id: event.id, title: event.title, day, group, original: event.original_start_date,
        startDate: event.start_date, ongoing: !!event.start_at && event.start_at <= now,
        start: event.start_at?.toISOString() ?? null, status: event.status,
        occurrence: event.original_start_date ?? (event.start_local?.slice(0, 10) || event.start_date),
      };
    }).sort((a, b) => a.day.localeCompare(b.day) || (a.start ?? "").localeCompare(b.start ?? "") ||
      a.title.localeCompare(b.title, "vi"));
}

export function upcomingAnniversaries(rows: Anniversary[]) {
  return rows.flatMap((item) => {
    const date = anniversaryOccurrence(item);
    return date && date >= item.local_today
      ? [{ id: item.id, name: item.name, date, zone: item.reference_timezone }] : [];
  }).sort((a, b) => a.date.localeCompare(b.date) || a.name.localeCompare(b.name, "vi"));
}
