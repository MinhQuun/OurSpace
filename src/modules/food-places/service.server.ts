import "server-only";
import { createHash } from "node:crypto";
import {
  InvalidCalendarTimeError,
  scheduleFromTiming,
} from "@/domain/calendar-time";
import type { createDatabase } from "@/server/shared/database.server";

export class PlacesService {
  constructor(private readonly db: ReturnType<typeof createDatabase>) {}
  async execute(
    session: string,
    rawPayload: Record<string, unknown>,
    commandId?: string,
  ) {
    let payload = rawPayload;
    if (commandId && payload.op === "plan.schedule") {
      if (!("timing" in payload))
        throw new InvalidCalendarTimeError();
      const { timing: rawTiming, ...rest } = payload;
      payload = { ...rest, schedule: scheduleFromTiming(rawTiming) };
    }
    const hash = createHash("sha256").update(session).digest("hex");
    const result = await this.db.query<{ value: unknown }>(
      commandId
        ? "SELECT app_internal.write_food_places($1,$2,$3) AS value"
        : "SELECT app_internal.read_food_places($1,$2) AS value",
      commandId ? [hash, commandId, payload] : [hash, payload],
    );
    return result.rows[0].value;
  }
}
