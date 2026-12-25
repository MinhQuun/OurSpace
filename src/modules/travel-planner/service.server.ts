import "server-only";
import { createHash } from "node:crypto";
import {
  InvalidCalendarTimeError,
  scheduleFromTiming,
} from "@/domain/calendar-time";
import type { BinaryLocation } from "@/server/shared/private-storage.server";
import type { createDatabase } from "@/server/shared/database.server";

export class TravelPlannerService {
  constructor(private readonly db: ReturnType<typeof createDatabase>) {}

  async document(
    session: string,
    payload: Record<string, unknown>,
    commandId?: string,
  ) {
    const hash = createHash("sha256").update(session).digest("hex");
    const result = await this.db.query<{
      value: BinaryLocation & { id: string; mime: string; ready: boolean };
    }>("SELECT app_internal.trip_document($1,$2,$3) AS value", [
      hash,
      commandId ?? null,
      payload,
    ]);
    return result.rows[0].value;
  }

  async execute(
    session: string,
    rawPayload: Record<string, unknown>,
    commandId?: string,
  ) {
    let payload = rawPayload;
    if (commandId && payload.op === "activity.calendar.create") {
      if (!("timing" in payload)) {
        throw new InvalidCalendarTimeError();
      }
      const { timing: rawTiming, ...rest } = payload;
      payload = { ...rest, schedule: scheduleFromTiming(rawTiming) };
    }
    if (
      commandId &&
      (payload.op === "activity.calendar.sync" ||
        payload.op === "activity.save") &&
      payload.timing !== undefined &&
      payload.timing !== null
    ) {
      const { timing: rawTiming, ...rest } = payload;
      payload = { ...rest, schedule: scheduleFromTiming(rawTiming) };
    }
    const hash = createHash("sha256").update(session).digest("hex");
    const result = await this.db.query<{ value: unknown }>(
      commandId
        ? "SELECT app_internal.write_travel_planner($1,$2,$3) AS value"
        : "SELECT app_internal.read_travel_planner($1,$2) AS value",
      commandId ? [hash, commandId, payload] : [hash, payload],
    );
    return result.rows[0].value;
  }
}
