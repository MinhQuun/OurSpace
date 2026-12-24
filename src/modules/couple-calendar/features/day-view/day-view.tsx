"use client";

import { useCalendarDisplay } from "../display/use-calendar-display";
import { calendarIsVisible } from "../display/use-calendar-display";

import Link from "next/link";
import { useEffect, useMemo, useState } from "react";
import { dateFromKey, dateKey } from "../month-view/calendar-dates";
import { eventsForWeekDate, type WeekEvent } from "../week-view/week-dates";
import {
  dayEventDescription,
  dayRange,
  formatDayEventTime,
} from "./day-view-data";
import styles from "./day-view.module.css";

function formatDay(date: Date): string {
  return new Intl.DateTimeFormat("vi-VN", {
    weekday: "long",
    day: "numeric",
    month: "long",
    year: "numeric",
  }).format(date);
}

function EventItem({ event, keyDate }: { event: WeekEvent; keyDate: string }) {
  return (
    <li className={styles.event}>
      <time>{formatDayEventTime(event, keyDate)}</time>
      <Link className={styles.eventLink} href={`/calendar/events/${event.id}${event.original_start_date ? `?occurrence=${encodeURIComponent(event.original_start_date)}` : ""}`}>
        <strong>{event.title}</strong>
      </Link>
      <span>{dayEventDescription(event, keyDate)}</span>
    </li>
  );
}

export default function DayView() {
  const { anchorDate, setAnchorDate, currentDate, timezone, hourCycle, calendarPreferences } = useCalendarDisplay();
  const [events, setEvents] = useState<WeekEvent[]>([]);
  const [loadedRequest, setLoadedRequest] = useState("");
  const [retryCount, setRetryCount] = useState(0);
  const [error, setError] = useState("");
  const keyDate = dateKey(anchorDate);
  const { from, through } = dayRange(anchorDate);
  const requestKey = `${from}:${through}:${timezone}:${hourCycle}:${retryCount}`;
  const loading = loadedRequest !== requestKey;
  const dayEvents = useMemo(
    () => (loading || error ? [] : eventsForWeekDate(events, keyDate)),
    [error, events, keyDate, loading],
  );
  const allDayEvents = dayEvents.filter((event) => event.is_all_day);
  const timedEvents = dayEvents.filter((event) => !event.is_all_day);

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

  function changeDay(amount: number) {
    setError("");
    setAnchorDate(
      (current) =>
        new Date(
          current.getFullYear(),
          current.getMonth(),
          current.getDate() + amount,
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
      aria-labelledby="day-view-title"
      aria-busy={loading}
    >
      <header className={styles.brand}>
        <p className={styles.eyebrow}>OUR SPACE · M05</p>
        <h1>Lịch của chúng mình</h1>
        <span>Múi giờ hiển thị · {timezone}</span>
        <p className={styles.lede}>
          Sự kiện chỉ hiện khi tài khoản của bạn có quyền xem.
        </p>
      </header>
      <div className={styles.toolbar}>
        <h2 id="day-view-title" aria-live="polite">
          {formatDay(anchorDate)}
        </h2>
        <div className={styles.actions}>
          <button
            type="button"
            onClick={() => changeDay(-1)}
            aria-label="Ngày trước"
          >
            ‹
          </button>
          <button
            type="button"
            onClick={() => changeDay(1)}
            aria-label="Ngày sau"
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
          <label htmlFor="day-jump-date">Đến ngày</label>
          <input
            id="day-jump-date"
            type="date"
            value={keyDate}
            onChange={(event) => jumpToDate(event.target.value)}
          />
        </div>
        <nav className={styles.viewSwitch} aria-label="Chế độ xem lịch">
          <Link href="/calendar/month">Tháng</Link>
          <Link href="/calendar/week">Tuần</Link>
          <Link href="/calendar/day" aria-current="page">
            Ngày
          </Link>
          <Link href="/calendar/agenda">Agenda</Link>
        </nav>
      </div>
      <p className={styles.eventCount} aria-live="polite">
        {dayEvents.length} sự kiện có quyền xem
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
          Đang tải lịch ngày…
        </p>
      ) : error ? null : (
        <div className={styles.groups}>
          <section aria-label="Sự kiện cả ngày">
            <h3>Cả ngày</h3>
            {allDayEvents.length ? (
              <ul className={styles.eventList}>
                {allDayEvents.map((event) => (
                  <EventItem key={event.occurrence_id ?? event.id} event={event} keyDate={keyDate} />
                ))}
              </ul>
            ) : (
              <p className={styles.empty}>Không có sự kiện cả ngày</p>
            )}
          </section>
          <section aria-label="Sự kiện theo giờ">
            <h3>Theo giờ</h3>
            {timedEvents.length ? (
              <ul className={styles.eventList}>
                {timedEvents.map((event) => (
                  <EventItem key={event.occurrence_id ?? event.id} event={event} keyDate={keyDate} />
                ))}
              </ul>
            ) : (
              <p className={styles.empty}>Không có sự kiện theo giờ</p>
            )}
          </section>
          {!dayEvents.length && (
            <p className={styles.empty}>
              Không có sự kiện nào được phép hiển thị trong ngày này.
            </p>
          )}
        </div>
      )}
    </section>
  );
}
