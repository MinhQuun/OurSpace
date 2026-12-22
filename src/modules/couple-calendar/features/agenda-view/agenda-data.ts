import { dateKey } from "../month-view/calendar-dates";
import { eventsForWeekDate, type WeekEvent } from "../week-view/week-dates";

export type AgendaDay = {
  key: string;
  date: Date;
  allDayEvents: WeekEvent[];
  timedEvents: WeekEvent[];
};

export function agendaDates(startDate: Date, length = 14): Date[] {
  return Array.from(
    { length },
    (_, index) =>
      new Date(
        startDate.getFullYear(),
        startDate.getMonth(),
        startDate.getDate() + index,
      ),
  );
}

export function agendaRange(startDate: Date, length = 14): {
  from: string;
  through: string;
} {
  const dates = agendaDates(startDate, length);
  return { from: dateKey(dates[0]), through: dateKey(dates[dates.length - 1]) };
}

export function agendaDays(events: WeekEvent[], dates: Date[]): AgendaDay[] {
  return dates.flatMap((date) => {
    const key = dateKey(date);
    const dayEvents = eventsForWeekDate(events, key);
    if (!dayEvents.length) return [];
    return [
      {
        key,
        date,
        allDayEvents: dayEvents.filter((event) => event.is_all_day),
        timedEvents: dayEvents.filter((event) => !event.is_all_day),
      },
    ];
  });
}
