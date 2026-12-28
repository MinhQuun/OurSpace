import { resolveLocalDateTime } from "@/domain/calendar-time";

// UTC is an absolute instant. Wall times must round-trip through their zone,
// including the chosen occurrence when daylight saving time ends.
export function deliveryInstant(
  value: unknown,
  zone: unknown,
  offset?: unknown,
) {
  if (
    typeof value !== "string" ||
    typeof zone !== "string" ||
    !zone ||
    zone.length > 80
  )
    return null;
  try {
    if (/^\d{4}-\d\d-\d\dT\d\d:\d\d$/.test(value)) {
      if (offset !== undefined && typeof offset !== "number") return null;
      return resolveLocalDateTime(value, zone, offset).instant;
    }
    if (offset !== undefined) return null;
    const match =
      /^(\d{4}-\d\d-\d\dT\d\d:\d\d)(?::([0-5]\d)(?:\.(\d{1,6}))?)?(Z|([+-])(\d\d):([0-5]\d))$/.exec(
        value,
      );
    if (!match) return null;
    const [, wall, , , suffix, sign, hour, minute] = match;
    if (suffix === "Z") {
      new Intl.DateTimeFormat("en", { timeZone: zone });
      resolveLocalDateTime(wall, "UTC", 0);
    } else {
      resolveLocalDateTime(
        wall,
        zone,
        (sign === "-" ? -1 : 1) * (Number(hour) * 60 + Number(minute)),
      );
    }
    return Number.isFinite(Date.parse(value)) ? value : null;
  } catch {
    return null;
  }
}
