"use client";

import { calendarIsVisible, useCalendarDisplay } from "../display/use-calendar-display";
import { displayClock } from "../display/display";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useEffect, useMemo, useState } from "react";
import {
  dateFromKey,
  dateKey,
  eventCoversDate,
  monthGridDates,
} from "./calendar-dates";
import EventCreateForm from "./event-create-form";
import AnniversaryPanel from "../anniversary/anniversary-panel";
import styles from "./month-view.module.css";

type CalendarEvent = {
  shared?: boolean;
  id: string;
  title: string;
  category: string;
  status: string;
  is_all_day: boolean;
  start_date: string;
  end_date: string | null;
  time_zone: string | null;
  start_at: string | null;
  start_local: string | null;
  end_at: string | null;
  end_local: string | null;
  occurrence_id?: string;
  original_start_date?: string;
  hourCycle?: "h12" | "h23";
};

const weekdayLabels = ["T2", "T3", "T4", "T5", "T6", "T7", "CN"];

function formatMonth(date: Date) {
  return new Intl.DateTimeFormat("vi-VN", {
    month: "long",
    year: "numeric",
  }).format(date);
}

function formatDayLabel(value: string) {
  const date = dateFromKey(value);
  return date
    ? new Intl.DateTimeFormat("vi-VN", {
        weekday: "long",
        day: "numeric",
        month: "long",
        year: "numeric",
      }).format(date)
    : value;
}

function eventTime(event: CalendarEvent): string {
  if (event.is_all_day) return "Cả ngày";
  if (!event.start_at) return "Giờ chưa xác định";
  return displayClock(event.start_at, event.time_zone, event.hourCycle);
}

