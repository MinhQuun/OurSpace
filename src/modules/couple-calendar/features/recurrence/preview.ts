import { possibleOffsetMinutes, resolveLocalDateTime } from "../../time";
import { expandRecurrence, type RecurrenceRule } from "./recurrence";

type InitialOffsets = { start?: number | null; end?: number | null };

function recurrenceLocalTime(local: string, zone: string, rule: RecurrenceRule, initial?: number | null) {
  let candidate = local;
  let offsets = possibleOffsetMinutes(candidate, zone);
  if (!offsets.length && rule.dstGapPolicy === "shift_forward") {
    const [date, time] = local.split("T");
    const [hour, minute] = time.split(":").map(Number);
    const base = Date.parse(`${date}T${String(hour).padStart(2, "0")}:${String(minute).padStart(2, "0")}:00Z`);
    let nextValidDelta: number | undefined;
    let nextOffsets: number[] = [];
    for (let delta = 1; delta <= 180 && !nextOffsets.length; delta += 1) {
      const shifted = new Date(base + delta * 60_000).toISOString();
      const localCandidate = `${shifted.slice(0, 10)}T${shifted.slice(11, 16)}`;
      nextOffsets = possibleOffsetMinutes(localCandidate, zone);
      if (nextOffsets.length) nextValidDelta = delta;
    }
    let previousOffsets: number[] = [];
    for (let delta = 1; delta <= 180 && !previousOffsets.length; delta += 1) {
      const shifted = new Date(base - delta * 60_000).toISOString();
      previousOffsets = possibleOffsetMinutes(`${shifted.slice(0, 10)}T${shifted.slice(11, 16)}`, zone);
    }
    if (nextValidDelta !== undefined && previousOffsets.length && nextOffsets.length) {
      const gapMinutes = Math.abs(nextOffsets[0]! - previousOffsets[0]!);
      const shifted = new Date(base + Math.max(nextValidDelta, gapMinutes) * 60_000).toISOString();
      candidate = `${shifted.slice(0, 10)}T${shifted.slice(11, 16)}`;
      offsets = possibleOffsetMinutes(candidate, zone);
    }
  }
  if (!offsets.length) return null;
  const selected = initial != null && offsets.includes(initial) ? initial : offsets.length === 1
    ? offsets[0]
    : rule.dstFoldPolicy === "later" ? offsets[offsets.length - 1] : offsets[0];
  return resolveLocalDateTime(candidate, zone, selected);
}

export function projectTime(day: string, startLocal: string, endLocal: string | null, zone: string,
  rule: RecurrenceRule, initial?: InitialOffsets) {
  const first = day === startLocal.slice(0, 10) ? initial : undefined;
  const requested = day + "T" + startLocal.slice(11, 16);
  const start = recurrenceLocalTime(requested, zone, rule, first?.start);
  if (!start) return null;
  if (!endLocal) return { start, end: null };
  const dayOffset = Date.parse(day) - Date.parse(startLocal.slice(0, 10));
  // Shift the entire wall-clock interval when its start falls inside a gap.
  const gap = Date.parse(start.local + "Z") - Date.parse(requested + ":00Z");
  const endWallTime = Date.parse(endLocal.slice(0, 10) + "T" + endLocal.slice(11, 16) + ":00Z");
  const requestedEnd = new Date(endWallTime + dayOffset + gap).toISOString().slice(0, 16);
  const end = recurrenceLocalTime(requestedEnd, zone, rule, first?.end);
  if (!end || end.instant <= start.instant) return null;
  return { start, end };
}

// The same short preview bounds the conflict query even for open-ended series.
export function previewSeries(start: string, end: string, zone: string, rule: RecurrenceRule, initial?: InitialOffsets) {
  const from = start.slice(0, 10);
  const through = Math.min(Number(from.slice(0, 4)) + 12, 9999) + "-12-31";
  const dates = expandRecurrence({
    seriesId: "preview", rule, startDate: from, from, through, limit: 12,
  });
  return dates.flatMap<{ label: string; interval: { start: string; end: string } | null }>(({ startDate }) => {
    if (start.length === 10) return [{ label: startDate, interval: null }];
    if (!end || !zone) return [];
    const timing = projectTime(startDate, start, end, zone, rule, initial);
    if (!timing?.end) return [];
    return [{
      label: timing.start.local.replace("T", " "),
      interval: { start: timing.start.instant, end: timing.end.instant },
    }];
  });
}
