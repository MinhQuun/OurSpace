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

function candidateAtIndex(start: string, rule: RecurrenceRule, index: number): string | null {
  const origin = parts(start);
  const step = rule.interval * index;
  const frequency = rule.frequency === "custom" ? rule.unit : {
    daily: "day", weekly: "week", monthly: "month", yearly: "year",
  }[rule.frequency];
  if (!frequency) return null;
  if (frequency === "day") return dateAt(origin.year, origin.month - 1, origin.day + step);
  if (frequency === "week") {
    const days = [...new Set(rule.weekdays?.length ? rule.weekdays : [weekday(start)])].sort((a, b) => a - b);
    const startWeek = Date.parse(`${start}T00:00:00Z`) - weekday(start) * DAY_MS;
    const matches = days.map((day) => new Date(startWeek + (step * 7 + day) * DAY_MS).toISOString().slice(0, 10));
    return matches[0] ?? null;
  }
  if (frequency === "month") {
    const absoluteMonth = origin.year * 12 + origin.month - 1 + step;
    return monthOccurrence(Math.floor(absoluteMonth / 12), absoluteMonth % 12, rule, origin.day);
  }
  if (frequency === "year") {
    const year = origin.year + step;
    return monthOccurrence(year, origin.month - 1, rule, origin.day);
  }
  return null;
}

function occurrenceDates(start: string, rule: RecurrenceRule, through: string) {
  const output: string[] = [];
  const frequency = rule.frequency === "custom" ? rule.unit : {
    daily: "day", weekly: "week", monthly: "month", yearly: "year",
  }[rule.frequency];
  const startWeekday = weekday(start);
  const weeklyDays = [...new Set(rule.weekdays?.length ? rule.weekdays : [startWeekday])].sort((a, b) => a - b);
  const startWeek = Date.parse(`${start}T00:00:00Z`) - startWeekday * DAY_MS;
  const maxIterations = 200_000;
  for (let index = 0; index < maxIterations; index += 1) {
    let candidate: string | null;
    if (frequency === "week") {
      const weeks = Math.floor(daysBetween(start, through) / 7) + 2;
      const firstWeek = Math.floor(index / weeklyDays.length);
      if (firstWeek >= weeks) break;
      const day = weeklyDays[index % weeklyDays.length];
      candidate = new Date(startWeek + (firstWeek * rule.interval * 7 + day) * DAY_MS).toISOString().slice(0, 10);
      if (candidate < start) continue;
    } else {
      candidate = candidateAtIndex(start, rule, index);
      if (!candidate) continue;
    }
    if (candidate > through || (rule.endDate && candidate > rule.endDate)) break;
    output.push(candidate);
    if (rule.count !== undefined && output.length >= rule.count) break;
  }
  return output;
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

export function expandRecurrence(input: {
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
  // A moved occurrence keeps the original recurrence identity, even before the series start.
  let lastOriginal = input.through;
  for (const [original, change] of Object.entries(input.exceptions ?? {})) {
    if (!change.cancelled && change.startDate >= input.from && change.startDate <= input.through &&
        original > lastOriginal && validDate(original)) lastOriginal = original;
  }
  const candidates = occurrenceDates(input.startDate, input.rule, lastOriginal);
  return candidates.flatMap((originalDate) => {
    const exception = input.exceptions?.[originalDate];
    if (exception?.cancelled) return [];
    const startDate = exception?.startDate ?? originalDate;
    if (startDate < input.from || startDate > input.through) return [];
    return [{
      identity: `${input.seriesId}:${originalDate}`,
      seriesId: input.seriesId,
      originalDate,
      startDate,
    }];
  }).slice(0, limit);
}
