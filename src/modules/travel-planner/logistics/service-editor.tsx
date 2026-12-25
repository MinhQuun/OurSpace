"use client";
import { useRef, useState } from "react";
import {
  possibleOffsetMinutes,
  resolveLocalDateTime,
} from "@/domain/calendar-time";
import { COMMON_TIMEZONES, type TripDetail } from "../model";
import type { ActivityItem } from "../itinerary/model";
import { tripsRequest, TripApiError, newCommandId } from "../client";
import styles from "../travel.module.css";

export const names = {
  booking: "Đặt chỗ",
  transport: "Chặng di chuyển",
  stay: "Nơi ở",
};
export type Kind = keyof typeof names;
export const statuses = {
  planned: "Dự kiến",
  booked: "Đã đặt",
  confirmed: "Đã xác nhận",
  used: "Đã sử dụng",
  cancelled: "Đã hủy",
};
export type Service = {
  id: string;
  kind: Kind;
  version: number;
  title: string;
  provider: string;
  service_type: string;
  status: keyof typeof statuses;
  private_reference: string | null;
  mine: boolean;
  participants: string;
  departure: string;
  arrival: string;
  start_zone: string;
  end_zone: string;
  starts_local: string;
  ends_local: string;
  start_offset: number | null;
  end_offset: number | null;
  booking_id: string | null;
  activities: string[];
  needs_provider_recheck: boolean;
  estimate: number | null;
  currency: string | null;
  notes: string;
};
type Props = {
  trip: TripDetail;
  item?: Service;
  kind: Kind;
  bookings: Service[];
  activities: ActivityItem[];
  done: () => void;
  cancel: () => void;
};

function LocalTime({
  label,
  prefix,
  initial,
  zone,
  offset,
}: {
  label: string;
  prefix: "start" | "end";
  initial: string;
  zone: string;
  offset?: number | null;
}) {
  const [local, setLocal] = useState(initial);
  const [tz, setTz] = useState(zone);
  const [withTime, setWithTime] = useState(initial.includes("T"));
  const [selected, setSelected] = useState(String(offset ?? ""));
  let offsets: number[] = [];
  if (withTime && local)
    try {
      offsets = possibleOffsetMinutes(local, tz);
    } catch {}
  return (
    <fieldset className={styles.field}>
      <legend>{label}</legend>
      <label>
        <input
          type="checkbox"
          checked={withTime}
          onChange={(e) => {
            setWithTime(e.target.checked);
            setLocal("");
            setSelected("");
          }}
        />{" "}
        Có giờ {label}
      </label>
      <input
        aria-label={label}
        type={withTime ? "datetime-local" : "date"}
        name={prefix + "s_local"}
        value={local}
        onChange={(e) => {
          setLocal(e.target.value);
          setSelected("");
        }}
      />
      {withTime && (
        <>
          <label>
            Múi giờ {label}
            <input
              required
              list="trip-zones"
              name={prefix + "_zone"}
              value={tz}
              onChange={(e) => {
                setTz(e.target.value);
                setSelected("");
              }}
            />
          </label>
          {local && !offsets.length && (
            <span role="alert">Kiểm tra múi giờ và giờ mùa hè (DST).</span>
          )}
          {offsets.length > 1 && (
            <label>
              Giờ lặp lại, chọn độ lệch UTC
              <select
                name={prefix + "_offset"}
                value={selected}
                required
                onChange={(e) => setSelected(e.target.value)}
              >
                <option value="">Chọn</option>
                {offsets.map((o) => (
                  <option key={o} value={o}>
                    {o} phút
                  </option>
                ))}
              </select>
            </label>
          )}
        </>
      )}
    </fieldset>
  );
}

