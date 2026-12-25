"use client";

import { useCalendarDisplay } from "../display/use-calendar-display";
import { calendarIsVisible } from "../display/use-calendar-display";

import Link from "next/link";
import { useEffect, useMemo, useState } from "react";
import { dateFromKey, dateKey } from "../month-view/calendar-dates";
import {
  dayEventDescription,
  formatDayEventTime,
} from "../day-view/day-view-data";
import type { WeekEvent } from "../week-view/week-dates";
import {
  agendaDates,
  agendaDays,
  agendaRange,
  type AgendaDay,
} from "./agenda-data";
import styles from "./agenda-view.module.css";

function formatRange(from: string, through: string): string {
  const first = dateFromKey(from);
  const last = dateFromKey(through);
  if (!first || !last) return `${from} – ${through}`;
  const format = new Intl.DateTimeFormat("vi-VN", {
    day: "numeric",
    month: "short",
  });
  const year = new Intl.DateTimeFormat("vi-VN", { year: "numeric" });
  return `${format.format(first)} – ${format.format(last)} ${year.format(last)}`;
}

function formatDay(date: Date): string {
  return new Intl.DateTimeFormat("vi-VN", {
    weekday: "long",
    day: "numeric",
    month: "long",
    year: "numeric",
  }).format(date);
}

function EventList({ events, day }: { events: WeekEvent[]; day: AgendaDay }) {
  return (
    <ul className={styles.eventList}>
      {events.map((event) => (
        <li className={styles.event} key={event.occurrence_id ?? event.id}>
          <time>{formatDayEventTime(event, day.key)}</time>
          <Link
            className={styles.eventLink}
            href={`/calendar/events/${event.id}${event.original_start_date ? `?occurrence=${encodeURIComponent(event.original_start_date)}` : ""}`}
          >
            <strong>{event.title}</strong>
          </Link>
          <span>{dayEventDescription(event, day.key)}</span>
        </li>
      ))}
    </ul>
  );
}

function AgendaDate({ day }: { day: AgendaDay }) {
  return (
    <article className={styles.day} aria-labelledby={`agenda-day-${day.key}`}>
      <header className={styles.dayHeader}>
        <h3 id={`agenda-day-${day.key}`}>{formatDay(day.date)}</h3>
      </header>
      <div className={styles.sections}>
        {day.allDayEvents.length > 0 && (
          <section aria-label={`${formatDay(day.date)}, sự kiện cả ngày`}>
            <h4>Cả ngày</h4>
            <EventList events={day.allDayEvents} day={day} />
          </section>
        )}
        {day.timedEvents.length > 0 && (
          <section aria-label={`${formatDay(day.date)}, sự kiện theo giờ`}>
            <h4>Theo giờ</h4>
            <EventList events={day.timedEvents} day={day} />
          </section>
        )}
      </div>
    </article>
  );
}

