export class InvalidCalendarTimeError extends Error {
  constructor() {
    super("Invalid calendar time");
    this.name = "InvalidCalendarTimeError";
  }
}

type LocalDateTime = {
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
  second: number;
};

function parseLocalDateTime(value: string): LocalDateTime {
  const match = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$/.exec(value);
  if (!match) throw new InvalidCalendarTimeError();
  const [, year, month, day, hour, minute] = match;
  const parts = {
    year: Number(year),
    month: Number(month),
    day: Number(day),
    hour: Number(hour),
    minute: Number(minute),
    second: 0,
  };
  const check = new Date(
    Date.UTC(parts.year, parts.month - 1, parts.day, parts.hour, parts.minute),
  );
  if (
    check.getUTCFullYear() !== parts.year ||
    check.getUTCMonth() + 1 !== parts.month ||
    check.getUTCDate() !== parts.day ||
    parts.hour > 23 ||
    parts.minute > 59
  )
    throw new InvalidCalendarTimeError();
  return parts;
}

function localParts(
  epochMilliseconds: number,
  timeZone: string,
): LocalDateTime {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hourCycle: "h23",
  }).formatToParts(epochMilliseconds);
  const values = Object.fromEntries(
    parts.map((part) => [part.type, part.value]),
  );
  return {
    year: Number(values.year),
    month: Number(values.month),
    day: Number(values.day),
    hour: Number(values.hour),
    minute: Number(values.minute),
    second: Number(values.second),
  };
}

function sameLocalTime(left: LocalDateTime, right: LocalDateTime) {
  return (
    left.year === right.year &&
    left.month === right.month &&
    left.day === right.day &&
    left.hour === right.hour &&
    left.minute === right.minute &&
    left.second === right.second
  );
}

function offsetAt(epochMilliseconds: number, timeZone: string) {
  const roundedMilliseconds = Math.floor(epochMilliseconds / 1000) * 1000;
  const local = localParts(roundedMilliseconds, timeZone);
  const localAsUtc = Date.UTC(
    local.year,
    local.month - 1,
    local.day,
    local.hour,
    local.minute,
    local.second,
  );
  return (localAsUtc - roundedMilliseconds) / 60_000;
}

export function possibleOffsetMinutes(localDateTime: string, timeZone: string) {
  const local = parseLocalDateTime(localDateTime);
  if (typeof timeZone !== "string" || !timeZone || timeZone.length > 100)
    throw new InvalidCalendarTimeError();
  try {
    new Intl.DateTimeFormat("en-CA", { timeZone });
  } catch {
    throw new InvalidCalendarTimeError();
  }

  const localAsUtc = Date.UTC(
    local.year,
    local.month - 1,
    local.day,
    local.hour,
    local.minute,
  );
  const possibleOffsets = new Set<number>();
  for (let delta = -36; delta <= 36; delta += 6) {
    possibleOffsets.add(
      offsetAt(localAsUtc + delta * 60 * 60 * 1000, timeZone),
    );
  }
  return [...possibleOffsets]
    .map((offsetMinutes) => ({
      offsetMinutes,
      epochMilliseconds: localAsUtc - offsetMinutes * 60_000,
    }))
    .filter((candidate) =>
      sameLocalTime(localParts(candidate.epochMilliseconds, timeZone), local),
    )
    .sort((left, right) => left.epochMilliseconds - right.epochMilliseconds)
    .map((candidate) => candidate.offsetMinutes);
}

