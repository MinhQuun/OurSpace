"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import type { CoupleCalendarService } from "../../service.server";
import { usePreferences } from "@/modules/account-platform/features/preference-runtime";
import { displayClock } from "../display/display";
import styles from "./upcoming.module.css";

type Schedule = Awaited<ReturnType<CoupleCalendarService["upcoming"]>>;
const sections = ["Sự kiện", "Lời mời chưa trả lời", "Kỷ niệm", "Lời nhắc của tôi"] as const;

function eventLink(event: { id: string; original?: string }) {
  return "/calendar/events/" + event.id + (event.original ? "?occurrence=" + event.original : "");
}

export default function UpcomingView() {
  const { preferences, formatDateTime } = usePreferences();
  const [section, setSection] = useState<typeof sections[number]>("Sự kiện");
  const [data, setData] = useState<Schedule | null>(null);
  const [error, setError] = useState("");
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    let request: AbortController | undefined;
    async function refresh() {
      request?.abort();
      const current = new AbortController();
      request = current;
      setData(null);
      setError("");
      try {
        const result = await fetch("/api/calendar/upcoming", { cache: "no-store", signal: current.signal });
        if (!result.ok) throw new Error();
        const schedule: Schedule = await result.json();
        if (!current.signal.aborted) setData(schedule);
      } catch {
        if (!current.signal.aborted) setError("Chưa tải được lịch. Kiểm tra kết nối và thử lại.");
      }
    }
    void refresh();
    window.addEventListener("focus", refresh);
    return () => {
      request?.abort();
      window.removeEventListener("focus", refresh);
    };
  }, [attempt, preferences.timezone]);

  const events = data?.events.filter((event) => section === "Sự kiện" || event.pending) ?? [];
  return (
    <main className={styles.page}>
      <Link href="/calendar">← Lịch của chúng mình</Link>
      <header>
        <h1>Sắp tới</h1>
        <p>Sự kiện trong 30 ngày tới · {data?.timezone ?? preferences.timezone}</p>
      </header>
      <nav aria-label="Nhóm lịch sắp tới">
        {sections.map((name) => (
          <button key={name} aria-pressed={section === name} onClick={() => setSection(name)}>{name}</button>
        ))}
      </nav>
      {error ? <div role="alert">{error} <button onClick={() => setAttempt((n) => n + 1)}>Thử lại</button></div>
        : !data ? <p role="status">Đang tải lịch…</p>
        : section === "Kỷ niệm" ? (
          <section>
            <h2>Ngày kỷ niệm tiếp theo</h2>
            {!data.anniversaries.length && <p>Chưa có ngày kỷ niệm sắp tới.</p>}
            {data.anniversaries.map((item) => (
              <article key={item.id}>
                <Link href={"/calendar#anniversary-title"}>{item.name}</Link>
                <span>{item.date} · {item.zone}</span>
              </article>
            ))}
          </section>
        ) : section === "Lời nhắc của tôi" ? (
          <section>
            <h2>Lời nhắc cho các sự kiện trong 30 ngày tới</h2>
            {!data.reminders.length && <p>Chưa có lời nhắc sắp tới.</p>}
            {data.reminders.map((item) => (
              <article key={item.id + item.occurrence + item.due}>
                <Link href={eventLink(item)}>{item.title}</Link>
                <time dateTime={item.due}>{formatDateTime(item.due)}</time>
              </article>
            ))}
          </section>
        ) : (
          <>
            {!events.length && <p>{section === "Sự kiện" ? "Chưa có sự kiện sắp tới." : "Không có lời mời cần trả lời."}</p>}
            {[...new Set(events.map((item) => item.group))].map((group) => (
              <section key={group}>
                <h2>{group}</h2>
                {events.filter((item) => item.group === group).map((item) => (
                  <article key={item.id + item.occurrence}>
                    <Link href={eventLink(item)}>{item.title}</Link>
                    <span>
                      {item.ongoing && "Đang diễn ra · "}
                      {item.startDate} · {item.start ? displayClock(item.start, data.timezone, preferences.hour_cycle) : "Cả ngày"}
                    </span>
                    {item.status === "tentative" && <span>Dự kiến</span>}
                  </article>
                ))}
              </section>
            ))}
          </>
        )}
    </main>
  );
}