export default function MonthView() {
  const { today, timezone, hourCycle, currentDate, calendarPreferences, calendarPreferencesLoaded } = useCalendarDisplay();
  const pathname = usePathname();
  const router = useRouter();
  useEffect(() => {
    if (calendarPreferencesLoaded && pathname === "/calendar" && calendarPreferences.default_view !== "month")
      router.replace("/calendar/" + calendarPreferences.default_view);
  }, [calendarPreferencesLoaded, calendarPreferences.default_view, pathname, router]);
  const [chosenMonth, setMonth] = useState<Date | null>(null);
  const month = useMemo(() => chosenMonth ?? new Date(today.getFullYear(), today.getMonth(), 1), [chosenMonth, today]);
  const [chosenDate, setSelectedDate] = useState<string | null>(null);
  const selectedDate = chosenDate ?? dateKey(today);
  const [events, setEvents] = useState<CalendarEvent[]>([]);
  const [loadedRequest, setLoadedRequest] = useState("");
  const [retryCount, setRetryCount] = useState(0);
  const [error, setError] = useState("");
  const [createOpen, setCreateOpen] = useState(false);

  const dates = useMemo(
    () => monthGridDates(month.getFullYear(), month.getMonth(), calendarPreferences.week_start),
    [month, calendarPreferences.week_start],
  );
  const visibleWeekdayLabels = calendarPreferences.week_start === "sunday"
    ? ["CN", "T2", "T3", "T4", "T5", "T6", "T7"]
    : weekdayLabels;
  const from = dateKey(dates[0]);
  const through = dateKey(dates[dates.length - 1]);
  const requestKey = `${from}:${through}:${timezone}:${hourCycle}:${retryCount}`;
  const loading = loadedRequest !== requestKey;

  useEffect(() => {
    const controller = new AbortController();
    fetch(`/api/calendar/events?from=${from}&through=${through}&displayZone=${encodeURIComponent(timezone)}`, {
      cache: "no-store",
      signal: controller.signal,
    })
      .then(async (response) => {
        if (!response.ok) {
          const message =
            response.status === 401
              ? "Đăng nhập để xem lịch của bạn."
              : response.status === 403
                ? "Bạn không có quyền xem lịch này."
                : "Không thể tải lịch. Hãy thử lại.";
          setEvents([]);
          setError(message);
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
          setEvents((data as { events: CalendarEvent[] }).events.map((event) => ({ ...event, hourCycle })));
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
  }, [from, through, requestKey, timezone, hourCycle]);

  const selectedEvents = useMemo(
    () =>
      loading
        ? []
        : events.filter((event) => calendarIsVisible(event.shared, calendarPreferences) && eventCoversDate(event, selectedDate)),
    [events, loading, selectedDate, calendarPreferences],
  );

  function changeMonth(amount: number) {
    const nextMonth = new Date(
      month.getFullYear(),
      month.getMonth() + amount,
      1,
    );
    setError("");
    setMonth(nextMonth);
    setSelectedDate(
      dateKey(new Date(nextMonth.getFullYear(), nextMonth.getMonth(), 1)),
    );
  }

  function goToDate(value: string) {
    const date = dateFromKey(value);
    if (!date) return;
    if (
      date.getMonth() !== month.getMonth() ||
      date.getFullYear() !== month.getFullYear()
    ) {
      setError("");
    }
    setMonth(new Date(date.getFullYear(), date.getMonth(), 1));
    setSelectedDate(value);
  }

  function selectDate(value: string) {
    const date = dateFromKey(value);
    if (!date) return;
    if (
      date.getMonth() !== month.getMonth() ||
      date.getFullYear() !== month.getFullYear()
    ) {
      setError("");
      setMonth(new Date(date.getFullYear(), date.getMonth(), 1));
    }
    setSelectedDate(value);
  }

  return (
    <div className={styles.shell}>
      <header className={styles.hero}>
        <p className={styles.eyebrow}>OUR SPACE · M05</p>
        <div className={styles.heroRow}>
          <div>
            <h1 id="calendar-title">Lịch của chúng mình</h1>
            <span>Múi giờ hiển thị · {timezone}</span>
            <p className={styles.lede}>
              Lịch chỉ hiển thị sự kiện tài khoản của bạn có quyền xem.
            </p>
          </div>
          <span className={styles.privacy}>
            <span aria-hidden="true">🔒</span> Riêng tư theo quyền
          </span>
        </div>
        <nav className={styles.navLinks} aria-label="Điều hướng Our Space">
          <Link href="/">Trang chủ</Link>
          <Link href="/calendar/settings">Cài đặt lịch</Link>
          <Link href="/calendar/upcoming">Sắp tới</Link>
          <Link href="/calendar/search">Tìm kiếm và xuất lịch</Link>
          <Link href="/diary">Nhật ký</Link>
          <Link href="/photobooks">Photobook</Link>
        </nav>
      </header>

      <section
        className={styles.calendar}
        aria-labelledby="calendar-title"
        aria-busy={loading}
      >
        <nav className={styles.viewSwitch} aria-label="Chế độ xem lịch">
          <Link href="/calendar/month" aria-current="page">
            Tháng
          </Link>
          <Link href="/calendar/week">Tuần</Link>
          <Link href="/calendar/day">Ngày</Link>
          <Link href="/calendar/agenda">Agenda</Link>
        </nav>
        <div className={styles.toolbar}>
          <div className={styles.monthTitle}>
            <h2 aria-live="polite">{formatMonth(month)}</h2>
            <div className={styles.monthActions}>
              <button
                type="button"
                onClick={() => changeMonth(-1)}
                aria-label="Tháng trước"
              >
                ‹
              </button>
              <button
                type="button"
                onClick={() => changeMonth(1)}
                aria-label="Tháng sau"
              >
                ›
              </button>
              <button
                type="button"
                onClick={() => goToDate(dateKey(currentDate()))}
              >
                Hôm nay
              </button>
            </div>
          </div>
          <label className={styles.jump} htmlFor="calendar-jump-date">
            Đến ngày
            <input
              id="calendar-jump-date"
              type="date"
              value={selectedDate}
              onChange={(event) => goToDate(event.target.value)}
            />
          </label>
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

        <div className={styles.grid} role="grid" aria-label="Lịch theo tháng">
          {visibleWeekdayLabels.map((label) => (
            <div className={styles.weekday} role="columnheader" key={label}>
              {label}
            </div>
          ))}
          {dates.map((date) => {
            const key = dateKey(date);
            const dayEvents =
              loading || error
                ? []
                : events.filter((event) => calendarIsVisible(event.shared, calendarPreferences) && eventCoversDate(event, key));
            const inMonth = date.getMonth() === month.getMonth();
            const isToday = key === dateKey(today);
            const isSelected = key === selectedDate;
            return (
              <button
                className={[
                  styles.day,
                  inMonth ? "" : styles.outsideMonth,
                  isToday ? styles.today : "",
                  isSelected ? styles.selected : "",
                ]
                  .filter(Boolean)
                  .join(" ")}
                type="button"
                role="gridcell"
                aria-selected={isSelected}
                aria-label={`${formatDayLabel(key)}${dayEvents.length ? `, ${dayEvents.length} sự kiện có quyền xem` : ", không có sự kiện hiển thị"}`}
                key={key}
                onClick={() => selectDate(key)}
              >
                <span className={styles.dayNumber}>{date.getDate()}</span>
                {dayEvents.length > 0 && (
                  <span className={styles.eventCount}>{dayEvents.length}</span>
                )}
                <span className={styles.eventLabels}>
                  {dayEvents.slice(0, 2).map((event) => (
                    <span
                      className={styles.eventLabel}
                      key={event.occurrence_id ?? event.id}
                      title={event.title}
                    >
                      {event.title}
                    </span>
                  ))}
                  {dayEvents.length > 2 && (
                    <span className={styles.moreEvents}>
                      + {dayEvents.length - 2} nữa
                    </span>
                  )}
                </span>
              </button>
            );
          })}
        </div>
        <section
          className={styles.dayAgenda}
          aria-labelledby="selected-date-title"
          aria-live="polite"
        >
          <div className={styles.agendaHeading}>
            <div>
              <p className={styles.kicker}>NGÀY ĐANG CHỌN</p>
              <h3 id="selected-date-title">{formatDayLabel(selectedDate)}</h3>
            </div>
            <div className={styles.agendaActions}>
              <span>
                {error ? "" : `${selectedEvents.length} sự kiện có quyền xem`}
              </span>
              <button
                className={styles.createButton}
                type="button"
                aria-expanded={createOpen}
                aria-controls="calendar-create-event-form"
                disabled={
                  error.startsWith("Đăng nhập") ||
                  error.startsWith("Bạn không có quyền")
                }
                onClick={() => setCreateOpen((open) => !open)}
              >
                {createOpen ? "Đóng biểu mẫu" : "Tạo sự kiện ngày này"}
              </button>
            </div>
          </div>
          {loading ? (
            <p className={styles.empty} role="status">
              Đang tải lịch…
            </p>
          ) : error ? null : selectedEvents.length === 0 ? (
            <p className={styles.empty}>
              Không có sự kiện nào được phép hiển thị trong ngày này.
            </p>
          ) : (
            <ul className={styles.eventList}>
              {selectedEvents.map((event) => (
                <li key={event.occurrence_id ?? event.id}>
                  <time>{eventTime(event)}</time>
                  <div>
                    <Link
                      className={styles.eventLink}
                      href={`/calendar/events/${event.id}${event.original_start_date ? `?occurrence=${encodeURIComponent(event.original_start_date)}` : ""}`}
                    >
                      <strong>{event.title}</strong>
                    </Link>
                    <span>
                      {event.status === "cancelled" ? "Đã hủy" : event.category}
                    </span>
                  </div>
                </li>
              ))}
            </ul>
          )}
        </section>
        {createOpen && (
          <div id="calendar-create-event-form">
            <EventCreateForm
              defaultDate={selectedDate}
              onCancel={() => setCreateOpen(false)}
              onCreated={() => {
                setCreateOpen(false);
                setError("");
                setRetryCount((count) => count + 1);
              }}
            />
          </div>
        )}
      </section>
      <AnniversaryPanel showCounter={calendarPreferences.show_counter} />
    </div>
  );
}
