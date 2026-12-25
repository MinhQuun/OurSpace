"use client";

import Link from "next/link";
import { useState, useRef, useEffect } from "react";
import { tripsRequest, newCommandId, TripApiError } from "../client";
import {
  ACTIVITY_STATUS_LABELS,
  type ActivityStatus,
} from "../itinerary/model";
import type { TripDetail } from "../model";
import styles from "../travel.module.css";
import { MemoryPicker, Preview } from "./memory-picker";
import { TravelBook } from "./travel-book";

type Named = { id: string; title: string };
export type Save = (
  op: string,
  fields: Record<string, unknown>,
) => Promise<boolean>;
export type Recap = {
  days: number | null;
  missing: boolean;
  activities: (Named & {
    status: ActivityStatus;
    note: string;
    actualTime: string;
  })[];
  visits: { id: string; place_id: string; visited_on: string; name: string }[];
  media: {
    usage_id: string;
    media_id: string;
    title: string;
    mime: string;
    target: string;
    source_kind: string;
  }[];
  diaries: {
    id: string;
    title: string | null;
    event_date: string;
    version: number;
    direct: boolean;
  }[];
  books: (Named & { source: string })[];
  totals: { currency: string; spent: string }[];
};

export function RecapPanel({
  trip,
  editable,
}: {
  trip: TripDetail;
  editable: boolean;
}) {
  const [data, setData] = useState<Recap>();
  const [activities, setActivities] = useState<Named[]>([]);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [tick, setTick] = useState(0);
  const pending = useRef(new Map<string, string>());
  function reload() {
    setTick((v) => v + 1);
  }
  useEffect(() => {
    let active = true;
    Promise.all([
      tripsRequest<Recap>({ view: "recap", id: trip.id }),
      tripsRequest<{ activities: Named[] }>({ view: "itinerary", id: trip.id }),
    ])
      .then(([recap, planner]) => {
        if (active) {
          setData(recap);
          setActivities(planner.activities);
          setError("");
        }
      })
      .catch((e) => {
        if (active) {
          setData(undefined);
          setError(e.message);
        }
      });
    return () => {
      active = false;
    };
  }, [trip.id, tick]);
  const save: Save = async (op, fields) => {
    setBusy(true);
    setError("");
    const request = {
      ...fields,
      op: "memory." + op,
      tripId: trip.id,
      confirmed: true,
    };
    const key = JSON.stringify(request);
    const commandId = pending.current.get(key) ?? newCommandId();
    pending.current.set(key, commandId);
    try {
      await tripsRequest({}, { ...request, commandId });
      pending.current.delete(key);
      reload();
      return true;
    } catch (e) {
      if (e instanceof TripApiError && e.status === 401) setData(undefined);
      setError(
        e instanceof TripApiError && e.status === 403
          ? "Kiểm tra quyền chuyến đi và nguồn đã chọn. Với sách chung, hãy cấp quyền xem ảnh trong thư viện trước."
          : e instanceof TripApiError
            ? e.message
            : "Chưa lưu được thay đổi.",
      );
      return false;
    } finally {
      setBusy(false);
    }
  };
  const complete = trip.status === "completed";
  const count = (status: ActivityStatus) =>
    data?.activities.filter((a) => a.status === status).length;
  return (
    <section className={styles.card}>
      <div className={styles.topbar}>
        <h2>{complete ? "Nhìn lại chuyến đi" : "Kỷ niệm chuyến đi"}</h2>
        <button className={styles.btn} onClick={reload}>
          Làm mới kỷ niệm
        </button>
      </div>
      <p className={styles.muted}>
        Chỉ hiển thị nguồn bạn được phép xem. Địa điểm lên kế hoạch không được
        tính là đã ghé.
      </p>
      {error && (
        <p role="alert" className={styles.alert}>
          {error}
        </p>
      )}
      {busy && <p role="status">Đang lưu…</p>}
      {!data && !error && <p>Đang tải…</p>}
      {data?.missing && (
        <p role="status" className={styles.alert}>
          Một số kỷ niệm bạn từng liên kết hiện không khả dụng.
        </p>
      )}
      {data && (
        <fieldset
          disabled={busy}
          style={{ border: 0, minWidth: 0, padding: 0, margin: 0 }}
        >
          {complete && (
            <>
              <div className={styles.statGrid}>
                {[
                  [data.days ?? "—", "Ngày đã chốt"],
                  [count("completed"), "Hoàn thành"],
                  [count("skipped"), "Bỏ qua"],
                  [count("cancelled"), "Đã hủy"],
                  [
                    new Set(data.visits.map((v) => v.place_id)).size,
                    "Nơi đã ghé",
                  ],
                  [data.visits.length, "Lượt ghé"],
                ].map(([value, label]) => (
                  <div key={label} className={styles.statCard}>
                    <strong className={styles.statValue}>{value}</strong>{" "}
                    {label}
                  </div>
                ))}
              </div>
              {data.totals.map((t) => (
                <p key={t.currency}>
                  Đã chi · {t.spent} {t.currency}
                </p>
              ))}
              {data.activities.map((a) => (
                <p key={a.id}>
                  {a.title} · {ACTIVITY_STATUS_LABELS[a.status]} {a.actualTime}{" "}
                  {a.note}
                </p>
              ))}
            </>
          )}
          {data.visits.map((v) => (
            <p key={v.id}>
              {v.name} · {v.visited_on}
            </p>
          ))}
          <div className={styles.twoCol}>
            <section className={styles.card}>
              <h3>Thư viện kỷ niệm</h3>
              {!data.media.length && <p>Chưa có ảnh hoặc video để hiển thị.</p>}
              {data.media.map((m) => (
                <div className={styles.listItem} key={m.usage_id}>
                  {m.mime.startsWith("image/") && (
                    <Preview id={m.media_id} title={m.title} />
                  )}
                  <p>
                    <a
                      href={
                        m.mime.startsWith("image/")
                          ? "/api/media/preview/" + m.media_id
                          : "/media"
                      }
                    >
                      {m.title}
                    </a>{" "}
                    ·{" "}
                    {activities.find((a) => a.id === m.target)?.title ??
                      (m.source_kind === "visit" ? "Lượt ghé" : "Chuyến đi")}
                  </p>
                  {editable && m.source_kind !== "visit" && (
                    <button
                      className={styles.btn}
                      onClick={() => {
                        if (
                          window.confirm(
                            "Chỉ gỡ liên kết, giữ tệp trong thư viện?",
                          )
                        )
                          void save("detach", {
                            source: m.usage_id,
                            target: m.target,
                          });
                      }}
                    >
                      Gỡ liên kết tệp
                    </button>
                  )}
                </div>
              ))}
            </section>
            <section className={styles.card}>
              <h3>Nhật ký</h3>
              {!data.diaries.length && <p>Chưa có nhật ký để hiển thị.</p>}
              {data.diaries.map((d) => (
                <div key={d.id} className={styles.listItem}>
                  <Link href={"/diary?edit=" + d.id}>
                    {d.title || d.event_date}
                  </Link>
                  {editable && d.direct && (
                    <button
                      className={styles.btn}
                      onClick={() => {
                        if (window.confirm("Chỉ gỡ liên kết, giữ nhật ký?"))
                          void save("unlink", { source: d.id });
                      }}
                    >
                      Gỡ liên kết nhật ký
                    </button>
                  )}
                </div>
              ))}
              <h3>Sách ảnh</h3>
              {data.books.map((b) => (
                <p key={b.id}>
                  <Link href={"/photobooks/" + b.id}>
                    {b.title} ·{" "}
                    {b.source === "draft" ? "Mở bản nháp" : "Xem sách"}
                  </Link>
                </p>
              ))}
            </section>
          </div>
          {editable && (
            <MemoryPicker
              save={save}
              activities={activities}
              tripId={trip.id}
            />
          )}
          {editable && complete && (
            <TravelBook trip={trip} save={save} data={data} />
          )}
          {!complete && (
            <p>Hoàn thành chuyến đi để xem tổng kết và tạo sách ảnh.</p>
          )}
        </fieldset>
      )}
    </section>
  );
}