export default function AgendaView() {
  const { anchorDate, setAnchorDate, currentDate, timezone, hourCycle, calendarPreferences } = useCalendarDisplay();
  const [events, setEvents] = useState<WeekEvent[]>([]);
  const [loadedRequest, setLoadedRequest] = useState("");
  const [retryCount, setRetryCount] = useState(0);
  const [error, setError] = useState("");
  const [rangeDays, setRangeDays] = useState<7 | 14>(14);
  const dates = useMemo(() => agendaDates(anchorDate, rangeDays), [anchorDate, rangeDays]);
  const { from, through } = useMemo(
    () => agendaRange(anchorDate, rangeDays),
    [anchorDate, rangeDays],
  );
  const requestKey = `${from}:${through}:${timezone}:${hourCycle}:${retryCount}`;
  const loading = loadedRequest !== requestKey;
  const days = useMemo(
    () => (loading || error ? [] : agendaDays(events, dates)),
    [dates, error, events, loading],
  );

  useEffect(() => {
    const controller = new AbortController();
    fetch(`/api/calendar/events?from=${from}&through=${through}&displayZone=${encodeURIComponent(timezone)}`, {
      cache: "no-store",
      signal: controller.signal,
    })
      .then(async (response) => {
        if (!response.ok) {
          setEvents([]);
          setError(
            response.status === 401
              ? "Đăng nhập để xem lịch của bạn."
              : response.status === 403
                ? "Bạn không có quyền xem lịch này."
                : "Không thể tải lịch. Hãy thử lại.",
          );
          return null;
        }
        return (await response.json()) as unknown;
      })
      .then((data) => {
        if (data === null) return;
        if (
          !data ||
          typeof data !== "object" ||
          !Array.isArray((data as { events?: unknown }).events)
        ) {
          setEvents([]);
          setError("Phản hồi lịch không hợp lệ. Hãy thử tải lại.");
          return;
        }
        if (!controller.signal.aborted) {
          setEvents((data as { events: WeekEvent[] }).events.filter((event) => calendarIsVisible(event.shared, calendarPreferences)).map((event) => ({ ...event, hourCycle })));
        }
        setError("");
      })
      .catch((cause: unknown) => {
        if (cause instanceof DOMException && cause.name === "AbortError")
          return;
        setEvents([]);
        setError("Không thể tải lịch. Hãy thử lại.");
      })
      .finally(() => {
        if (!controller.signal.aborted) setLoadedRequest(requestKey);
      });
    return () => controller.abort();
  }, [from, through, requestKey, timezone, hourCycle, calendarPreferences]);

  function changeRange(amount: number) {
    setError("");
    setAnchorDate(
      (current) =>
        new Date(
          current.getFullYear(),
          current.getMonth(),
          current.getDate() + amount * rangeDays,
        ),
    );
  }

  function jumpToDate(value: string) {
    const date = dateFromKey(value);
    if (!date) return;
    setError("");
    setAnchorDate(date);
  }

  return (
    <section
      className={styles.view}
      aria-labelledby="agenda-title"
      aria-busy={loading}
    >
      <header className={styles.brand}>
        <p className={styles.eyebrow}>OUR SPACE · M05</p>
        <h1>Lịch của chúng mình</h1>
        <span>Múi giờ hiển thị · {timezone}</span>
        <p className={styles.lede}>
          Chỉ những sự kiện bạn có quyền xem mới xuất hiện trong lịch.
        </p>
      </header>
      <div className={styles.toolbar}>
        <h2 id="agenda-title" aria-live="polite">
          {formatRange(from, through)}
        </h2>
        <div className={styles.actions}>
          <button
            type="button"
            onClick={() => changeRange(-1)}
            aria-label="Khoảng thời gian trước"
          >
            ‹
          </button>
          <button
            type="button"
            onClick={() => changeRange(1)}
            aria-label="Khoảng thời gian sau"
          >
            ›
          </button>
          <button
            type="button"
            onClick={() => {
              setError("");
              setAnchorDate(currentDate());
            }}
          >
            Hôm nay
          </button>
          <label htmlFor="agenda-jump-date">Từ ngày</label>
          <input
            id="agenda-jump-date"
            type="date"
            value={dateKey(anchorDate)}
            onChange={(event) => jumpToDate(event.target.value)}
          />
          <label htmlFor="agenda-length">Hiển thị</label>
          <select
            id="agenda-length"
            value={rangeDays}
            onChange={(event) => {
              setError("");
              setRangeDays(event.target.value === "7" ? 7 : 14);
            }}
          >
            <option value="7">7 ngày</option>
            <option value="14">14 ngày</option>
          </select>
        </div>
        <nav className={styles.viewSwitch} aria-label="Chế độ xem lịch">
          <Link href="/calendar/month">Tháng</Link>
          <Link href="/calendar/week">Tuần</Link>
          <Link href="/calendar/day">Ngày</Link>
          <Link href="/calendar/agenda" aria-current="page">
            Agenda
          </Link>
        </nav>
      </div>
      <p className={styles.eventCount} aria-live="polite">
        {days.reduce(
          (count, day) =>
            count + day.allDayEvents.length + day.timedEvents.length,
          0,
        )}{" "}
        sự kiện có quyền xem
      </p>
      {error && (
        <div className={styles.error} role="alert">
          <p>{error}</p>
          <button
            type="button"
            onClick={() => {
              setError("");
              setRetryCount((count) => count + 1);
            }}
          >
            Thử lại
          </button>
        </div>
      )}
      {loading ? (
        <p className={styles.empty} role="status">
          Đang tải lịch…
        </p>
      ) : error ? null : days.length ? (
        <div className={styles.days} aria-label="Agenda sự kiện">
          {days.map((day) => (
            <AgendaDate key={day.key} day={day} />
          ))}
        </div>
      ) : (
        <p className={styles.empty}>
          Không có sự kiện nào được phép hiển thị trong khoảng thời gian này.
        </p>
      )}
    </section>
  );
}
