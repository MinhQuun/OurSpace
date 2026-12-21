import "server-only";
import { createHash } from "node:crypto";
import {
  DatabaseUnavailableError,
  type createDatabase,
} from "@/server/shared/database.server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { InvalidCalendarTimeError, resolveLocalDateTime } from "./time";

export type CalendarEvent = {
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
};

export type CalendarEventAttendee = {
  participant_id: string;
  display_name: string | null;
  response: "going" | "maybe" | "not_going" | "no_response";
  responded_at: Date | null;
  is_self: boolean;
  is_owner: boolean;
};

export type CalendarEventDetail = CalendarEvent & {
  attendees: CalendarEventAttendee[];
  is_owner: boolean;
  invitation_options: Array<{ participant_id: string; is_self: boolean }>;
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
  return date.toISOString().slice(0, 10) === value;
}

function object(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

function onlyKeys(value: Record<string, unknown>, keys: string[]) {
  return Object.keys(value).every((key) => keys.includes(key));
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
        FROM app_internal.list_anniversaries($1)`,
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
        "description",
        "status",
        "timing",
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
      (input.status !== undefined &&
        !["tentative", "confirmed", "completed", "cancelled"].includes(
          input.status as string,
        )) ||
      !object(input.timing)
    )
      throw new AuthProviderError("invalid_input");

    const timing = input.timing;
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

    try {
      const result = await this.db.query<{ id: string }>(
        `SELECT app_internal.register_calendar_event(
          $1,$2,$3,$4,$5,$6,$7,$8::date,$9::date,$10,
          $11::timestamp without time zone,$12::timestamptz,$13::smallint,
          $14::timestamp without time zone,$15::timestamptz,$16::smallint
        ) AS id`,
        [
          tokenHash,
          input.commandId,
          input.title.trim(),
          input.category,
          input.description ?? null,
          input.status ?? "tentative",
          ...parameters,
        ],
      );
      if (!result.rows[0]?.id) throw new AuthProviderError("denied");
      return { id: result.rows[0].id };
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
          end_local::text AS end_local,end_at,end_offset_minutes,created_at,updated_at,version
          FROM app_internal.list_calendar_events($1,$2::date,$3::date)`,
        [tokenHash, from, through],
      );
      return result.rows;
    } catch (error) {
      mapCalendarError(error);
    }
  }

  async detail(session: string, eventId: string): Promise<CalendarEventDetail> {
    const tokenHash = sessionDigest(session);
    if (!uuid(eventId)) throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<CalendarEventDetail>(
        `SELECT id,title,category,description,status,is_all_day,
          start_date::text AS start_date,end_date::text AS end_date,time_zone,
          start_local::text AS start_local,start_at,start_offset_minutes,
          end_local::text AS end_local,end_at,end_offset_minutes,created_at,updated_at,version,attendees,is_owner,invitation_options
          FROM app_internal.read_calendar_event_detail($1,$2)`,
        [tokenHash, eventId],
      );
      const event = result.rows[0];
      if (!event) throw new AuthProviderError("denied");
      return event;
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
