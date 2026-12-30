"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { request } from "./client";
import styles from "./places.module.css";

type PlaceRef = { id: string; name: string } | { unavailable: true };
type Overview = {
  upcoming: {
    id: string;
    name: string;
    calendar: {
      startDate: string;
      startLocal: string | null;
      timeZone: string | null;
      isAllDay: boolean;
    };
  }[];
  recent: { id: string; date: string; place: PlaceRef }[];
  wishlist: { id: string; name: string }[];
  shared: { id: string; name: string }[];
};

export function PlacesOverview() {
  const [data, setData] = useState<Overview>();
  const [error, setError] = useState("");
  const [refresh, setRefresh] = useState(0);

  useEffect(() => {
    let active = true;
    async function load() {
      try {
        const result = await request<Overview>({ view: "overview" });
        if (active) {
          setData(result);
          setError("");
        }
      } catch (e) {
        if (active) {
          setData(undefined);
          setError((e as Error).message);
        }
      }
    }
    void load();
    const focus = () => void load();
    window.addEventListener("focus", focus);
    return () => {
      active = false;
      window.removeEventListener("focus", focus);
    };
  }, [refresh]);

  return (
    <section aria-label="Tổng quan địa điểm">
      <h2>Tổng quan địa điểm</h2>
      {error && (
        <p role="alert">
          {error}{" "}
          <button onClick={() => setRefresh((n) => n + 1)}>
            Tải lại tổng quan
          </button>
        </p>
      )}
      {!data && !error && <p role="status">Đang tải tổng quan…</p>}
      {data && (
        <div className={styles.grid}>
          <section>
            <h3>Kế hoạch sắp tới</h3>
            {data.upcoming.length === 0 && (
              <p>Chưa có lịch sắp tới được xem.</p>
            )}
            {data.upcoming.map((p) => (
              <p key={p.id}>
                <Link href={"/places/plans?id=" + p.id}>
                  Mở lịch · {p.name}
                </Link>{" "}
                ·{" "}
                {p.calendar.isAllDay
                  ? p.calendar.startDate
                  : `${p.calendar.startLocal?.replace("T", " ").slice(0, 16)} (${p.calendar.timeZone})`}
              </p>
            ))}
          </section>
          <section>
            <h3>Muốn đến</h3>
            {data.wishlist.length === 0 && (
              <p>Chưa có địa điểm trong Wishlist.</p>
            )}
            {data.wishlist.map((p) => (
              <p key={p.id}>
                <Link href={"/places?id=" + p.id}>Wishlist · {p.name}</Link>
              </p>
            ))}
            <Link href="/places/collections">Mở Wishlist và bộ sưu tập</Link>
          </section>
          <section>
            <h3>Lần ghé gần đây</h3>
            {data.recent.length === 0 && <p>Chưa có lần ghé được xem.</p>}
            {data.recent.map((v) => (
              <p key={v.id}>
                <Link href={"/places/visits?id=" + v.id}>
                  Mở lần ghé ·{" "}
                  {"name" in v.place ? v.place.name : "Địa điểm không khả dụng"}
                </Link>{" "}
                · {v.date}
              </p>
            ))}
          </section>
          <section>
            <h3>Địa điểm chung</h3>
            {data.shared.length === 0 && (
              <p>Chưa có địa điểm chung được xem.</p>
            )}
            {data.shared.map((p) => (
              <p key={p.id}>
                <Link href={"/places?id=" + p.id}>
                  Địa điểm chung · {p.name}
                </Link>
              </p>
            ))}
          </section>
        </div>
      )}
    </section>
  );
}
