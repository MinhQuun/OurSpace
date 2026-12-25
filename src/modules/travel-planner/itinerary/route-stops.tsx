"use client";

import { useEffect, useState } from "react";
import { tripsRequest, TripApiError } from "../client";
import { buildDirectionsUrl, type TripDetail } from "../model";
import { isReadablePlace, type ItineraryData } from "./model";
import styles from "../travel.module.css";

type Props = {
  trip: TripDetail;
};

export function RouteStopsPanel({ trip }: Props) {
  const [data, setData] = useState<ItineraryData | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [copiedId, setCopiedId] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    tripsRequest<ItineraryData>({ view: "itinerary", id: trip.id })
      .then((res) => {
        if (active) setData(res);
      })
      .catch((err) => {
        if (active) {
          setError(
            err instanceof TripApiError
              ? err.message
              : "Không thể tải danh sách điểm dừng.",
          );
        }
      });
    return () => {
      active = false;
    };
  }, [trip.id]);

  const stops = data?.activities.filter((a) => a.place !== null) ?? [];

  return (
    <section className={styles.card}>
      <h2>Danh sách địa điểm &amp; chỉ đường (P0)</h2>
      <p className={styles.muted}>
        Mở chỉ đường bên ngoài khi địa điểm M03 có địa chỉ hoặc tọa độ hợp lệ.
        Không tạo pin, tọa độ hoặc ETA giả. (Bản đồ tương tác nhiều pin thuộc
        P1.)
      </p>
      {error && (
        <div role="alert" className={styles.alert}>
          {error}
        </div>
      )}
      {stops.length === 0 ? (
        <p className={styles.muted}>Chưa có hoạt động nào gắn Place M03.</p>
      ) : (
        <ol>
          {stops.map((s) => {
            const p = s.place;
            if (!isReadablePlace(p)) {
              return (
                <li key={s.id} className={styles.listItem}>
                  <strong>{s.title}</strong> —{" "}
                  <span className={styles.muted}>
                    Địa điểm không còn khả dụng
                  </span>
                </li>
              );
            }
            const directions = buildDirectionsUrl({
              address: p.address,
              coordinates: p.coordinates,
            });
            return (
              <li key={s.id} className={styles.listItem}>
                <strong>{p.name}</strong> ({s.title})
                {p.address && <p className={styles.muted}>{p.address}</p>}
                {p.coordinates && (
                  <p className={styles.muted}>Tọa độ: {p.coordinates}</p>
                )}
                <div className={styles.actions}>
                  {directions ? (
                    <a
                      href={directions}
                      target="_blank"
                      rel="noopener noreferrer"
                      className={styles.btn}
                    >
                      Mở chỉ đường
                    </a>
                  ) : (
                    <span className={styles.muted}>
                      Chưa đủ địa chỉ/tọa độ để mở chỉ đường
                    </span>
                  )}
                  {p.address && (
                    <button
                      type="button"
                      className={styles.btn}
                      onClick={() => {
                        navigator.clipboard
                          ?.writeText(p.address)
                          .catch(() => {});
                        setCopiedId(s.id);
                      }}
                    >
                      {copiedId === s.id ? "Đã sao chép" : "Sao chép địa chỉ"}
                    </button>
                  )}
                </div>
              </li>
            );
          })}
        </ol>
      )}
    </section>
  );
}
