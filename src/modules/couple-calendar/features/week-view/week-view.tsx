"use client";

import { useCalendarDisplay } from "../display/use-calendar-display";
import { calendarIsVisible } from "../display/use-calendar-display";
import { displayClock } from "../display/display";

import Link from "next/link";
import { useEffect, useMemo, useState } from "react";
import {
  dateFromKey,
  dateKey,
  eventEndDateKey,
} from "../month-view/calendar-dates";
import {
  eventContinuesFromPreviousDay,
  eventContinuesNextDay,
  eventsForWeekDate,
  weekDates,
  weekRange,
  type WeekEvent,
} from "./week-dates";
import styles from "./week-view.module.css";

function formatWeekRange(from: string, through: string) {
  const start = dateFromKey(from);
  const end = dateFromKey(through);
  if (!start || !end) return `${from} – ${through}`;
  const monthYear = new Intl.DateTimeFormat("vi-VN", {
    month: "long",
    year: "numeric",
  });
  const dayMonth = new Intl.DateTimeFormat("vi-VN", {
    day: "numeric",
    month: "short",
  });
  return start.getMonth() === end.getMonth() &&
    start.getFullYear() === end.getFullYear()
    ? `${dayMonth.format(start)} – ${new Intl.DateTimeFormat("vi-VN", { day: "numeric" }).format(end)} ${monthYear.format(end)}`
    : `${dayMonth.format(start)} ${start.getFullYear()} – ${dayMonth.format(end)} ${end.getFullYear()}`;
}

function formatEventTime(event: WeekEvent, date: Date): string {
  if (event.is_all_day) return "Cả ngày";
  const key = dateKey(date);
  if (eventContinuesFromPreviousDay(event, key)) {
    if (eventEndDateKey(event) === key && event.end_at) {
      return `Tiếp diễn · đến ${displayClock(event.end_at, event.time_zone, event.hourCycle)}`;
    }
    return eventContinuesNextDay(event, key)
      ? "Tiếp diễn cả ngày"
      : "Tiếp diễn đến cuối ngày";
  }
  if (!event.start_at) return "Giờ chưa xác định";
  const start = displayClock(event.start_at, event.time_zone, event.hourCycle);
  if (!event.end_at) return start;
  return `${start}–${displayClock(event.end_at, event.time_zone, event.hourCycle)}`;
}

function DayColumn({
  date,
  events,
  today,
}: {
  date: Date;
  events: WeekEvent[];
  today: string;
}) {
  const key = dateKey(date);
  const dayEvents = eventsForWeekDate(events, key);
  const allDayEvents = dayEvents.filter((event) => event.is_all_day);
  const timedEvents = dayEvents.filter((event) => !event.is_all_day);
  const weekday = new Intl.DateTimeFormat("vi-VN", { weekday: "long" }).format(
    date,
  );

  return (
    <article
      className={`${styles.day} ${today === key ? styles.today : ""}`}
      aria-labelledby={`week-day-${key}`}
    >
      <header className={styles.dayHeader}>
        <h2 id={`week-day-${key}`}>{weekday}</h2>
        <time dateTime={key}>
          {new Intl.DateTimeFormat("vi-VN", {
            day: "numeric",
            month: "short",
          }).format(date)}
        </time>
      </header>
      <section aria-label={`${weekday}, sự kiện cả ngày`}>
        <p className={styles.sectionTitle}>Cả ngày</p>
        {allDayEvents.length ? (
          <ul className={styles.eventList}>
            {allDayEvents.map((event) => (
              <EventCard key={event.occurrence_id ?? event.id} event={event} date={date} />
            ))}
          </ul>
        ) : (
          <p className={styles.empty}>—</p>
        )}
      </section>
      <section aria-label={`${weekday}, sự kiện có giờ`}>
        <p className={styles.sectionTitle}>Theo giờ</p>
        {timedEvents.length ? (
          <ul className={styles.eventList}>
            {timedEvents.map((event) => (
              <EventCard key={event.occurrence_id ?? event.id} event={event} date={date} />
            ))}
          </ul>
        ) : (
          <p className={styles.empty}>Không có sự kiện</p>
        )}
      </section>
    </article>
  );
}

