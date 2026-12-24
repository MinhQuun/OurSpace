import "server-only";
import { upcomingEvents, upcomingAnniversaries, addDays } from "./features/upcoming/upcoming";
import { displayDate } from "./features/display/display";
import { searchCalendar, validFilters, type SearchContext } from "./features/search/calendar-search";
import { createHash } from "node:crypto";
import {
  DatabaseUnavailableError,
  type createDatabase,
} from "@/server/shared/database.server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { InvalidCalendarTimeError, resolveLocalDateTime } from "./time";
import { projectTime } from "./features/recurrence/preview";
import { expandRecurrence, validateRecurrenceRule, validReplacement, type RuleSegment, type RecurrenceRule } from "./features/recurrence/recurrence";

type OccurrenceClock = { start: string; end: string | null };

function isClock(value: unknown): value is OccurrenceClock {
  const clock = (text: unknown) => typeof text === "string" && /^([01]\d|2[0-3]):[0-5]\d$/.test(text);
  return object(value) && onlyKeys(value, ["start", "end"]) &&
    clock(value.start) && (value.end === null || clock(value.end));
}

function atClock(local: string, time?: string | null) {
  return time ? local.slice(0, 10) + "T" + time : local;
}

function originalOffsets(event: CalendarEvent, original: string, clock?: OccurrenceClock | null) {
  if (original !== event.start_date) return undefined;
  return {
    start: !clock || clock.start === event.start_local?.slice(11, 16) ? event.start_offset_minutes : null,
    end: !clock || clock.end === event.end_local?.slice(11, 16) ? event.end_offset_minutes : null,
  };
}

export type CalendarEvent = {
  location?: string | null;
  shared?: boolean;
  id: string;
  title: string;
  category: string;
  description: string | null;
  status: string;
  is_all_day: boolean;
  start_date: string;
  end_date: string | null;
  time_zone: string | null;
  start_local: string | null;
  start_at: Date | null;
  start_offset_minutes: number | null;
  end_local: string | null;
  end_at: Date | null;
  end_offset_minutes: number | null;
  created_at: Date;
  updated_at: Date;
  version: string;
  occurrence_id?: string;
  original_start_date?: string;
  series_id?: string;
};

export type CalendarEventAttendee = {
  participant_id: string;
  display_name: string | null;
  response: "going" | "maybe" | "not_going" | "no_response";
  responded_at: Date | null;
  is_self: boolean;
  is_owner: boolean;
};

export type CalendarSourceSchedule = {
  is_all_day: boolean;
  start_date: string;
  end_date: string | null;
  time_zone: string | null;
  start_local: string | null;
  start_at: string | null;
  start_offset_minutes: number | null;
  end_local: string | null;
  end_at: string | null;
  end_offset_minutes: number | null;
};

export type CalendarSourceReview = {
  state: "linked" | "pending_sync" | "conflict";
  link_version: number;
  event_version: number;
  source_version: number;
  last_confirmed_event_version: number | null;
  last_confirmed_source_version: number | null;
  proposal: CalendarSourceSchedule | null;
  proposal_stale: boolean;
  can_propose: boolean;
  can_resolve: boolean;
};

export type CalendarEventSourceLink = {
  link_id: string;
  source_module: "M01" | "M03" | "M04";
  scope: "event" | "series" | "occurrence";
  occurrence_key: string | null;
  state: "linked" | "pending_sync" | "conflict";
  can_unlink: boolean;
  version: string;
  review: CalendarSourceReview | null;
};

export type CalendarHistoryItem = {
  kind: "event" | "permission" | "series" | "source" | "attendance";
  revision: number | null;
  actor_role: "self" | "owner" | "partner";
  action: string;
  occurred_at: string;
  changed_fields: string[];
  scope: string | null;
  occurrence_date: string | null;
};

export type CalendarEventDetail = CalendarEvent & {
  attendees: CalendarEventAttendee[];
  is_owner: boolean;
  can_manage: boolean;
  invitation_options: Array<{ participant_id: string; is_self: boolean }>;
  recurrence_rule?: RecurrenceRule;
  series_start?: string;
  series_start_local?: string | null;
  series_end_local?: string | null;
  series_offsets?: { start: number | null; end: number | null };
  rule_segments?: RuleSegment[];
  occurrence_impact?: Record<"this_occurrence" | "this_and_following" | "entire_series", {
    scope: string;
    originalDate: string;
    eventVersion: string;
    seriesVersion: string;
    moved: number;
    cancelled: number;
    edited: number;
    reminders: number;
    plans: number;
    activities: number;
    references: number;
  }>;
  source_links: CalendarEventSourceLink[];
};

export type Anniversary = {
  id: string;
  name: string;
  anniversary_type: string;
  original_date: string;
  reference_timezone: string;
  yearly: boolean;
  feb_29_policy: "feb_28" | "mar_1";
  counter_mode: "elapsed" | "ordinal";
  local_today: string;
  days_elapsed: number;
  reminder_days: number[];
  reminder_revision: string;
  created_at: Date;
  updated_at: Date;
  version: string;
};

const uuid = (value: unknown): value is string =>
  typeof value === "string" &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);

function sessionDigest(session: string) {
  if (
    !/^[A-Za-z0-9_-]{43}$/.test(session) ||
    Buffer.from(session, "base64url").toString("base64url") !== session
  )
    throw new AuthProviderError("denied");
  return createHash("sha256").update(session).digest("hex");
}

function validDate(value: unknown): value is string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value))
    return false;
  if (Number(value.slice(0, 4)) < 1) return false;
  const date = new Date(`${value}T00:00:00.000Z`);
  return Number.isFinite(date.valueOf()) && date.toISOString().slice(0, 10) === value;
}

