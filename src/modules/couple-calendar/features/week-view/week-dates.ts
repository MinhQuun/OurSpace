import {
  dateKey,
  eventCoversDate,
  eventEndDateKey,
  type CalendarRangeEvent,
} from "../month-view/calendar-dates";

export type WeekEvent = CalendarRangeEvent & {
  id: string;
  title: string;
  category: string;
  status: string;
  is_all_day: boolean;
  start_local: string | null;
  start_at: string | null;
  end_at: string | null;
  time_zone: string | null;
  occurrence_id?: string;
  original_start_date?: string;
};

export function weekDates(date: Date): Date[] {
  const mondayOffset = (date.getDay() + 6) % 7;
  const monday = new Date(
    date.getFullYear(),
    date.getMonth(),
    date.getDate() - mondayOffset,
  );
  return Array.from(
    { length: 7 },
    (_, index) =>
      new Date(
        monday.getFullYear(),
        monday.getMonth(),
        monday.getDate() + index,
      ),
  );
}

export function weekRange(date: Date): { from: string; through: string } {
  const dates = weekDates(date);
  return { from: dateKey(dates[0]), through: dateKey(dates[dates.length - 1]) };
}

export function eventsForWeekDate(
  events: WeekEvent[],
  key: string,
): WeekEvent[] {
  return events
    .filter((event) => eventCoversDate(event, key))
    .sort((left, right) => {
      if (left.is_all_day !== right.is_all_day) return left.is_all_day ? -1 : 1;
      const leftTime = left.start_at ?? left.start_local ?? "";
      const rightTime = right.start_at ?? right.start_local ?? "";
      return (
        leftTime.localeCompare(rightTime) ||
        left.title.localeCompare(right.title)
      );
    });
}

export function eventContinuesFromPreviousDay(
  event: WeekEvent,
  key: string,
): boolean {
  return event.start_date < key && eventEndDateKey(event) >= key;
}

export function eventContinuesNextDay(event: WeekEvent, key: string): boolean {
  return event.start_date <= key && eventEndDateKey(event) > key;
}
