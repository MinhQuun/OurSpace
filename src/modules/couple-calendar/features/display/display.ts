// Calendar dates in a display timezone are view models only. The API keeps the
// canonical Event, occurrence identity and absolute instants for edits and exports.
type TimedEvent = {
  is_all_day: boolean;
  start_date: string;
  end_date: string | null;
  start_at: Date | string | null;
  end_at: Date | string | null;
  time_zone: string | null;
};

export function displayDate(value: Date | string, timeZone: string) {
  const parts = new Intl.DateTimeFormat("en-CA", {
    year: "numeric", month: "2-digit", day: "2-digit", timeZone,
  }).formatToParts(new Date(value));
  const fields = Object.fromEntries(parts.map(({ type, value }) => [type, value]));
  return fields.year + "-" + fields.month + "-" + fields.day;
}

export function displayRange<T extends TimedEvent>(
  events: T[], from: string, through: string, zone: string,
) {
  return events.flatMap((event) => {
    if (event.is_all_day || !event.start_at)
      return event.start_date <= through && (event.end_date ?? event.start_date) >= from ? [event] : [];
    const start = displayDate(event.start_at, zone);
    // A timed event ending exactly at midnight does not occupy the next date.
    const last = event.end_at ? displayDate(new Date(+new Date(event.end_at) - 1), zone) : start;
    if (start > through || last < from) return [];
    return [{ ...event, start_date: start, end_date: last, time_zone: zone }];
  });
}

export function displayClock(value: string, timeZone: string | null, hourCycle: "h12" | "h23" = "h23") {
  try {
    return new Intl.DateTimeFormat("vi-VN", {
      hour: "2-digit", minute: "2-digit", hourCycle, timeZone: timeZone ?? undefined,
    }).format(new Date(value));
  } catch {
    return "Giờ địa phương";
  }
}
