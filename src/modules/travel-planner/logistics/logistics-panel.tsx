"use client";
import { useState, useEffect } from "react";
import { tripsRequest, TripApiError } from "../client";
import type { TripDetail } from "../model";
import type { ItineraryData } from "../itinerary/model";
import styles from "../travel.module.css";
import { Documents, type DocumentInfo } from "./documents";
import {
  names,
  statuses,
  ServiceEditor,
  type Service,
  type Kind,
} from "./service-editor";

type Props = {
  trip: TripDetail;
  kind: Kind;
  editable: boolean;
  changed: () => void;
};
type Summary = { services: Service[]; documents: DocumentInfo[] };
export function LogisticsPanel({ trip, kind, editable, changed }: Props) {
  const [summary, setSummary] = useState<Summary>();
  const [itinerary, setItinerary] = useState<ItineraryData>();
  const [error, setError] = useState("");
  const [tick, setTick] = useState(0);
  const [editing, setEditing] = useState<Service | null>();
  function refresh() {
    setTick((v) => v + 1);
  }
  useEffect(() => {
    let active = true;
    Promise.all([
      tripsRequest<Summary>({ view: "logistics", id: trip.id }),
      tripsRequest<ItineraryData>({ view: "itinerary", id: trip.id }),
    ])
      .then(([result, plan]) => {
        if (active) {
          setSummary(result);
          setItinerary(plan);
          setError("");
        }
      })
      .catch((e) => {
        if (active) {
          setSummary(undefined);
          setError(
            e instanceof TripApiError ? e.message : "Không tải được dữ liệu.",
          );
        }
      });
    return () => {
      active = false;
    };
  }, [trip.id, tick]);
  if (error)
    return (
      <p role="alert">
        {error} <button onClick={refresh}>Thử lại</button>
      </p>
    );
  if (!summary || !itinerary) return <p role="status">Đang tải…</p>;
  const bookings = summary.services.filter((s) => s.kind === "booking");
  const services = summary.services.filter((s) => s.kind === kind);
  return (
    <>
      <section className={styles.card}>
        <div className={styles.topbar}>
          <h2>{names[kind]}</h2>
          <button className={styles.btn} onClick={refresh}>
            Làm mới
          </button>
          {editable && editing === undefined && (
            <button className={styles.btn} onClick={() => setEditing(null)}>
              Thêm dịch vụ
            </button>
          )}
        </div>
        <p className={styles.muted}>
          Giờ địa phương và trạng thái do bạn ghi nhận. Khi đổi lịch, hãy liên
          hệ trực tiếp với nhà cung cấp.
        </p>
        {editable && editing !== undefined && (
          <ServiceEditor
            trip={trip}
            item={editing ?? undefined}
            kind={kind}
            bookings={bookings}
            activities={itinerary.activities}
            done={() => {
              setEditing(undefined);
              refresh();
              changed();
            }}
            cancel={() => setEditing(undefined)}
          />
        )}
        {!services.length && <p>Chưa có dịch vụ.</p>}
        {services.map((s) => (
          <article key={s.id} className={styles.listItem}>
            <h3>{s.title}</h3>
            <p>
              {s.service_type} · {s.provider} · {statuses[s.status]}
            </p>
            {s.needs_provider_recheck && (
              <p className={styles.alert}>Cần kiểm tra lại với nhà cung cấp</p>
            )}
            {s.private_reference && <p>Riêng tư · {s.private_reference}</p>}
            <p>
              {s.departure} {s.starts_local.replace("T", " ")} {s.start_zone}{" "}
              {s.ends_local || s.arrival ? "→" : ""} {s.arrival}{" "}
              {s.ends_local.replace("T", " ")} {s.end_zone}
            </p>
            {s.estimate !== null && (
              <p>
                Dự kiến {s.estimate} {s.currency}
              </p>
            )}
            {s.booking_id && (
              <p>
                Đặt chỗ · {bookings.find((b) => b.id === s.booking_id)?.title}
              </p>
            )}
            {s.activities.length > 0 && (
              <p>
                Hoạt động ·{" "}
                {itinerary.activities
                  .filter((a) => s.activities.includes(a.id))
                  .map((a) => a.title)
                  .join(", ")}
              </p>
            )}
            {s.notes && <p>{s.notes}</p>}
            {editable && (
              <button className={styles.btn} onClick={() => setEditing(s)}>
                Sửa dịch vụ
              </button>
            )}
          </article>
        ))}
      </section>
      {kind === "booking" && (
        <Documents
          tripId={trip.id}
          shared={trip.isShared}
          documents={summary.documents}
          services={summary.services}
          editable={editable}
          refresh={refresh}
        />
      )}
    </>
  );
}