export function ServiceEditor({
  trip,
  item,
  kind,
  bookings,
  activities,
  done,
  cancel,
}: Props) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const cmd = useRef(newCommandId());
  const stay = kind === "stay";
  const transport = kind === "transport";
  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    const data = Object.fromEntries(form.entries());
    const start = String(data.starts_local),
      end = String(data.ends_local);
    const sameDay = stay && !!start && start.slice(0, 10) === end.slice(0, 10);
    setError("");
    function resolve(prefix: string, value: string) {
      if (!value.includes("T")) return;
      const offset = data[prefix + "_offset"];
      return resolveLocalDateTime(
        value,
        String(data[prefix + "_zone"]),
        offset ? Number(offset) : undefined,
      );
    }
    try {
      const a = resolve("start", start),
        b = resolve("end", end);
      if (
        start &&
        end &&
        (a && b
          ? Date.parse(b.instant) < Date.parse(a.instant)
          : end.slice(0, 10) < start.slice(0, 10))
      ) {
        setError("Thời điểm kết thúc phải từ thời điểm bắt đầu trở đi.");
        return;
      }
      if (
        sameDay &&
        !window.confirm("Xác nhận nhận và trả phòng trong cùng ngày?")
      )
        return;
      if (
        data.status === "cancelled" &&
        !window.confirm(
          "Đánh dấu đã hủy trong chuyến đi? Bạn cần tự làm việc với nhà cung cấp.",
        )
      )
        return;
      setBusy(true);
      await tripsRequest(
        {},
        {
          ...data,
          op: "service.save",
          tripId: trip.id,
          kind,
          id: item?.id,
          version: item?.version,
          commandId: cmd.current,
          activities: form.getAll("activities"),
          start_offset: a?.offsetMinutes,
          end_offset: b?.offsetMinutes,
          sameDay,
          confirmed: data.status === "cancelled",
          checkedProvider: form.has("checkedProvider"),
        },
      );
      done();
    } catch (err) {
      setError(
        err instanceof TripApiError
          ? err.message
          : "Kiểm tra ngày giờ và múi giờ đã chọn.",
      );
    } finally {
      setBusy(false);
    }
  }
  return (
    <form onSubmit={submit} className={styles.card}>
      <h3>
        {item ? "Sửa" : "Thêm"} · {names[kind]}
      </h3>
      <fieldset className={styles.formGrid} disabled={busy}>
        <label className={styles.field}>
          Tên dịch vụ
          <input
            required
            name="title"
            maxLength={180}
            defaultValue={item?.title}
          />
        </label>
        <label className={styles.field}>
          Loại dịch vụ
          <input
            required
            name="service_type"
            maxLength={80}
            placeholder={
              transport
                ? "Máy bay, tàu, xe…"
                : stay
                  ? "Khách sạn, homestay…"
                  : "Vé, phòng, tour…"
            }
            defaultValue={item?.service_type}
          />
        </label>
        <label className={styles.field}>
          Nhà cung cấp
          <input
            name="provider"
            maxLength={160}
            defaultValue={item?.provider}
          />
        </label>
        <label className={styles.field}>
          Trạng thái dịch vụ
          <select name="status" defaultValue={item?.status}>
            {Object.entries(statuses).map(([k, v]) => (
              <option key={k} value={k}>
                {v}
              </option>
            ))}
          </select>
        </label>
        {transport && (
          <label className={styles.field}>
            Nơi đi
            <input required name="departure" defaultValue={item?.departure} />
          </label>
        )}
        {kind !== "booking" && (
          <label className={styles.field}>
            {transport ? "Nơi đến" : "Địa chỉ lưu trú"}
            <input
              required={transport}
              name="arrival"
              defaultValue={item?.arrival}
            />
          </label>
        )}
        <datalist id="trip-zones">
          {COMMON_TIMEZONES.map((t) => (
            <option key={t}>{t}</option>
          ))}
        </datalist>
        <LocalTime
          prefix="start"
          label={stay ? "Nhận phòng" : transport ? "Khởi hành" : "Bắt đầu"}
          initial={item?.starts_local ?? ""}
          zone={item?.start_zone || trip.timeZone}
          offset={item?.start_offset}
        />
        <LocalTime
          prefix="end"
          label={stay ? "Trả phòng" : transport ? "Đến nơi" : "Kết thúc"}
          initial={item?.ends_local ?? ""}
          zone={item?.end_zone || trip.timeZone}
          offset={item?.end_offset}
        />
        <label className={styles.field}>
          Người tham gia
          <select name="participants" defaultValue={item?.participants}>
            <option value="unknown">Chưa chọn</option>
            <option value="owner">Chủ chuyến đi</option>
            <option value="partner">Người đồng hành</option>
            <option value="both">Cả hai</option>
          </select>
        </label>
        {kind !== "booking" && (
          <label className={styles.field}>
            Đặt chỗ liên kết
            <select name="booking_id" defaultValue={item?.booking_id ?? ""}>
              <option value="">Chưa đặt</option>
              {bookings.map((b) => (
                <option key={b.id} value={b.id}>
                  {b.title}
                </option>
              ))}
            </select>
          </label>
        )}
        {(!item || item.mine) && (
          <label className={styles.field}>
            Mã đặt chỗ hoặc liên hệ (chỉ bạn thấy)
            <input
              name="private_reference"
              maxLength={200}
              defaultValue={item?.private_reference ?? ""}
            />
          </label>
        )}
        <label className={styles.field}>
          Chi phí dự kiến
          <input
            type="number"
            min="0"
            step="0.01"
            name="estimate"
            defaultValue={item?.estimate ?? ""}
          />
        </label>
        <label className={styles.field}>
          Mã tiền tệ
          <input
            name="currency"
            pattern="[a-zA-Z]{3}"
            placeholder="VND"
            defaultValue={item?.currency ?? ""}
          />
        </label>
        <label className={styles.field}>
          Ghi chú dùng chung
          <textarea name="notes" maxLength={2000} defaultValue={item?.notes} />
        </label>
        <fieldset>
          <legend>Hoạt động liên kết</legend>
          {activities.map((a) => (
            <label className={styles.checkboxLabel} key={a.id}>
              <input
                type="checkbox"
                name="activities"
                value={a.id}
                defaultChecked={item?.activities.includes(a.id)}
              />
              {a.title}
            </label>
          ))}
        </fieldset>
        {item?.needs_provider_recheck && (
          <label>
            <input type="checkbox" name="checkedProvider" />
            Đã kiểm tra lại với nhà cung cấp
          </label>
        )}
      </fieldset>
      {error && (
        <p role="alert" className={styles.alert}>
          {error}
        </p>
      )}
      <div className={styles.actions}>
        <button type="submit" disabled={busy} className={styles.btnPrimary}>
          {busy ? "Đang lưu…" : "Lưu dịch vụ"}
        </button>
        <button
          type="button"
          className={styles.btn}
          disabled={busy}
          onClick={cancel}
        >
          Đóng
        </button>
      </div>
    </form>
  );
}
