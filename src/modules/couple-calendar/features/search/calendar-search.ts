import type {
  Anniversary, CalendarEvent, CalendarEventAttendee, CalendarEventSourceLink,
} from "../../service.server";
import type { RecurrenceRule, RuleSegment } from "../recurrence/recurrence";
import { anniversaryOccurrence } from "../anniversary/anniversary-date";

export const choices = {
  calendar: { mine: "Lịch cá nhân", shared: "Lịch chung" },
  kind: { event: "Sự kiện", anniversary: "Ngày kỷ niệm" },
  category: {
    couple_date: "Hẹn hò", anniversary: "Kỷ niệm", birthday: "Sinh nhật",
    trip: "Chuyến đi", personal: "Cá nhân", appointment: "Cuộc hẹn", custom: "Khác",
  },
  status: {
    tentative: "Dự kiến", confirmed: "Đã xác nhận", completed: "Đã hoàn thành", cancelled: "Đã hủy",
  },
  creator: { self: "Tôi", partner: "Người kia" },
  participant: { self: "Tôi", partner: "Người kia" },
  recurrence: { yes: "Có lặp", no: "Không lặp" },
  reminder: { yes: "Có nhắc", no: "Không nhắc" },
  module: { M03: "Kế hoạch hẹn hò", M04: "Hoạt động chuyến đi" },
};

export type Filters = { from: string; through: string; query?: string; location?: string } &
  Partial<Record<keyof typeof choices, string>>;

export function validFilters(input: Record<string, unknown>): input is Filters {
  return Object.entries(input).every(([key, value]) => {
    if (typeof value !== "string") return false;
    if (key === "from" || key === "through") return true;
    if (key === "location") return value.length <= 300;
    if (key === "query") return value.length <= 200;
    return Object.hasOwn(choices, key) &&
      Object.hasOwn(choices[key as keyof typeof choices], value);
  }) && typeof input.from === "string" && typeof input.through === "string";
}

export type SearchContext = {
  id: string;
  is_owner: boolean;
  shared: boolean;
  attendees: CalendarEventAttendee[];
  links: CalendarEventSourceLink[];
  reminder_dates: string[];
  recurrence_rule: RecurrenceRule | null;
  series_start: string | null;
  rule_segments?: RuleSegment[];
  exceptions: Record<string, { startDate: string; cancelled: boolean }>;
};

function normalized(text: string) {
  return text.normalize("NFC").toLocaleLowerCase("vi").trim();
}

export function searchCalendar(
  filters: Filters,
  events: CalendarEvent[],
  anniversaries: Anniversary[],
  context: SearchContext[],
) {
  const metadata = new Map(context.map((item) => [item.id, item]));
  const location = normalized(filters.location ?? "");
  const query = normalized(filters.query ?? "");
  const matches = (key: keyof typeof choices, value: string) =>
    !filters[key] || filters[key] === value;
  function visible(id: string, title: string, recurring: boolean) {
    const item = metadata.get(id);
    return item && matches("calendar", item.shared ? "shared" : "mine") &&
      matches("creator", item.is_owner ? "self" : "partner") &&
      matches("recurrence", recurring ? "yes" : "no") &&
      normalized(title).includes(query) ? item : null;
  }

  const eventResults = events.flatMap((event) => {
    const item = visible(event.id, event.title, !!event.series_id);
    if (!item || !normalized(event.location ?? "").includes(location) || !matches("kind", "event") || !matches("category", event.category) ||
        !matches("status", event.status)) return [];
    const day = event.original_start_date ?? event.start_date;
    const links = item.links.filter((link) =>
      link.scope !== "occurrence" || link.occurrence_key === day);
    const hasReminder = item.reminder_dates.includes(day);
    if (!matches("reminder", hasReminder ? "yes" : "no") ||
        (filters.module && !links.some((link) => link.source_module === filters.module)) ||
        (filters.participant && !item.attendees.some((person) =>
          matches("participant", person.is_self ? "self" : "partner")))) return [];
    // Whitelist fields: range queries can also carry internal series data.
    return [{
      id: event.id, title: event.title, description: event.description, status: event.status,
      location: event.location ?? null, category: event.category, version: event.version, is_all_day: event.is_all_day,
      start_date: event.start_date, end_date: event.end_date, time_zone: event.time_zone,
      start_local: event.start_local, end_local: event.end_local,
      start_at: event.start_at, end_at: event.end_at,
      start_offset_minutes: event.start_offset_minutes, end_offset_minutes: event.end_offset_minutes,
      original_start_date: event.original_start_date, occurrence_id: event.occurrence_id,
      calendar: item.shared ? "shared" : "mine", has_reminder: hasReminder,
      attendees: item.attendees.map(({ display_name, response, is_self, is_owner }) =>
        ({ display_name, response, is_self, is_owner })),
      links,
    }];
  }).sort((a,b) => a.start_date.localeCompare(b.start_date) ||
    Number(b.is_all_day) - Number(a.is_all_day) ||
    (a.start_at?.valueOf() ?? 0) - (b.start_at?.valueOf() ?? 0) ||
    a.id.localeCompare(b.id));

  const series = [...new Set(eventResults.filter((e) => e.occurrence_id).map((e) => e.id))]
    .map((id) => {
      const item = metadata.get(id)!;
      return { id, start_date: item.series_start, rule: item.recurrence_rule, exceptions: item.exceptions,
        ...(item.rule_segments?.length && { segments: item.rule_segments }) };
    });
  const dates = anniversaries.flatMap((item) => {
    const info = visible(item.id, item.name, item.yearly);
    if (location || !info || !matches("kind", "anniversary") || !matches("category", "anniversary") ||
        filters.module || filters.status || filters.participant || !matches("reminder", item.reminder_days?.length ? "yes" : "no")) return [];
    const occurrences = new Set<string>();
    for (let year = Number(filters.from.slice(0,4)); year <= Number(filters.through.slice(0,4)); year++) {
      const day = anniversaryOccurrence({ ...item, local_today: String(year).padStart(4,"0") + "-01-01" });
      if (day && day >= filters.from && day <= filters.through) occurrences.add(day);
    }
    if (!occurrences.size) return [];
    return [{
      id: item.id, name: item.name, anniversary_type: item.anniversary_type,
      original_date: item.original_date, reference_timezone: item.reference_timezone,
      feb_29_policy: item.feb_29_policy, yearly: item.yearly, counter_mode: item.counter_mode,
      calendar: info.shared ? "shared" : "mine", occurrences: [...occurrences],
    }];
  });
  return { format: "ourspace.calendar.v1", from: filters.from, through: filters.through,
    events: eventResults, series, anniversaries: dates };
}

export type CalendarResults = ReturnType<typeof searchCalendar>;
