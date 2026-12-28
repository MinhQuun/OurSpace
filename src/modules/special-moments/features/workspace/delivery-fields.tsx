import { useState } from "react";
import { possibleOffsetMinutes } from "@/domain/calendar-time";

type Value = { wall: string; zone: string; offset: string };
const blank = (): Value => ({
  wall: "",
  zone: Intl.DateTimeFormat().resolvedOptions().timeZone || "Asia/Ho_Chi_Minh",
  offset: "",
});
export function useDeliveryTime() {
  const [value, setValue] = useState<Value>(blank);
  const { wall, zone, offset } = value;
  let offsets: number[] = [];
  try {
    if (wall && zone) offsets = possibleOffsetMinutes(wall, zone);
  } catch {
    offsets = [];
  }
  function restore(instant: unknown, timezone: unknown) {
    if (!instant || !timezone) {
      setValue(blank());
      return;
    }
    const zone = String(timezone);
    const date = new Date(String(instant));
    const parts = Object.fromEntries(
      new Intl.DateTimeFormat("en-CA", {
        timeZone: zone,
        year: "numeric",
        month: "2-digit",
        day: "2-digit",
        hour: "2-digit",
        minute: "2-digit",
        hourCycle: "h23",
      })
        .formatToParts(date)
        .map((p) => [p.type, p.value]),
    );
    const wall =
      parts.year +
      "-" +
      parts.month +
      "-" +
      parts.day +
      "T" +
      parts.hour +
      ":" +
      parts.minute;
    const offset = String(
      Math.round((Date.parse(wall + ":00Z") - date.getTime()) / 60000),
    );
    setValue({ wall, zone, offset });
  }
  return {
    wall,
    zone,
    offset,
    offsets,
    setValue,
    restore,
    valid:
      offsets.length === 1 ||
      (offsets.length > 1 && offset !== "" && offsets.includes(Number(offset))),
    offsetMinutes: offset !== "" ? Number(offset) : undefined,
  };
}
const field = "block w-full min-w-0 rounded-lg border bg-white p-2";
export function DeliveryFields({
  timing,
  label,
}: {
  timing: ReturnType<typeof useDeliveryTime>;
  label: string;
}) {
  const { wall, zone, offset, offsets, setValue } = timing;
  return (
    <>
      <label className="block">
        {label}
        <input
          className={field}
          type="datetime-local"
          value={wall}
          onChange={(e) => setValue({ wall: e.target.value, zone, offset: "" })}
        />
      </label>
      <label className="block">
        Múi giờ
        <input
          className={field}
          list="m08-zones"
          value={zone}
          onChange={(e) => setValue({ wall, zone: e.target.value, offset: "" })}
        />
      </label>
      <datalist id="m08-zones">
        {["UTC", ...Intl.supportedValuesOf("timeZone")].map((z) => (
          <option key={z} value={z} />
        ))}
      </datalist>
      {wall && !offsets.length && (
        <p role="alert">Giờ không tồn tại hoặc múi giờ không hợp lệ.</p>
      )}
      {offsets.length > 1 && (
        <label>
          Giờ này lặp hai lần. Chọn độ lệch UTC
          <select
            className={field}
            value={offset}
            onChange={(e) => setValue({ wall, zone, offset: e.target.value })}
          >
            <option value="">Chọn lần</option>
            {offsets.map((o) => (
              <option value={o} key={o}>
                {o > 0 ? "+" : ""}
                {o} phút
              </option>
            ))}
          </select>
        </label>
      )}
    </>
  );
}
