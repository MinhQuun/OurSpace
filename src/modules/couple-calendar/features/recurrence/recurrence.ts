export type RecurrenceRule = {
  frequency: "daily" | "weekly" | "monthly" | "yearly" | "custom";
  interval: number;
  unit?: "day" | "week" | "month" | "year";
  weekdays?: number[];
  dayOfMonth?: number;
  weekOfMonth?: 1 | 2 | 3 | 4 | 5 | -1;
  endDate?: string;
  count?: number;
  dstGapPolicy?: "skip" | "shift_forward";
  dstFoldPolicy?: "earlier" | "later";
};

export type RecurrenceOccurrence = {
  identity: string;
  seriesId: string;
  originalDate: string;
  startDate: string;
};

const DAY_MS = 86_400_000;
const validDate = (value: string) => {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T00:00:00.000Z`);
  return Number.isFinite(date.valueOf()) && date.toISOString().slice(0, 10) === value;
};
const dateAt = (year: number, month: number, day: number) =>
  new Date(Date.UTC(year, month, day)).toISOString().slice(0, 10);
const parts = (key: string) => {
  const [year, month, day] = key.split("-").map(Number);
  return { year, month, day };
};
const weekday = (key: string) => new Date(`${key}T00:00:00Z`).getUTCDay();
const daysBetween = (a: string, b: string) =>
  Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / DAY_MS);

function monthOccurrence(year: number, month: number, rule: RecurrenceRule, startDay: number) {
  if (rule.weekOfMonth !== undefined) {
    const dayOfWeek = rule.weekdays?.[0];
    if (dayOfWeek === undefined) return null;
    const lastDay = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
    if (rule.weekOfMonth === -1) {
      const lastWeekday = weekday(dateAt(year, month, lastDay));
      return dateAt(year, month, lastDay - ((lastWeekday - dayOfWeek + 7) % 7));
    }
    const firstWeekday = weekday(dateAt(year, month, 1));
    const day = 1 + ((dayOfWeek - firstWeekday + 7) % 7) + (rule.weekOfMonth - 1) * 7;
    return day <= lastDay ? dateAt(year, month, day) : null;
  }
  const lastDay = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
  return dateAt(year, month, Math.min(rule.dayOfMonth ?? startDay, lastDay));
}

function* occurrenceDates(start: string, rule: RecurrenceRule, from: string, through: string) {
  const end = rule.endDate && rule.endDate < through ? rule.endDate : through;
  if (end < start || end < from) return;
  const unit = rule.frequency === "custom" ? rule.unit : {
    daily: "day", weekly: "week", monthly: "month", yearly: "year",
  }[rule.frequency];
  const origin = parts(start);
  const firstDay = weekday(start);
  const days = [...new Set(rule.weekdays ?? [firstDay])].sort((a, b) => a - b);
  const period = (date: string) => {
    const target = parts(date);
    const years = target.year - origin.year;
    const distance = unit === "year" ? years
      : unit === "month" ? years * 12 + target.month - origin.month
      : unit === "week" ? (daysBetween(start, date) + firstDay) / 7
      : daysBetween(start, date);
    return Math.max(0, Math.floor(distance / rule.interval));
  };
  const last = period(end);
  // A finite count is capped at 1000. Count only actual dates (some months
  // have no fifth weekday). Open series can jump directly to the visible period.
  let remaining = rule.count ?? Infinity;
  for (let index = rule.count ? 0 : period(from); index <= last; index++) {
    const step = index * rule.interval;
    if (unit === "week") {
      for (const day of days) {
        const offset = 7 * step + day - firstDay;
        if (offset < 0) continue;
        if (offset > daysBetween(start, end)) return;
        const candidate = dateAt(origin.year, origin.month - 1, origin.day + offset);
        if (candidate >= from) yield candidate;
        if (--remaining === 0) return;
      }
    } else {
      const month = origin.year * 12 + origin.month - 1 + (unit === "year" ? 12 * step : step);
      const candidate = unit === "day"
        ? dateAt(origin.year, origin.month - 1, origin.day + step)
        : monthOccurrence(Math.floor(month / 12), month % 12, rule, origin.day);
      if (!candidate || candidate < start) continue;
      if (candidate > end) return;
      if (candidate >= from) yield candidate;
      if (--remaining === 0) return;
    }
  }
}

export function validateRecurrenceRule(value: unknown): value is RecurrenceRule {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const rule = value as Partial<RecurrenceRule>;
  const allowed = ["frequency", "interval", "unit", "weekdays", "dayOfMonth", "weekOfMonth", "endDate", "count", "dstGapPolicy", "dstFoldPolicy"];
  if (Object.keys(value).some((key) => !allowed.includes(key))) return false;
  if (!["daily", "weekly", "monthly", "yearly", "custom"].includes(rule.frequency ?? "")) return false;
  if (!Number.isInteger(rule.interval) || (rule.interval ?? 0) < 1 || (rule.interval ?? 0) > 52) return false;
  if (rule.frequency === "custom" && !["day", "week", "month", "year"].includes(rule.unit ?? "")) return false;
  if (rule.frequency !== "custom" && rule.unit !== undefined) return false;
  if (rule.count !== undefined && (!Number.isInteger(rule.count) || rule.count < 1 || rule.count > 1000)) return false;
  if (rule.endDate !== undefined && !validDate(rule.endDate)) return false;
  if (rule.count !== undefined && rule.endDate !== undefined) return false;
  if (rule.dayOfMonth !== undefined && (!Number.isInteger(rule.dayOfMonth) || rule.dayOfMonth < 1 || rule.dayOfMonth > 31)) return false;
  if (rule.weekOfMonth !== undefined && ![1, 2, 3, 4, 5, -1].includes(rule.weekOfMonth)) return false;
  if (rule.weekdays !== undefined && (!Array.isArray(rule.weekdays) || rule.weekdays.length < 1 || rule.weekdays.length > 7 || rule.weekdays.some((day) => !Number.isInteger(day) || day < 0 || day > 6))) return false;
  if (rule.weekOfMonth !== undefined && (!rule.weekdays || rule.weekdays.length !== 1)) return false;
  if (rule.weekOfMonth !== undefined && rule.frequency !== "monthly") return false;
  if (rule.dayOfMonth !== undefined && !["monthly", "yearly"].includes(rule.frequency ?? "")) return false;
  if (rule.weekdays !== undefined && !["weekly", "monthly"].includes(rule.frequency ?? "") && rule.unit !== "week") return false;
  if (rule.dstGapPolicy !== undefined && !["skip", "shift_forward"].includes(rule.dstGapPolicy)) return false;
  if (rule.dstFoldPolicy !== undefined && !["earlier", "later"].includes(rule.dstFoldPolicy)) return false;
  if (rule.frequency === "weekly" && rule.weekdays && rule.weekdays.length === 0) return false;
  return true;
}

export type RuleSegment = { from: string; rule: RecurrenceRule };

export function validReplacement(rule: unknown): rule is RecurrenceRule {
  return validateRecurrenceRule(rule) && rule.frequency !== "custom" &&
    Object.keys(rule).every(key => ["frequency", "interval", "endDate", "count"].includes(key));
}

// Segments are keyed by the original (not moved) day. Apply the root's final
// cutoff even after a later cancellation has shortened a revised series.
function* scheduledDates(start: string, rule: RecurrenceRule, segments: RuleSegment[] | undefined,
  from: string, through: string) {
  if (!segments?.length) {
    yield* occurrenceDates(start, rule, from, through);
    return;
  }
  const last = rule.endDate && rule.endDate < through ? rule.endDate : through;
  const ranges = [{ from: start, rule }, ...segments];
  for (const [index, range] of ranges.entries()) {
    if (range.from > last) break;
    const next = ranges[index + 1]?.from;
    if (next && (next <= from || next <= range.from)) continue;
    const end = next && next <= last ? new Date(Date.parse(next) - DAY_MS).toISOString().slice(0, 10) : last;
    yield* occurrenceDates(range.from, range.rule, from, end);
  }
}

export function expandRecurrence(input: {
  segments?: RuleSegment[];
  seriesId: string;
  startDate: string;
  rule: RecurrenceRule;
  from: string;
  through: string;
  limit?: number;
  exceptions?: Record<string, { startDate: string; cancelled?: boolean }>;
}): RecurrenceOccurrence[] {
  if (!validDate(input.startDate) || !validDate(input.from) || !validDate(input.through) || input.through < input.from || !validateRecurrenceRule(input.rule)) return [];
  const limit = Math.max(1, Math.min(input.limit ?? 1000, 1000));
  const rows: RecurrenceOccurrence[] = [];
  const add = (originalDate: string, startDate: string) => rows.push({
    identity: `${input.seriesId}:${originalDate}`, seriesId: input.seriesId, originalDate, startDate,
  });
  // Check moved-in dates individually so one distant exception cannot widen the scan.
  for (const [original, change] of Object.entries(input.exceptions ?? {})) {
    if (change.cancelled || change.startDate < input.from || change.startDate > input.through ||
        !validDate(original) || (original >= input.from && original <= input.through)) continue;
    if (!scheduledDates(input.startDate, input.rule, input.segments, original, original).next().done)
      add(original, change.startDate);
  }
  let visible = 0;
  for (const original of scheduledDates(input.startDate, input.rule, input.segments, input.from, input.through)) {
    const change = input.exceptions?.[original];
    const date = change?.startDate ?? original;
    if (change?.cancelled || date < input.from || date > input.through) continue;
    add(original, date);
    if (++visible >= limit) break;
  }
  return rows.sort((a, b) => a.originalDate.localeCompare(b.originalDate)).slice(0, limit);
}