function EventCard({ event, date }: { event: WeekEvent; date: Date }) {
  const continues =
    eventContinuesFromPreviousDay(event, dateKey(date)) ||
    eventContinuesNextDay(event, dateKey(date));
  return (
    <li className={styles.event}>
      <time>{formatEventTime(event, date)}</time>
      <Link className={styles.eventLink} href={`/calendar/events/${event.id}${event.original_start_date ? `?occurrence=${encodeURIComponent(event.original_start_date)}` : ""}`}>
        <strong>{event.title}</strong>
      </Link>
      <span>
        {continues
          ? "Sự kiện kéo dài qua ngày"
          : event.status === "cancelled"
            ? "Đã hủy"
            : event.category}
      </span>
    </li>
  );
}

export default function WeekView() {
  const { anchorDate, setAnchorDate, today: accountToday, currentDate, timezone, hourCycle, calendarPreferences } = useCalendarDisplay();
  const [events, setEvents] = useState<WeekEvent[]>([]);
  const [loadedRequest, setLoadedRequest] = useState("");
  const [retryCount, setRetryCount] = useState(0);
  const [error, setError] = useState("");
  const dates = useMemo(() => weekDates(anchorDate, calendarPreferences.week_start), [anchorDate, calendarPreferences.week_start]);
  const { from, through } = useMemo(() => weekRange(anchorDate, calendarPreferences.week_start), [anchorDate, calendarPreferences.week_start]);
  const requestKey = `${from}:${through}:${timezone}:${hourCycle}:${retryCount}`;
  const loading = loadedRequest !== requestKey;
  const today = dateKey(accountToday);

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
                : "Không thể tải lịch tuần. Hãy thử lại.",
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
        setError("Không thể tải lịch tuần. Hãy thử lại.");
      })
      .finally(() => {
        if (!controller.signal.aborted) setLoadedRequest(requestKey);
      });
    return () => controller.abort();
  }, [from, through, requestKey, timezone, hourCycle, calendarPreferences]);

  function changeWeek(amount: number) {
    setError("");
    setAnchorDate(
      (current) =>
        new Date(
          current.getFullYear(),
          current.getMonth(),
          current.getDate() + amount * 7,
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
      aria-labelledby="week-title"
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
      <div className={styles.topbar}>
        <h2 id="week-title" aria-live="polite">
          {formatWeekRange(from, through)}
        </h2>
        <div className={styles.actions}>
          <button
            type="button"
            onClick={() => changeWeek(-1)}
            aria-label="Tuần trước"
          >
            ‹
          </button>
          <button
            type="button"
            onClick={() => changeWeek(1)}
            aria-label="Tuần sau"
          >
            ›
          </button>
          <button type="button" onClick={() => setAnchorDate(currentDate())}>
            Hôm nay
          </button>
          <label htmlFor="week-jump-date">Đến ngày</label>
          <input
            id="week-jump-date"
            type="date"
            value={dateKey(anchorDate)}
            onChange={(event) => jumpToDate(event.target.value)}
          />
        </div>
        <nav className={styles.viewSwitch} aria-label="Chế độ xem lịch">
          <Link href="/calendar/month">Tháng</Link>
          <Link href="/calendar/week" aria-current="page">
            Tuần
          </Link>
          <Link href="/calendar/day">Ngày</Link>
          <Link href="/calendar/agenda">Agenda</Link>
        </nav>
      </div>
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
          Đang tải lịch tuần…
        </p>
      ) : error ? null : (
        <div className={styles.days} aria-label="Lịch theo tuần">
          {dates.map((date) => (
            <DayColumn
              key={dateKey(date)}
              date={date}
              events={events}
              today={today}
            />
          ))}
        </div>
      )}
      <p className={styles.empty}>
        Mỗi sự kiện chỉ xuất hiện ở những ngày mà thời gian của nó chiếm; sự
        kiện chồng giờ vẫn được liệt kê riêng.
      </p>
    </section>
  );
}
