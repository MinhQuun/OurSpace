"use client";

import { useEffect, useMemo, useState, type SetStateAction } from "react";
import { usePreferences } from "@/modules/account-platform/features/preference-runtime";
import { dateFromKey } from "../month-view/calendar-dates";
import { displayDate } from "./display";

export type CalendarPreferences = {
  week_start: "monday" | "sunday";
  default_view: "month" | "week" | "day" | "agenda";
  show_personal: boolean;
  show_shared: boolean;
  show_counter: boolean;
  default_reminder_offsets: number[];
  version: number;
};

export const defaultCalendarPreferences: CalendarPreferences = {
  week_start: "monday",
  default_view: "month",
  show_personal: true,
  show_shared: true,
  show_counter: true,
  default_reminder_offsets: [],
  version: 0,
};

export function calendarIsVisible(shared: boolean | null | undefined, preferences: CalendarPreferences) {
  return shared ? preferences.show_shared : preferences.show_personal;
}

export function useCalendarDisplay() {
  const { preferences: { timezone, hour_cycle: hourCycle } } = usePreferences();
  const [calendarPreferences, setCalendarPreferences] = useState(defaultCalendarPreferences);
  const [calendarPreferencesLoaded, setCalendarPreferencesLoaded] = useState(false);
  useEffect(() => {
    const controller = new AbortController();
    fetch("/api/calendar/preferences", { cache: "no-store", signal: controller.signal })
      .then(async (response) => response.ok ? response.json() : null)
      .then((value) => {
        if (!controller.signal.aborted) setCalendarPreferencesLoaded(true);
        if (!controller.signal.aborted && value &&
          ["monday","sunday"].includes(value.week_start) &&
          ["month","week","day","agenda"].includes(value.default_view))
          setCalendarPreferences({ ...defaultCalendarPreferences, ...value });
      })
      .catch(() => undefined);
    const reload = () => {
      controller.abort();
      const next = new AbortController();
      fetch("/api/calendar/preferences", { cache: "no-store", signal: next.signal })
        .then(async (response) => response.ok ? response.json() : null)
        .then((value) => { if (value) setCalendarPreferences({ ...defaultCalendarPreferences, ...value }); })
        .catch(() => undefined);
    };
    window.addEventListener("ourspace:calendar-preferences-changed", reload);
    return () => { controller.abort(); window.removeEventListener("ourspace:calendar-preferences-changed", reload); };
  }, []);
  const [chosen, setChosen] = useState<Date | null>(null);
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    const refresh = () => setNow(new Date());
    const timer = window.setInterval(refresh, 30_000);
    window.addEventListener("focus", refresh);
    return () => {
      window.clearInterval(timer);
      window.removeEventListener("focus", refresh);
    };
  }, []);
  const key = displayDate(now, timezone);
  const today = useMemo(() => dateFromKey(key)!, [key]);
  function currentDate() {
    const instant = new Date();
    setNow(instant);
    return dateFromKey(displayDate(instant, timezone))!;
  }
  const anchorDate = chosen ?? today;
  function setAnchorDate(next: SetStateAction<Date>) {
    setChosen((date) => typeof next === "function" ? next(date ?? today) : next);
  }
  return { timezone, hourCycle, anchorDate, setAnchorDate, today, currentDate, calendarPreferences, calendarPreferencesLoaded };
}
