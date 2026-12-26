import "server-only";
import { createHash } from "node:crypto";
import type { createDatabase } from "@/server/shared/database.server";

export class MoneyService {
  constructor(private readonly db: ReturnType<typeof createDatabase>) {}

  async execute(
    session: string,
    payload: Record<string, unknown>,
    commandId?: string,
  ) {
    const hash = createHash("sha256").update(session).digest("hex");
    const result = await this.db.query<{ value: unknown }>(
      commandId
        ? "SELECT app_internal.write_budget_savings($1,$2,$3) AS value"
        : "SELECT app_internal.read_budget_savings($1,$2) AS value",
      commandId ? [hash, commandId, payload] : [hash, payload],
    );
    return result.rows[0].value;
  }
}