function object(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

function onlyKeys(value: Record<string, unknown>, keys: string[]) {
  return Object.keys(value).every((key) => keys.includes(key));
}

type EventTimingParameters = [
  boolean, string, string | null, string | null, string | null, string | null,
  number | null, string | null, string | null, number | null,
];

function parseEventTiming(timing: unknown): EventTimingParameters {
  if (!object(timing)) throw new AuthProviderError("invalid_input");
  if (timing.kind === "all_day") {
    if (!onlyKeys(timing, ["kind", "startDate", "endDate"]) ||
      !validDate(timing.startDate) ||
      (timing.endDate !== undefined && (!validDate(timing.endDate) || timing.endDate < timing.startDate)))
      throw new AuthProviderError("invalid_input");
    return [true, timing.startDate, timing.endDate ?? null, null, null, null, null, null, null, null];
  }
  if (timing.kind === "timed") {
    if (!onlyKeys(timing, ["kind", "startLocal", "endLocal", "timeZone", "startOffsetMinutes", "endOffsetMinutes"]) ||
      typeof timing.startLocal !== "string" || typeof timing.timeZone !== "string" ||
      (timing.endOffsetMinutes !== undefined && timing.endLocal === undefined) ||
      (timing.endLocal !== undefined && typeof timing.endLocal !== "string") ||
      (timing.startOffsetMinutes !== undefined && typeof timing.startOffsetMinutes !== "number") ||
      (timing.endOffsetMinutes !== undefined && typeof timing.endOffsetMinutes !== "number"))
      throw new AuthProviderError("invalid_input");
    try {
      const start = resolveLocalDateTime(timing.startLocal, timing.timeZone, timing.startOffsetMinutes);
      const end = timing.endLocal === undefined ? null :
        resolveLocalDateTime(timing.endLocal, timing.timeZone, timing.endOffsetMinutes);
      if (end && Date.parse(end.instant) <= Date.parse(start.instant))
        throw new InvalidCalendarTimeError();
      return [
        false, start.local.slice(0, 10), null, timing.timeZone, start.local, start.instant,
        start.offsetMinutes, end?.local ?? null, end?.instant ?? null, end?.offsetMinutes ?? null,
      ];
    } catch {
      throw new AuthProviderError("invalid_input");
    }
  }
  throw new AuthProviderError("invalid_input");
}

function decodeSourceProposal(value: unknown): CalendarSourceSchedule | null {
  if (!Array.isArray(value) || value.length !== 10) return null;
  const nullableNumber = (item: unknown) => item === null || item === undefined ? null : Number(item);
  return {
    is_all_day: Boolean(value[0]),
    start_date: String(value[1]),
    end_date: value[2] == null ? null : String(value[2]),
    time_zone: value[3] == null ? null : String(value[3]),
    start_local: value[4] == null ? null : String(value[4]),
    start_at: value[5] == null ? null : String(value[5]),
    start_offset_minutes: nullableNumber(value[6]),
    end_local: value[7] == null ? null : String(value[7]),
    end_at: value[8] == null ? null : String(value[8]),
    end_offset_minutes: nullableNumber(value[9]),
  };
}

function decodeSourceReview(value: unknown): CalendarSourceReview | null {
  if (!object(value)) return null;
  const nullableNumber = (item: unknown) => item === null || item === undefined ? null : Number(item);
  return {
    state: value.state as CalendarSourceReview["state"],
    link_version: Number(value.linkVersion),
    event_version: Number(value.eventVersion),
    source_version: Number(value.sourceVersion),
    last_confirmed_event_version: nullableNumber(value.lastConfirmedEventVersion),
    last_confirmed_source_version: nullableNumber(value.lastConfirmedSourceVersion),
    proposal: decodeSourceProposal(value.proposal),
    proposal_stale: value.proposalStale === true,
    can_propose: value.canPropose === true,
    can_resolve: value.canResolve === true,
  };
}

function mapCalendarError(error: unknown): never {
  if (error instanceof AuthProviderError) throw error;
  if (error instanceof DatabaseUnavailableError)
    throw new AuthProviderError(error.reason);
  if (error instanceof InvalidCalendarTimeError)
    throw new AuthProviderError("invalid_input");
  const code = (error as { code?: string } | null)?.code;
  if (code === "22023") throw new AuthProviderError("invalid_input");
  if (code === "42501") throw new AuthProviderError("denied");
  if (code === "23505" || code === "40001")
    throw new AuthProviderError("conflict");
  throw error;
}

export class CoupleCalendarService {
  constructor(private readonly db: ReturnType<typeof createDatabase>) {}

  async anniversaries(session: string): Promise<Anniversary[]> {
    const result = await this.db.query<Anniversary>(
      `SELECT id,name,anniversary_type,original_date::text,reference_timezone,yearly,
        feb_29_policy,counter_mode,local_today::text,days_elapsed,created_at,updated_at,version
        ,coalesce(m.days_before,'{}'::integer[]) AS reminder_days,
        coalesce(m.revision,0)::text AS reminder_revision
        FROM app_internal.list_anniversaries($1) a
        LEFT JOIN app_internal.my_anniversary_reminders($1) m ON m.anniversary_id=a.id`,
      [sessionDigest(session)],
    );
    return result.rows;
  }

  async anniversaryDetail(session: string, anniversaryId: string): Promise<Anniversary> {
    if (!uuid(anniversaryId)) throw new AuthProviderError("invalid_input");
    const item = (await this.anniversaries(session)).find(
      (anniversary) => anniversary.id === anniversaryId,
    );
    if (!item) throw new AuthProviderError("denied");
    return item;
  }

  async createAnniversary(session: string, input: unknown): Promise<{ id: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !object(input) ||
      !onlyKeys(input, [
        "commandId",
        "name",
        "type",
        "originalDate",
        "referenceTimezone",
        "yearly",
        "feb29Policy",
        "counterMode",
      ]) ||
      !uuid(input.commandId) ||
      typeof input.name !== "string" ||
      !input.name.trim() ||
      Array.from(input.name.trim()).length > 120 ||
      typeof input.type !== "string" ||
      !input.type.trim() ||
      Array.from(input.type.trim()).length > 60 ||
      !validDate(input.originalDate) ||
      typeof input.referenceTimezone !== "string" ||
      typeof input.yearly !== "boolean" ||
      !["feb_28", "mar_1"].includes(input.feb29Policy as string) ||
      !["elapsed", "ordinal"].includes(input.counterMode as string)
    )
      throw new AuthProviderError("invalid_input");

    try {
      new Intl.DateTimeFormat("en", { timeZone: input.referenceTimezone });
    } catch (error) {
      if (error instanceof RangeError) throw new AuthProviderError("invalid_input");
      throw error;
    }

    try {
      const result = await this.db.query<{ id: string }>(
        `SELECT app_internal.register_anniversary(
          $1,$2,$3,$4,$5::date,$6,$7,$8,$9
        ) AS id`,
        [
          tokenHash,
          input.commandId,
          input.name.trim(),
          input.type.trim(),
          input.originalDate,
          input.referenceTimezone,
          input.yearly,
          input.feb29Policy,
          input.counterMode,
        ],
      );
      if (!result.rows[0]?.id) throw new AuthProviderError("unavailable");
      return result.rows[0];
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async setAnniversaryReminders(session: string, id: string, input: unknown) {
    if (!uuid(id) || !object(input) || !onlyKeys(input, ["commandId", "revision", "days"]) ||
        !uuid(input.commandId) || typeof input.revision !== "number" ||
        !Number.isSafeInteger(input.revision) || input.revision < 0 ||
        !Array.isArray(input.days) || input.days.length > 3 ||
        new Set(input.days).size !== input.days.length ||
        input.days.some((day) => ![0,1,7].includes(day)))
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ saved: boolean }>(
        "SELECT app_internal.set_anniversary_reminders($1,$2,$3,$4,$5::integer[]) AS saved",
        [sessionDigest(session), input.commandId, id, input.revision, input.days],
      );
      if (!result.rows[0]?.saved) throw new AuthProviderError("denied");
      return result.rows[0];
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async updateAnniversaryOriginalDate(
    session: string,
    anniversaryId: string,
    input: unknown,
  ): Promise<{ version: number }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(anniversaryId) ||
      !object(input) ||
      !onlyKeys(input, ["commandId", "expectedVersion", "originalDate"]) ||
      !uuid(input.commandId) ||
      typeof input.expectedVersion !== "number" ||
      !Number.isSafeInteger(input.expectedVersion) ||
      input.expectedVersion < 1 ||
      !validDate(input.originalDate)
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ version: string | number }>(
        `SELECT app_internal.update_anniversary_original_date(
          $1,$2,$3,$4,$5::date
        ) AS version`,
        [tokenHash, input.commandId, anniversaryId, input.expectedVersion, input.originalDate],
      );
      if (!result.rows[0]?.version) throw new AuthProviderError("denied");
      return { version: Number(result.rows[0].version) };
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async create(session: string, input: unknown): Promise<{ id: string }> {
    const tokenHash = sessionDigest(session);
    if (
      !object(input) ||
      !onlyKeys(input, [
        "commandId",
        "title",
        "category",
        "location",
        "description",
        "status",
        "timing",
        "source",
        "recurrenceRule",
      ]) ||
      !uuid(input.commandId) ||
      typeof input.title !== "string" ||
      !input.title.trim() ||
      ![
        "couple_date",
        "anniversary",
        "birthday",
        "trip",
        "personal",
        "appointment",
        "custom",
      ].includes(input.category as string) ||
      (input.description !== undefined &&
        input.description !== null &&
        typeof input.description !== "string") ||
      (input.location != null && (typeof input.location !== "string" || input.location.length > 300)) ||
      (input.status !== undefined &&
        !["tentative", "confirmed", "completed", "cancelled"].includes(
          input.status as string,
        )) ||
      (input.recurrenceRule !== undefined &&
        !validateRecurrenceRule(input.recurrenceRule)) ||
      !object(input.timing)
    )
      throw new AuthProviderError("invalid_input");

    const timing = input.timing;
    if (input.recurrenceRule && timing.kind === "timed") {
      const rule = input.recurrenceRule as RecurrenceRule;
      if (!rule.dstGapPolicy || !rule.dstFoldPolicy)
        throw new AuthProviderError("invalid_input");
    }
    let parameters: [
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

    if (timing.kind === "all_day") {
      if (
        !onlyKeys(timing, ["kind", "startDate", "endDate"]) ||
        !validDate(timing.startDate) ||
        (timing.endDate !== undefined &&
          (!validDate(timing.endDate) || timing.endDate < timing.startDate))
      )
        throw new AuthProviderError("invalid_input");
      parameters = [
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
    } else if (timing.kind === "timed") {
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
        throw new AuthProviderError("invalid_input");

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
        parameters = [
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
        throw new AuthProviderError("invalid_input");
      }
    } else {
      throw new AuthProviderError("invalid_input");
    }

    const source = input.source;
    if (source !== undefined) {
      if (!object(source) || !onlyKeys(source, ["resourceId", "version"]) ||
        !uuid(source.resourceId) || typeof source.version !== "number" ||
        !Number.isSafeInteger(source.version) || source.version < 1 ||
        input.recurrenceRule !== undefined ||
        (input.status !== undefined && input.status !== "confirmed" && input.status !== "tentative"))
        throw new AuthProviderError("invalid_input");
      try {
        const result = await this.db.query<{ id: string }>(
          "SELECT app_internal.add_calendar_source_event($1,$2,$3,$4,$5,$6,$7,$8,$9::jsonb,$10) AS id",
          [tokenHash, input.commandId, source.resourceId, source.version, input.title.trim(),
            input.category, input.description ?? null, input.status ?? "tentative",
            JSON.stringify(parameters), (input.location as string | null)?.trim() || null],
        );
        if (!result.rows[0]?.id) throw new AuthProviderError("denied");
        return { id: result.rows[0].id };
      } catch (error) {
        mapCalendarError(error);
      }
    }

    const recurrence = input.recurrenceRule as RecurrenceRule | undefined;
    if (recurrence?.endDate && recurrence.endDate < parameters[1])
      throw new AuthProviderError("invalid_input");

    try {
      const result = await this.db.query<{ id: string }>(
        `SELECT app_internal.register_calendar_event_with_recurrence(
          $1,$2,$3,$4,$5,$6,$7,$8::date,$9::date,$10,
          $11::timestamp without time zone,$12::timestamptz,$13::smallint,
          $14::timestamp without time zone,$15::timestamptz,$16::smallint,$17::jsonb,$18::text
        ) AS id`,
        [
          tokenHash,
          input.commandId,
          input.title.trim(),
          input.category,
          input.description ?? null,
          input.status ?? "tentative",
          ...parameters,
          input.recurrenceRule ? JSON.stringify(input.recurrenceRule) : null,
          (input.location as string | null)?.trim() || null,
        ],
      );
      if (!result.rows[0]?.id) throw new AuthProviderError("denied");
      return { id: result.rows[0].id };
    } catch (error) {
      mapCalendarError(error);
    }
  }


  async editEvent(session: string, eventId: string, input: unknown): Promise<{ version: number }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(eventId) ||
      !object(input) ||
      !onlyKeys(input, ["commandId", "expectedVersion", "title", "category", "description", "timing", "location", "status"]) ||
      (input.location != null && (typeof input.location !== "string" || input.location.length > 300)) ||
      (input.status !== undefined && !["tentative", "confirmed", "completed"].includes(input.status as string)) ||
      !uuid(input.commandId) ||
      typeof input.expectedVersion !== "number" ||
      !Number.isSafeInteger(input.expectedVersion) ||
      input.expectedVersion < 1 ||
      typeof input.title !== "string" ||
      !input.title.trim() ||
      !["couple_date", "anniversary", "birthday", "trip", "personal", "appointment", "custom"].includes(input.category as string) ||
      (input.description !== undefined && input.description !== null && typeof input.description !== "string") ||
      !object(input.timing)
    ) throw new AuthProviderError("invalid_input");

    const parameters = parseEventTiming(input.timing);
    try {
      const result = await this.db.query<{ version: string | number }>(
        `SELECT app_internal.edit_calendar_event(
          $1,$2,$3,$4,$5,$6,$7,$8,$9::date,$10::date,$11,
          $12::timestamp without time zone,$13::timestamptz,$14::smallint,
          $15::timestamp without time zone,$16::timestamptz,$17::smallint,$18::jsonb
        ) AS version`,
        [tokenHash, input.commandId, eventId, input.expectedVersion, input.title.trim(), input.category,
          input.description ?? null, ...parameters, JSON.stringify({ location: input.location, status: input.status })],
      );
      if (!result.rows[0]?.version) throw new AuthProviderError("denied");
      return { version: Number(result.rows[0].version) };
    } catch (error) {
      mapCalendarError(error);
    }
  }
async cancelEvent(session: string, eventId: string, input: unknown): Promise<{ version: number }> {
    if (!uuid(eventId) || !object(input) || !onlyKeys(input, ["commandId", "expectedVersion", "scope", "confirmed"]) ||
      !uuid(input.commandId) || typeof input.expectedVersion !== "number" || !Number.isSafeInteger(input.expectedVersion) ||
      input.expectedVersion < 1 || input.scope !== "event" || input.confirmed !== true)
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ version: string | number }>(
        "SELECT app_internal.cancel_calendar_event($1,$2,$3,$4,$5,$6) AS version",
        [sessionDigest(session), input.commandId, eventId, input.expectedVersion, input.scope, input.confirmed],
      );
      if (!result.rows[0]?.version) throw new AuthProviderError("denied");
      return { version: Number(result.rows[0].version) };
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async trashEvent(session: string, eventId: string, input: unknown): Promise<{ itemId: string }> {
    if (!uuid(eventId) || !object(input) ||
      !onlyKeys(input, ["commandId", "expectedVersion", "scope", "confirmed"]) ||
      !uuid(input.commandId) || typeof input.expectedVersion !== "number" ||
      !Number.isSafeInteger(input.expectedVersion) || input.expectedVersion < 1 ||
      !["event", "series"].includes(input.scope as string) || input.confirmed !== true)
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ item_id: string }>(
        "SELECT app_internal.trash_calendar_event($1,$2,$3,$4,$5,$6) AS item_id",
        [sessionDigest(session), input.commandId, eventId, input.expectedVersion, input.scope, input.confirmed],
      );
      if (!result.rows[0]?.item_id) throw new AuthProviderError("denied");
      return { itemId: result.rows[0].item_id };
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async calendarPreferences(session: string, input?: unknown) {
    try {
      const hash = sessionDigest(session);
      if (input === undefined) {
        const result = await this.db.query("SELECT * FROM app_internal.read_calendar_preferences($1)", [hash]);
        if (!result.rows[0]) throw new AuthProviderError("denied");
        return result.rows[0];
      }
      if (!object(input) || !onlyKeys(input, ["commandId","version","weekStart","defaultView","showPersonal","showShared","showCounter","defaultReminderOffsets"]) ||
        !uuid(input.commandId) || !Number.isSafeInteger(Number(input.version)) || Number(input.version)<0 ||
        !["monday","sunday"].includes(String(input.weekStart)) ||
        !["month","week","day","agenda"].includes(String(input.defaultView)) ||
        typeof input.showPersonal!=="boolean" || typeof input.showShared!=="boolean" || typeof input.showCounter!=="boolean" ||
        !Array.isArray(input.defaultReminderOffsets) || input.defaultReminderOffsets.length>4 ||
        input.defaultReminderOffsets.some((n)=>![0,10,30,60,1440].includes(n))) throw new AuthProviderError("invalid_input");
      const result=await this.db.query("SELECT app_internal.update_calendar_preferences($1,$2,$3,$4,$5,$6,$7,$8,$9) AS version",
        [hash,input.commandId,input.version,input.weekStart,input.defaultView,input.showPersonal,input.showShared,input.showCounter,input.defaultReminderOffsets]);
      return {version: Number(result.rows[0]?.version)};
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async upcoming(session: string) {
    const hash = sessionDigest(session);
    try {
      return await this.db.transaction(async (client) => {
        await client.query("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY");
        const snapshot = new CoupleCalendarService({
          ...this.db, query: (text, values) => client.query(text, values),
        });
        const { rows: [preferences] } = await client.query<{ timezone: string; now: Date }>(
          "SELECT timezone, current_timestamp AS now FROM app_internal.read_personal_preferences($1)", [hash],
        );
        if (!preferences) throw new AuthProviderError("denied");
        const { timezone, now } = preferences;
        const today = displayDate(now, timezone);
        const rows = await snapshot.list(session, addDays(today, -2), addDays(today, 31));
        const events = upcomingEvents(rows, now, timezone);
        const anniversaries = upcomingAnniversaries(await snapshot.anniversaries(session));
        const info = await client.query<{ id: string; pending: boolean }>(
          `SELECT d.id, d.attendees @> '[{"is_self":true,"is_owner":false,"response":"no_response"}]'::jsonb AS pending
           FROM unnest($2::uuid[]) AS event(id)
           CROSS JOIN LATERAL app_internal.read_calendar_event_detail($1,event.id) d`,
          [hash, [...new Set(events.map((event) => event.id))]],
        );
        const pending = new Set(info.rows.filter((row) => row.pending).map((row) => row.id));
        const readable = new Set(info.rows.map((row) => row.id));
        const active = events.filter((event) => readable.has(event.id));
        const reminders = await client.query<{ position: number; due: Date }>(
          `SELECT (item.ordinality - 1)::int AS position, r.due_at AS due
           FROM unnest($2::uuid[], $3::date[]) WITH ORDINALITY AS item(id, day, ordinality)
           CROSS JOIN LATERAL app_internal.read_calendar_reminders($1,item.id,item.day) r
           WHERE r.enabled AND r.state IN ('scheduled','deferred') AND r.due_at >= current_timestamp
           ORDER BY r.due_at, item.ordinality`,
          [hash, active.map((event) => event.id), active.map((event) => event.occurrence)],
        );
        return {
          timezone, today, anniversaries,
          events: active.map((row) => ({ ...row, pending: pending.has(row.id) })),
          reminders: reminders.rows.map(({ position, due }) => ({ ...active[position], due: due.toISOString() })),
        };
      });
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async search(session: string, input: unknown) {
    if (!object(input) || !validFilters(input) ||
      !validDate(input.from) || !validDate(input.through) ||
      input.through < input.from || Date.parse(input.through) - Date.parse(input.from) > 366 * 86400000)
      throw new AuthProviderError("invalid_input");
    const hash = sessionDigest(session);
    try {
      return await this.db.transaction(async (client) => {
        await client.query("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY");
        const snapshot = new CoupleCalendarService({
          ...this.db,
          query: (text, values) => client.query(text, values),
        });
        const events = await snapshot.list(session, input.from, input.through);
        const dates = await snapshot.anniversaries(session);
        const ids = [...new Set([...events, ...dates].map((row) => row.id))];
        const context = await client.query<SearchContext>(
          `SELECT id,is_owner,shared,attendees,links,reminder_dates::text[] AS reminder_dates,
             recurrence_rule,series_start::text AS series_start,exceptions,app_internal.calendar_rule_segments($1,id) AS rule_segments
           FROM app_internal.calendar_search_context($1,$2::uuid[],$3::date,$4::date)`,
          [hash, ids, input.from, input.through],
        );
        return searchCalendar(input, events, dates, context.rows);
      });
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async list(session: string, from: string, through: string) {
    const tokenHash = sessionDigest(session);
    if (
      !validDate(from) ||
      !validDate(through) ||
      through < from ||
      Date.parse(`${through}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`) >
        366 * 24 * 60 * 60 * 1000
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<CalendarEvent>(
        `SELECT id,title,category,description,status,is_all_day,
          start_date::text AS start_date,end_date::text AS end_date,time_zone,
          start_local::text AS start_local,start_at,start_offset_minutes,
          end_local::text AS end_local,end_at,end_offset_minutes,created_at,updated_at,version,attr.location,attr.shared
          FROM app_internal.list_calendar_events($1,$2::date,$3::date) e
          CROSS JOIN LATERAL app_internal.calendar_event_attributes($1,e.id) attr`,
        [tokenHash, from, through],
      );
      const recurrence = await this.db.query<{
        event_id: string;
        id: string;
        title: string;
        category: string;
        description: string | null;
        status: string;
        is_all_day: boolean;
        start_date: string;
        end_date: string | null;
        time_zone: string | null;
        start_local: string | null;
        start_at: Date | null;
        start_offset_minutes: number | null;
        end_local: string | null;
        end_at: Date | null;
        end_offset_minutes: number | null;
        created_at: Date;
        updated_at: Date;
        version: string;
        recurrence_rule: RecurrenceRule;
        rule_segments: RuleSegment[];
        exceptions: Record<string, { startDate: string; cancelled?: boolean }>;
      }>(
        "SELECT event_id,id,title,category,description,status,is_all_day,start_date::text AS start_date,end_date::text AS end_date,time_zone,start_local::text AS start_local,start_at,start_offset_minutes,end_local::text AS end_local,end_at,end_offset_minutes,created_at,updated_at,version,recurrence_rule,exceptions,app_internal.calendar_rule_segments($1,e.id) AS rule_segments,attr.location,attr.shared FROM app_internal.list_calendar_event_recurrence($1,$2::date,$3::date) e CROSS JOIN LATERAL app_internal.calendar_event_attributes($1,e.id) attr",
        [tokenHash, from, through],
      );
      const editsResult = await this.db.query<{
        event_id: string;
        scope: "this_occurrence" | "this_and_following" | "entire_series";
        original_date: string;
        changes: Partial<Pick<CalendarEvent, "title" | "category" | "description" | "status">> & { timing?: OccurrenceClock };
        created_at: Date;
      }>(
        `SELECT series.event_id,edit.scope,edit.original_date::text AS original_date,edit.changes,edit.created_at
          FROM unnest($2::uuid[]) AS series(event_id)
          CROSS JOIN LATERAL app_internal.list_calendar_event_occurrence_edits($1,series.event_id,$3::date,$4::date) edit`,
        [tokenHash, recurrence.rows.map((row) => row.event_id), from, through],
      );
      const edits = new Map<string, typeof editsResult.rows>();
      for (const edit of editsResult.rows) edits.set(edit.event_id, [...(edits.get(edit.event_id) ?? []), edit]);
      const rules = new Map(recurrence.rows.map((row) => [row.event_id, row]));
      const events = new Map(result.rows.map((event) => [event.id, event]));
      for (const source of recurrence.rows) {
        if (!events.has(source.event_id)) events.set(source.event_id, source);
      }
      return [...events.values()].flatMap((event) => {
        const series = rules.get(event.id);
        if (!series) return [event];
        // A series starting outside the range can still occupy its first day.
        const lastDay = event.end_date ?? event.end_local?.slice(0,10) ?? event.start_date;
        const durationDays = Math.max(0, (Date.parse(lastDay)-Date.parse(event.start_date))/86_400_000);
        const earliest = new Date(Date.parse(from)-durationDays*86_400_000).toISOString().slice(0,10);
        const occurrences = expandRecurrence({
          seriesId: event.id,
          startDate: event.start_date,
          rule: series.recurrence_rule, segments: series.rule_segments,
          from: earliest,
          through,
          exceptions: series.exceptions,
        });
        return occurrences.flatMap((occurrence) => {
          const dayOffset = Math.round((Date.parse(`${occurrence.startDate}T00:00:00Z`) - Date.parse(`${event.start_date}T00:00:00Z`)) / 86_400_000);
          const endDate = event.end_date
            ? new Date(Date.parse(`${event.end_date}T00:00:00Z`) + dayOffset * 86_400_000).toISOString().slice(0, 10)
            : null;
          const applicableEdits = (edits.get(event.id) ?? [])
            .filter((edit) =>
              edit.scope === "entire_series" ||
              (edit.scope === "this_and_following" && edit.original_date <= occurrence.originalDate) ||
              (edit.scope === "this_occurrence" && edit.original_date === occurrence.originalDate),
            )
            .sort((left, right) => left.created_at.getTime() - right.created_at.getTime());
          const projectedEvent = applicableEdits.reduce(
            (current, { changes: { title, category, description, status } }) => ({
              ...current,
              // Preserve pre-0317 occurrence states without reviving a closed series.
              ...(status && !["cancelled", "completed"].includes(event.status) && { status }),
              ...(title !== undefined && { title }),
              ...(category !== undefined && { category }),
              ...(description !== undefined && { description }),
            }),
            event,
          );
          if (event.is_all_day)
            return [{ ...projectedEvent, start_date: occurrence.startDate, end_date: endDate, occurrence_id: occurrence.identity, original_start_date: occurrence.originalDate, series_id: event.id }];
          if (!event.start_local || !event.time_zone) return [];
          const clock = applicableEdits.findLast(edit => edit.changes.timing)?.changes.timing;
          const timing = projectTime(
            occurrence.startDate, atClock(event.start_local, clock?.start),
            event.end_local && atClock(event.end_local, clock?.end), event.time_zone, series.recurrence_rule,
            originalOffsets(event, occurrence.originalDate, clock),
          );
          if (!timing) return [];
          const { start, end } = timing;
          return [{
            ...projectedEvent,
            start_date: occurrence.startDate,
            start_local: start.local,
            start_at: new Date(start.instant),
            start_offset_minutes: start.offsetMinutes,
            end_local: end?.local ?? null,
            end_at: end ? new Date(end.instant) : null,
            end_offset_minutes: end?.offsetMinutes ?? null,
            occurrence_id: occurrence.identity,
            original_start_date: occurrence.originalDate,
            series_id: event.id,
          }];
        });
      });
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async setOccurrenceException(session: string, eventId: string, input: unknown) {
    const tokenHash = sessionDigest(session);
    if (!uuid(eventId) || !object(input) || !uuid(input.commandId) ||
        typeof input.scope !== "string" ||
        !["this_occurrence", "this_and_following", "entire_series"].includes(input.scope) ||
        !validDate(input.originalDate) ||
        (input.impact !== undefined && !object(input.impact)))
      throw new AuthProviderError("invalid_input");

    if (object(input.changes)) {
      if (
        !onlyKeys(input, ["commandId", "scope", "originalDate", "changes", "impact"]) ||
        !onlyKeys(input.changes, ["title", "category", "description", "timing", "pattern"]) ||
        (input.changes.pattern !== undefined && (input.scope === "this_occurrence" ||
          !validReplacement(input.changes.pattern) || Object.keys(input.changes).length !== 1)) ||
        (input.changes.timing !== undefined && (!isClock(input.changes.timing) || Object.keys(input.changes).length !== 1)) ||
        !Object.keys(input.changes).length ||
        (input.changes.title !== undefined && (typeof input.changes.title !== "string" || input.changes.title.trim().length < 1 || input.changes.title.length > 160)) ||
        (input.changes.category !== undefined && !["couple_date", "anniversary", "birthday", "trip", "personal", "appointment", "custom"].includes(String(input.changes.category))) ||
        (input.changes.description !== undefined && input.changes.description !== null && (typeof input.changes.description !== "string" || input.changes.description.length > 4000))
      ) throw new AuthProviderError("invalid_input");
    } else if (
      !onlyKeys(input, ["commandId", "scope", "originalDate", "overrideStartDate", "cancelled", "impact"]) ||
      (input.overrideStartDate !== undefined && !validDate(input.overrideStartDate)) ||
      typeof input.cancelled !== "boolean" ||
      (input.cancelled && input.overrideStartDate !== undefined) ||
      (!input.cancelled && (input.scope !== "this_occurrence" || input.overrideStartDate === undefined))
    )
      throw new AuthProviderError("invalid_input");
    try {
      const series = await this.db.query<{
        start_date: string;
        recurrence_rule: RecurrenceRule;
        rule_segments: RuleSegment[];
      }>(
        `SELECT start_date::text AS start_date,recurrence_rule,app_internal.calendar_rule_segments($1,event_id) AS rule_segments
          FROM app_internal.list_calendar_event_recurrence($1,$2::date-366,$2::date)
          WHERE event_id=$3`,
        [tokenHash, input.originalDate, eventId],
      );
      const root = series.rows[0];
      if (!root) throw new AuthProviderError("denied");
      const isOccurrence = expandRecurrence({
        seriesId: eventId,
        startDate: root.start_date,
        rule: root.recurrence_rule, segments: root.rule_segments,
        from: input.originalDate,
        through: input.originalDate,
        limit: 1,
      }).some((occurrence) => occurrence.originalDate === input.originalDate);
      // Truncation removes the original date. SQL checks the receipt under lock
      // and rejects any new command past the current boundary.
      const possibleRetry = root.recurrence_rule.endDate !== undefined && input.originalDate > root.recurrence_rule.endDate;
      if (!isOccurrence && !possibleRetry && !root.rule_segments?.length) throw new AuthProviderError("invalid_input");
      const args = [tokenHash, input.commandId, eventId, input.originalDate, input.scope];
      await this.db.query(
        "SELECT app_internal.apply_calendar_occurrence_change($1,$2,$3,$4::date,$5,$6::jsonb,$7::jsonb,$8::date,$9)",
        [...args, isOccurrence ? JSON.stringify(input.impact) ?? null : null, JSON.stringify(input.changes) ?? null,
          input.overrideStartDate ?? null, input.cancelled ?? null],
      );
      return { saved: true };
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async occurrenceDetail(session: string, eventId: string, original: string) {
    if (!validDate(original)) throw new AuthProviderError("invalid_input");
    const root = await this.detail(session, eventId);
    const target = await this.db.query<{ day_key: string; impact: CalendarEventDetail["occurrence_impact"] }>(
      `SELECT day_key,app_internal.calendar_occurrence_impact($1,$2,$3) AS impact
       FROM app_internal.calendar_reminder_target($1,$2,$3)`,
      [sessionDigest(session), eventId, original],
    );
    const day = target.rows[0]?.day_key;
    if (!day) throw new AuthProviderError("denied");
    const occurrence = (await this.list(session, day, day)).find(
      (row) => row.id === eventId && row.original_start_date === original,
    );
    if (!occurrence) throw new AuthProviderError("denied");
    return {
      ...root,
      ...occurrence,
      ...(target.rows[0].impact ? { occurrence_impact: target.rows[0].impact } : {}),
      source_links: root.source_links.filter(
        (link) => link.scope !== "occurrence" || link.occurrence_key === original,
      ),
    };
  }

  async detail(session: string, eventId: string): Promise<CalendarEventDetail> {
    const tokenHash = sessionDigest(session);
    if (!uuid(eventId)) throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<CalendarEventDetail>(
        `SELECT id,title,category,description,status,is_all_day,
          start_date::text AS start_date,end_date::text AS end_date,time_zone,
          start_local::text AS start_local,start_at,start_offset_minutes,
          end_local::text AS end_local,end_at,end_offset_minutes,created_at,updated_at,version,attendees,is_owner,
          app_internal.can_manage_calendar_event($1,$2) AS can_manage,invitation_options,attr.location,attr.shared
          FROM app_internal.read_calendar_event_detail($1,$2) e
          CROSS JOIN LATERAL app_internal.calendar_event_attributes($1,e.id) attr`,
        [tokenHash, eventId],
      );
      const event = result.rows[0];
      if (!event) throw new AuthProviderError("denied");
      const [recurrence, links] = await Promise.all([
        this.db.query<{ recurrence_rule: RecurrenceRule; rule_segments: RuleSegment[] }>(
          "SELECT recurrence_rule,app_internal.calendar_rule_segments($1,$3) AS rule_segments FROM app_internal.list_calendar_event_recurrence($1,$2::date,$2::date) WHERE event_id=$3",
          [tokenHash, event.start_date, event.id],
        ),
        this.db.query<{
          link_id: string;
          source_module: CalendarEventSourceLink["source_module"];
          scope: CalendarEventSourceLink["scope"];
          occurrence_key: string | null;
          state: CalendarEventSourceLink["state"];
          version: string;
          can_unlink: boolean;
          review: unknown;
        }>(
          `SELECT link_id,source_module,scope,occurrence_key::text AS occurrence_key,state,version,
              app_internal.can_unlink_event_source($1,$2,link_id) AS can_unlink,
              app_internal.calendar_source_review($1,$2,link_id) AS review
            FROM app_internal.list_calendar_event_sources($1,$2)`,
          [tokenHash, eventId],
        ),
      ]);
      return {
        ...event,
        source_links: links.rows.map((row) => ({
          link_id: row.link_id,
          source_module: row.source_module,
          scope: row.scope,
          occurrence_key: row.occurrence_key,
          state: row.state,
          version: row.version,
          can_unlink: row.can_unlink,
          review: decodeSourceReview(row.review),
        })),
        ...(recurrence.rows[0] ? { recurrence_rule: recurrence.rows[0].recurrence_rule,
          series_start: event.start_date, rule_segments: recurrence.rows[0].rule_segments,
          series_start_local: event.start_local, series_end_local: event.end_local,
          series_offsets: { start: event.start_offset_minutes, end: event.end_offset_minutes } } : {}),
      };
    } catch (error) {
      mapCalendarError(error);
    }
  }


  async mediaAttachments(session: string, eventId: string) {
    if (!uuid(eventId)) throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        usage_id: string;
        media_id: string;
        variant_id: string | null;
        title: string;
        mime_type: string;
        created_at: Date;
        can_unlink: boolean;
      }>(
        "SELECT * FROM app_internal.list_calendar_event_media($1,$2)",
        [sessionDigest(session), eventId],
      );
      return {
        attachments: result.rows.map((row) => ({
          usageId: row.usage_id,
          mediaId: row.media_id,
          variantId: row.variant_id,
          title: row.title,
          mimeType: row.mime_type,
          createdAt: row.created_at,
          canUnlink: row.can_unlink,
        })),
      };
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async diaryReferences(session: string, eventId: string) {
    if (!uuid(eventId)) throw new AuthProviderError("invalid_input");
    try {
      const hash = sessionDigest(session);
      const [links, choices] = await Promise.all([
        this.db.query<{
          link_id: string;
          entry_id: string;
          title: string | null;
          event_date: string;
          source_version: string;
          link_version: string;
          can_unlink: boolean;
        }>(`SELECT link_id,entry_id,title,event_date::text AS event_date,source_version,link_version,can_unlink
            FROM app_internal.list_calendar_event_diary_links($1,$2)`, [hash, eventId]),
        this.db.query<{
          entry_id: string;
          title: string | null;
          event_date: string;
          source_version: string;
        }>(`SELECT entry_id,title,event_date::text AS event_date,source_version
            FROM app_internal.list_calendar_linkable_diary_entries($1,$2)`, [hash, eventId]),
      ]);
      return {
        links: links.rows.map((row) => ({
          linkId: row.link_id,
          entryId: row.entry_id,
          title: row.title,
          eventDate: row.event_date,
          sourceVersion: Number(row.source_version),
          linkVersion: Number(row.link_version),
          canUnlink: row.can_unlink,
        })),
        entries: choices.rows.map((row) => ({
          id: row.entry_id,
          title: row.title,
          eventDate: row.event_date,
          version: Number(row.source_version),
        })),
      };
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async linkSource(session: string, eventId: string, input: unknown): Promise<{ linkId: string }> {
    if (!uuid(eventId) || !object(input) ||
      !onlyKeys(input, ["commandId", "sourceResourceId", "purpose", "scope", "occurrenceKey", "eventVersion", "sourceVersion"]) ||
      !uuid(input.commandId) || !uuid(input.sourceResourceId) || input.purpose !== "calendar" ||
      !["event", "series", "occurrence"].includes(input.scope as string) ||
      (input.scope === "occurrence" ? !validDate(input.occurrenceKey) : input.occurrenceKey !== undefined) ||
      typeof input.eventVersion !== "number" || !Number.isSafeInteger(input.eventVersion) || input.eventVersion < 1 ||
      typeof input.sourceVersion !== "number" || !Number.isSafeInteger(input.sourceVersion) || input.sourceVersion < 1)
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ link_id: string }>(
        "SELECT app_internal.link_calendar_source($1,$2,$3,$4,$5,$6,$7::date,$8,$9) AS link_id",
        [sessionDigest(session), input.commandId, eventId, input.sourceResourceId, input.purpose,
          input.scope, input.occurrenceKey ?? null, input.eventVersion, input.sourceVersion],
      );
      if (!result.rows[0]?.link_id) throw new AuthProviderError("denied");
      return { linkId: result.rows[0].link_id };
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async unlinkSource(session: string, eventId: string, linkId: string, input: unknown): Promise<{ version: number }> {
    if (!uuid(eventId) || !uuid(linkId) || !object(input) || !onlyKeys(input, ["commandId", "expectedVersion"]) ||
      !uuid(input.commandId) || typeof input.expectedVersion !== "number" ||
      !Number.isSafeInteger(input.expectedVersion) || input.expectedVersion < 1)
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ version: string | number }>(
        "SELECT app_internal.unlink_calendar_source($1,$2,$3,$4,$5) AS version",
        [sessionDigest(session), input.commandId, eventId, linkId, input.expectedVersion],
      );
      if (!result.rows[0]?.version) throw new AuthProviderError("denied");
      return { version: Number(result.rows[0].version) };
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async sourceSchedule(session: string, eventId: string, linkId: string): Promise<{ review: CalendarSourceReview }> {
    if (!uuid(eventId) || !uuid(linkId)) throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ review: unknown }>(
        "SELECT app_internal.calendar_source_review($1,$2,$3) AS review",
        [sessionDigest(session), eventId, linkId],
      );
      const review = decodeSourceReview(result.rows[0]?.review);
      if (!review) throw new AuthProviderError("denied");
      return { review };
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async syncSourceSchedule(session: string, eventId: string, linkId: string, input: unknown) {
    if (!uuid(eventId) || !uuid(linkId) || !object(input)) throw new AuthProviderError("invalid_input");
    const action = input.action;
    if (typeof action !== "string" || !["propose", "apply", "keep", "confirm"].includes(action))
      throw new AuthProviderError("invalid_input");
    const keys = ["commandId", "action", "eventVersion", "linkVersion", "sourceVersion"];
    if (!onlyKeys(input, action === "propose" ? [...keys, "timing"] : keys) ||
      !uuid(input.commandId) ||
      [input.eventVersion, input.linkVersion, input.sourceVersion].some((value) =>
        typeof value !== "number" || !Number.isSafeInteger(value) || value < 1) ||
      (action === "propose" ? !("timing" in input) : "timing" in input))
      throw new AuthProviderError("invalid_input");
    const schedule = action === "propose" ? parseEventTiming(input.timing) : null;
    try {
      const result = await this.db.query<{ result: Record<string, unknown> }>(
        "SELECT app_internal.sync_calendar_source_time($1,$2,$3,$4,$5,$6,$7,$8,$9::jsonb) AS result",
        [sessionDigest(session), input.commandId, eventId, linkId, input.eventVersion, input.linkVersion,
          input.sourceVersion, action, schedule ? JSON.stringify(schedule) : null],
      );
      const row = result.rows[0]?.result;
      if (!row) throw new AuthProviderError("unavailable");
      return {
        state: String(row.state),
        outcome: String(row.outcome),
        version: Number(row.version),
        eventVersion: Number(row.eventVersion),
      };
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async history(session: string, eventId: string) {
    if (!uuid(eventId)) throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<Omit<CalendarHistoryItem, "revision"> & { revision: string | null }>(
        `SELECT kind,revision,actor_role,action,occurred_at,changed_fields,scope,
          occurrence_date::text AS occurrence_date FROM app_internal.calendar_event_history($1,$2)`,
        [sessionDigest(session), eventId],
      );
      const items = result.rows.map(row => ({
        ...row, revision: row.revision === null ? null : Number(row.revision),
      }));
      return {
        revisions: items.filter(item => item.kind === "event"),
        activities: items.filter(item => item.kind !== "event"),
      };
    } catch (error) {
      mapCalendarError(error);
    }
  }

  private async resolveOccurrence(session: string, event: CalendarEventDetail, date: string) {
    const hash = sessionDigest(session);
    const eventId = event.id;
    const target = (await this.db.query<{version: string; day_key: string}>(
      "SELECT * FROM app_internal.calendar_reminder_target($1,$2,$3)", [hash,eventId,date],
    )).rows[0];
    const occurrence = target
      ? (await this.list(session,target.day_key,target.day_key)).find(
        (entry) => entry.id === eventId && entry.original_start_date === date,
      )
      : event.start_date === date && !event.recurrence_rule ? event : null;
    if (!occurrence || ["cancelled","completed"].includes(occurrence.status))
      throw new AuthProviderError("invalid_input");
    return { target, occurrence };
  }

  async busyWindow(session: string, eventId: string, date: string, input?: unknown) {
    const hash = sessionDigest(session);
    if (!uuid(eventId) || !validDate(date)) throw new AuthProviderError("invalid_input");
    if (input !== undefined && (!object(input) || !onlyKeys(input, ["enabled","commandId"]) ||
      typeof input.enabled !== "boolean" || !uuid(input.commandId)))
      throw new AuthProviderError("invalid_input");
    try {
      const event = await this.detail(session,eventId);
      if (!event.is_owner) throw new AuthProviderError("denied");
      const { target, occurrence } = await this.resolveOccurrence(session,event,date);
      const result = await this.db.query<{ enabled: boolean }>(
        "SELECT app_internal.calendar_busy_window($1,$2,$3,$4,$5,$6,$7,$8,$9) AS enabled",
        [hash,eventId,date,event.version,target?.version ?? null,occurrence.start_at,
          occurrence.end_at,input?.enabled ?? null,input?.commandId ?? null],
      );
      return {enabled: result.rows[0].enabled};
    } catch (error) {
      mapCalendarError(error);
    }
  }

  private async conflictWindows(session: string, input: unknown) {
    const invalid = () => new AuthProviderError("invalid_input");
    if (!object(input)) throw invalid();
    if ("move" in input) {
      const move = input.move;
      if (!onlyKeys(input, ["move"]) || !object(move) ||
          !onlyKeys(move, ["eventId", "originalDate", "startDate", "timing", "scope", "pattern"]) ||
          (move.pattern !== undefined && (!validReplacement(move.pattern) || move.timing !== undefined ||
            (move.scope !== "entire_series" && move.scope !== "this_and_following"))) ||
          (move.timing !== undefined && (!isClock(move.timing) || !move.timing.end)) ||
          (move.scope !== undefined && !["this_occurrence", "this_and_following", "entire_series"].includes(String(move.scope))) ||
          !uuid(move.eventId) || !validDate(move.originalDate) || !validDate(move.startDate)) throw invalid();
      const root = await this.detail(session, move.eventId);
      if (!root.can_manage) throw new AuthProviderError("denied");
      if (!root.recurrence_rule || !root.time_zone || !root.start_local || !root.end_local) throw invalid();
      const clock = isClock(move.timing) ? move.timing : undefined;
      const pattern = validReplacement(move.pattern) ? move.pattern : undefined;
      const broad = (!!clock || !!pattern) && (move.scope === "entire_series" || move.scope === "this_and_following");
      const start = pattern && move.scope === "entire_series" ? root.start_date : move.originalDate;
      const intervals: { start: Date; end: Date }[] = [];
      const through = Math.min(9999, Number(start.slice(0, 4)) + 12) + "-12-31";
      const dates = pattern ? expandRecurrence({
        startDate: start, from: start, seriesId: root.id, rule: pattern, limit: 24,
        through: root.recurrence_rule.endDate && root.recurrence_rule.endDate < through
          ? root.recurrence_rule.endDate : through,
      }).map(item => item.originalDate) : broad ? expandRecurrence({
        startDate: root.start_date, from: start, through, rule: root.recurrence_rule, segments: root.rule_segments,
        seriesId: root.id, limit: 24,
      }).map(item => item.originalDate) : [move.originalDate];
      if (pattern && move.scope === "entire_series" && expandRecurrence({
        seriesId: root.id, startDate: start, rule: pattern, from: move.originalDate, through: move.originalDate,
      }).length) {
        const index = dates.indexOf(move.originalDate);
        if (index >= 0) dates.splice(index, 1);
        dates.unshift(move.originalDate);
      }
      if (clock && move.scope === "entire_series" && start > root.start_date) {
        const before = expandRecurrence({
          seriesId: root.id, from: root.start_date, through: start, startDate: root.start_date,
          rule: root.recurrence_rule, segments: root.rule_segments, limit: 12,
        });
        dates.push(...before.map(item => item.originalDate).filter(day => day < start));
      }
      const targets = await this.db.query<{ original: string; day_key: string; timing: OccurrenceClock | null }>(
        `SELECT d.day::text AS original,t.day_key,prev.timing
          FROM unnest($3::date[]) WITH ORDINALITY d(day,priority)
          CROSS JOIN LATERAL app_internal.calendar_reminder_target($1,$2,d.day) t
          CROSS JOIN LATERAL app_internal.list_calendar_event_recurrence($1,d.day,d.day) series
          LEFT JOIN LATERAL (
            SELECT changes->'timing' AS timing
            FROM app_internal.list_calendar_event_occurrence_edits($1,$2,t.day_key::date,t.day_key::date)
            WHERE changes ? 'timing' AND (scope='entire_series' OR original_date=d.day
              OR (scope='this_and_following' AND original_date<d.day)) ORDER BY created_at DESC LIMIT 1
          ) prev ON true
          WHERE series.event_id=$2 AND (series.exceptions->d.day::text->>'cancelled') IS DISTINCT FROM 'true'
          ORDER BY d.priority LIMIT 12`,
        [sessionDigest(session), root.id, dates],
      );
      for (const { original, day_key, timing: previous } of targets.rows) {
        const day = broad ? day_key : move.startDate;
        const saved = clock ?? previous;
        const timing = projectTime(day, atClock(root.start_local, saved?.start), atClock(root.end_local, saved?.end),
          root.time_zone, root.recurrence_rule, originalOffsets(root, original, saved));
        if (timing?.end) intervals.push({ start: new Date(timing.start.instant), end: new Date(timing.end.instant) });
      }
      if (!intervals.length) throw invalid();
      intervals.sort((a, b) => +a.start - +b.start);
      return { excludeId: move.eventId, original: broad ? undefined : move.originalDate,
        following: move.scope === "this_and_following" ? move.originalDate : undefined, intervals };
    }
    const repeated = "intervals" in input;
    if (!onlyKeys(input, repeated ? ["intervals"] : ["start", "end", "excludeId"]) ||
        (input.excludeId !== undefined && !uuid(input.excludeId))) throw invalid();
    const values = repeated ? input.intervals : [input];
    if (!Array.isArray(values) || !values.length || values.length > 12) throw invalid();
    const intervals = values.map((value: unknown) => {
      if (!object(value) || (repeated && !onlyKeys(value, ["start", "end"])) ||
          typeof value.start !== "string" || typeof value.end !== "string" ||
          value.start.length > 32 || value.end.length > 32) throw invalid();
      const start = new Date(value.start);
      const end = new Date(value.end);
      if (!(start < end) || +end - +start > 362 * 86_400_000 ||
          start.toISOString() !== value.start || end.toISOString() !== value.end) throw invalid();
      return { start, end };
    }).sort((a, b) => +a.start - +b.start);
    return { excludeId: input.excludeId, original: undefined, intervals };
  }

  async conflicts(session: string, input: unknown) {
    const hash = sessionDigest(session);
    try {
      const { intervals, excludeId, original, following } = await this.conflictWindows(session, input);
      type Span = { start: Date; end: Date };
      const visible: (Span & { title: string })[] = [];
      const busy: Span[] = [];
      const day = 86_400_000;
      // A long occurrence can overlap later occurrences of the same unsaved draft.
      for (const [index, slot] of intervals.entries()) {
        for (const next of intervals.slice(index + 1)) {
          if (next.start >= slot.end) break;
          visible.push({
            title: "Hai lần lặp của sự kiện này trùng nhau",
            start: next.start,
            end: new Date(Math.min(+slot.end, +next.end)),
          });
        }
      }
      // Read each bounded calendar window once, then clip both ACL projections to the requested slots.
      for (let index = 0; index < intervals.length;) {
        const first = intervals[index].start;
        let last = intervals[index].end;
        const batch = [intervals[index++]];
        while (index < intervals.length && +intervals[index].end - +first <= 362 * day) {
          const next = intervals[index++];
          batch.push(next);
          if (next.end > last) last = next.end;
        }
        const from = new Date(+first - 2 * day).toISOString().slice(0, 10);
        const through = new Date(+last + 2 * day).toISOString().slice(0, 10);
        const events = await this.list(session, from, through);
        const windows = await this.db.query<Span>(
          'SELECT starts_at AS start,ends_at AS "end" FROM app_internal.calendar_busy_overlap($1,$2,$3)',
          [hash, first, last],
        );
        for (const slot of batch) {
          const overlap = (start: Date, end: Date) => start < slot.end && end > slot.start
            ? { start: new Date(Math.max(+slot.start, +start)), end: new Date(Math.min(+slot.end, +end)) }
            : null;
          for (const event of events) {
            if (event.id === excludeId && (following ? (event.original_start_date ?? "") >= following
              : !original || event.original_start_date === original)) continue;
            if (event.is_all_day || !event.start_at || !event.end_at ||
                !["tentative", "confirmed"].includes(event.status)) continue;
            const span = overlap(event.start_at, event.end_at);
            if (span) visible.push({ title: event.title, ...span });
          }
          for (const row of windows.rows) {
            const span = overlap(row.start, row.end);
            if (span) busy.push(span);
          }
        }
      }
      return { visible, busy };
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async reminders(session: string, eventId: string, date: string, input?: unknown) {
    const hash = sessionDigest(session);
    if (!uuid(eventId) || !validDate(date)) throw new AuthProviderError("invalid_input");
    try {
      const event = await this.detail(session, eventId);
      if (input !== undefined) {
        if (!object(input) || !onlyKeys(input, ["commandId", "offsets", "enabled"]) ||
          !uuid(input.commandId) || typeof input.enabled !== "boolean" ||
          !Array.isArray(input.offsets) || input.offsets.length > 8 ||
          (input.enabled && !input.offsets.length) ||
          input.offsets.some((n) => !Number.isSafeInteger(n) || n < 0 || n > 525600))
          throw new AuthProviderError("invalid_input");
        const {target, occurrence} = await this.resolveOccurrence(session, event, date);
        await this.db.query(
          "SELECT app_internal.configure_calendar_reminders($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)",
          [hash,input.commandId,eventId,date,event.version,target?.version ?? null,
            occurrence.start_at,occurrence.end_at,input.offsets,input.enabled],
        );
      }
      return (await this.db.query<{ offset_minutes: number; enabled: boolean; state: string; due_at: Date }>(
        "SELECT * FROM app_internal.read_calendar_reminders($1,$2,$3)", [hash,eventId,date],
      )).rows;
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async invite(session: string, eventId: string, input: unknown) {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(eventId) ||
      !object(input) ||
      !onlyKeys(input, ["participantId", "confirmed"]) ||
      !uuid(input.participantId) ||
      input.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    try {
      await this.db.query(
        "SELECT app_internal.invite_calendar_participant($1,$2,$3,$4)",
        [tokenHash, eventId, input.participantId, true],
      );
      return await this.detail(session, eventId);
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async respond(
    session: string,
    eventId: string,
    response: unknown,
  ): Promise<{ response: "going" | "maybe" | "not_going" | "no_response" }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(eventId) ||
      !["going", "maybe", "not_going", "no_response"].includes(
        response as string,
      )
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        response: "going" | "maybe" | "not_going" | "no_response";
      }>(
        "SELECT app_internal.set_calendar_event_attendance($1,$2,$3) AS response",
        [tokenHash, eventId, response],
      );
      if (!result.rows[0]?.response) throw new AuthProviderError("denied");
      return { response: result.rows[0].response };
    } catch (error) {
      mapCalendarError(error);
    }
  }
}