export function resolveLocalDateTime(
  localDateTime: string,
  timeZone: string,
  selectedOffsetMinutes?: number,
) {
  const local = parseLocalDateTime(localDateTime);
  if (
    selectedOffsetMinutes !== undefined &&
    (!Number.isInteger(selectedOffsetMinutes) ||
      selectedOffsetMinutes < -840 ||
      selectedOffsetMinutes > 840)
  )
    throw new InvalidCalendarTimeError();
  const offsets = possibleOffsetMinutes(localDateTime, timeZone);
  if (offsets.length === 0) throw new InvalidCalendarTimeError();
  if (offsets.length > 1 && selectedOffsetMinutes === undefined)
    throw new InvalidCalendarTimeError();
  const offsetMinutes =
    selectedOffsetMinutes === undefined ? offsets[0] : selectedOffsetMinutes;
  if (!offsets.includes(offsetMinutes)) throw new InvalidCalendarTimeError();
  const localAsUtc = Date.UTC(
    local.year,
    local.month - 1,
    local.day,
    local.hour,
    local.minute,
  );
  const epochMilliseconds = localAsUtc - offsetMinutes * 60_000;

  const year = String(local.year).padStart(4, "0");
  const month = String(local.month).padStart(2, "0");
  const day = String(local.day).padStart(2, "0");
  const hour = String(local.hour).padStart(2, "0");
  const minute = String(local.minute).padStart(2, "0");
  return {
    local: `${year}-${month}-${day}T${hour}:${minute}:00`,
    timeZone,
    offsetMinutes,
    instant: new Date(epochMilliseconds).toISOString(),
  };
}

export type CalendarTimingInput =
  | { kind: "all_day"; startDate: string; endDate?: string }
  | {
      kind: "timed";
      startLocal: string;
      endLocal?: string;
      timeZone: string;
      startOffsetMinutes?: number;
      endOffsetMinutes?: number;
    };

export type CalendarScheduleTuple = [
  boolean,
  string,
  string | null,
  string | null,
  string | null,
  string | null,
  number | null,
  string | null,
  string | null,
  number | null,
];

function validDate(value: unknown): value is string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value))
    return false;
  const date = new Date(value + "T00:00:00.000Z");
  return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value;
}

function onlyKeys(value: object, keys: string[]) {
  return Object.keys(value).every((key) => keys.includes(key));
}

export function scheduleFromTiming(input: unknown): CalendarScheduleTuple {
  if (!input || typeof input !== "object" || Array.isArray(input))
    throw new InvalidCalendarTimeError();
  const timing = input as Record<string, unknown>;
  if (timing.kind === "all_day") {
    if (
      !onlyKeys(timing, ["kind", "startDate", "endDate"]) ||
      !validDate(timing.startDate) ||
      (timing.endDate !== undefined &&
        (!validDate(timing.endDate) || timing.endDate < timing.startDate))
    )
      throw new InvalidCalendarTimeError();
    return [
      true,
      timing.startDate,
      timing.endDate ?? null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
    ];
  }
  if (timing.kind === "timed") {
    if (
      !onlyKeys(timing, [
        "kind",
        "startLocal",
        "endLocal",
        "timeZone",
        "startOffsetMinutes",
        "endOffsetMinutes",
      ]) ||
      typeof timing.startLocal !== "string" ||
      typeof timing.timeZone !== "string" ||
      (timing.endOffsetMinutes !== undefined &&
        timing.endLocal === undefined) ||
      (timing.endLocal !== undefined &&
        typeof timing.endLocal !== "string") ||
      (timing.startOffsetMinutes !== undefined &&
        typeof timing.startOffsetMinutes !== "number") ||
      (timing.endOffsetMinutes !== undefined &&
        typeof timing.endOffsetMinutes !== "number")
    )
      throw new InvalidCalendarTimeError();
    try {
      const start = resolveLocalDateTime(
        timing.startLocal,
        timing.timeZone,
        timing.startOffsetMinutes,
      );
      const end =
        timing.endLocal === undefined
          ? null
          : resolveLocalDateTime(
              timing.endLocal,
              timing.timeZone,
              timing.endOffsetMinutes,
            );
      if (end && Date.parse(end.instant) <= Date.parse(start.instant))
        throw new InvalidCalendarTimeError();
      return [
        false,
        start.local.slice(0, 10),
        null,
        timing.timeZone,
        start.local,
        start.instant,
        start.offsetMinutes,
        end?.local ?? null,
        end?.instant ?? null,
        end?.offsetMinutes ?? null,
      ];
    } catch {
      throw new InvalidCalendarTimeError();
    }
  }
  throw new InvalidCalendarTimeError();
}
