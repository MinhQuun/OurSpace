export type CalendarRangeEvent = {
  start_date: string;
  end_date: string | null;
  end_local: string | null;
  end_at: string | Date | null;
  time_zone: string | null;
};

export function dateKey(date: Date): string {
  const year = date.getFullYear().toString().padStart(4, "0");
  const month = (date.getMonth() + 1).toString().padStart(2, "0");
  const day = date.getDate().toString().padStart(2, "0");
  return `${year}-${month}-${day}`;
}

export function dateFromKey(value: string): Date | null {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return null;
  const [year, month, day] = value.split("-").map(Number);
  const date = new Date(year, month - 1, day);
  return date.getFullYear() === year &&
    date.getMonth() === month - 1 &&
    date.getDate() === day
    ? date
    : null;
}

export function monthGridDates(year: number, month: number, weekStart: "monday" | "sunday" = "monday"): Date[] {
  const first = new Date(year, month, 1);
  const offset = weekStart === "monday" ? (first.getDay() + 6) % 7 : first.getDay();
  const gridStart = new Date(year, month, 1 - offset);
  return Array.from(
    { length: 42 },
    (_, index) =>
      new Date(
        gridStart.getFullYear(),
        gridStart.getMonth(),
        gridStart.getDate() + index,
      ),
  );
}

export function eventEndDateKey(event: CalendarRangeEvent): string {
  if (event.end_date) return event.end_date;
  if (!event.end_local) return event.start_date;
  return event.end_local.slice(0, 10);
}

export function eventCoversDate(
  event: CalendarRangeEvent,
  key: string,
): boolean {
  return event.start_date <= key && eventEndDateKey(event) >= key;
}
