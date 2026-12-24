import "server-only";
import { createHash } from "node:crypto";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { DatabaseUnavailableError, type createDatabase } from "@/server/shared/database.server";

export type SurpriseListItem = {
  id: string;
  title: string | null;
  state: "scheduled" | "revealed" | "cancelled";
  reveal_mode: "secret" | "teaser";
  reveal_at: Date | null;
  revealed_at: Date | null;
};

export type AvailableCapsule = {
  id: string;
  anniversary_id: string | null;
  opened: boolean;
};
export type SurpriseDetail = {
  id: string;
  title: string | null;
  content: string | null;
  state: "scheduled" | "revealed" | "cancelled";
  reveal_mode: "secret" | "teaser";
  teaser_text: string | null;
  revealed_at: Date | null;
  opened: false;
  anniversary_date: string | null;
};

const uuid = (value: unknown): value is string =>
  typeof value === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);

function sessionDigest(session: string) {
  if (!/^[A-Za-z0-9_-]{43}$/.test(session) || Buffer.from(session, "base64url").toString("base64url") !== session)
    throw new AuthProviderError("denied");
  return createHash("sha256").update(session).digest("hex");
}

function mapError(error: unknown): never {
  if (error instanceof AuthProviderError) throw error;
  if (error instanceof DatabaseUnavailableError) throw new AuthProviderError(error.reason);
  const code = (error as { code?: string } | null)?.code;
  if (code === "22023") throw new AuthProviderError("invalid_input");
  if (code === "42501") throw new AuthProviderError("denied");
  if (code === "23505" || code === "40001") throw new AuthProviderError("conflict");
  throw error;
}

function record(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

export class SpecialMomentsService {
  constructor(private readonly db: ReturnType<typeof createDatabase>) {}

  async list(session: string): Promise<SurpriseListItem[]> {
    try {
      const result = await this.db.query<SurpriseListItem>(
        "SELECT id,title,state,reveal_mode,reveal_at,revealed_at FROM app_internal.list_secret_surprises($1)",
        [sessionDigest(session)],
      );
      return result.rows;
    } catch (error) {
      mapError(error);
    }
  }

  async detail(session: string, id: string): Promise<SurpriseDetail> {
    if (!uuid(id)) throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<SurpriseDetail>(
        "SELECT id,title,content,state,reveal_mode,teaser_text,revealed_at,opened,anniversary_date::text FROM app_internal.read_secret_surprise($1,$2)",
        [sessionDigest(session), id],
      );
      if (!result.rows[0]) throw new AuthProviderError("denied");
      return result.rows[0];
    } catch (error) {
      mapError(error);
    }
  }

  async schedule(session: string, input: unknown): Promise<{ id: string }> {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || !uuid(input.recipientId) ||
      (input.anniversaryId !== undefined && input.anniversaryId !== null && !uuid(input.anniversaryId)) ||
      typeof input.title !== "string" || !input.title.trim() || input.title.trim().length > 160 ||
      typeof input.content !== "string" || !input.content.trim() || input.content.length > 12000 ||
      typeof input.revealAt !== "string" ||
      !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2}(?:\.\d{1,3})?)?(?:Z|[+-]\d{2}:\d{2})$/.test(input.revealAt) ||
      !Number.isFinite(Date.parse(input.revealAt)) ||
      typeof input.timezone !== "string" || !["secret", "teaser"].includes(String(input.mode)) ||
      (input.mode === "secret" && input.teaserText !== undefined) ||
      (input.mode === "teaser" && (typeof input.teaserText !== "string" || input.teaserText.length > 240)) ||
      Object.keys(input).some((key) => !["commandId", "id", "recipientId", "anniversaryId", "title", "content", "revealAt", "timezone", "mode", "teaserText"].includes(key)))
      throw new AuthProviderError("invalid_input");
    try {
      new Intl.DateTimeFormat("en", { timeZone: input.timezone });
      const result = await this.db.query<{ id: string }>(
        "SELECT app_internal.register_secret_surprise($1,$2,$3,$4,$5,$6,$7,$8::timestamptz,$9,$10,$11) AS id",
        [sessionDigest(session), input.commandId, input.id, input.recipientId, input.anniversaryId ?? null,
          input.title.trim(), input.content,
          input.revealAt, input.timezone, input.mode, input.teaserText ?? null],
      );
      if (!result.rows[0]?.id) throw new AuthProviderError("unavailable");
      return result.rows[0];
    } catch (error) {
      mapError(error);
    }
  }

  async sealCapsule(session: string, input: unknown): Promise<{ id: string }> {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.recipientId) ||
      (input.anniversaryId != null && !uuid(input.anniversaryId)) ||
      input.confirmed !== true ||
      typeof input.title !== "string" || !input.title.trim() || input.title.trim().length > 160 ||
      typeof input.content !== "string" || !input.content.trim() || input.content.length > 12000 ||
      typeof input.unlockAt !== "string" ||
      !/^(?!0000)\d{4}-\d{2}-\d{2}T(?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:\.\d{1,3})?)?(?:Z|[+-](?:0\d|1[0-5]):[0-5]\d)$/.test(input.unlockAt) ||
      !Number.isFinite(Date.parse(input.unlockAt.slice(0,10))) ||
      new Date(input.unlockAt.slice(0,10)).toISOString().slice(0,10) !== input.unlockAt.slice(0,10) ||
      !Number.isFinite(Date.parse(input.unlockAt)) || typeof input.timezone !== "string" ||
      Object.keys(input).some((key) => !["commandId", "recipientId", "anniversaryId", "title", "content", "unlockAt", "timezone", "confirmed"].includes(key)))
      throw new AuthProviderError("invalid_input");
    try {
      new Intl.DateTimeFormat("en", { timeZone: input.timezone });
    } catch {
      throw new AuthProviderError("invalid_input");
    }
    try {
      const result = await this.db.query<{ id: string }>(
        "SELECT app_internal.register_time_capsule($1,$2,$3,$4,$5,$6,$7::timestamptz,$8) AS id",
        [sessionDigest(session), input.commandId, input.recipientId, input.anniversaryId ?? null,
          input.title.trim(), input.content, input.unlockAt, input.timezone],
      );
      if (!result.rows[0]?.id) throw new AuthProviderError("unavailable");
      return result.rows[0];
    } catch (error) {
      mapError(error);
    }
  }

  async availableCapsules(session: string, id?: string) {
    if (id !== undefined && !uuid(id)) throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<AvailableCapsule>(
        "SELECT id,anniversary_id,opened FROM app_internal.available_time_capsules($1,$2)",
        [sessionDigest(session), id ?? null],
      );
      return result.rows;
    } catch (error) {
      mapError(error);
    }
  }

  async capsuleAction(session: string, id: string, input: unknown) {
    if (!uuid(id) || !record(input) || input.confirmed !== true ||
      typeof input.action !== "string" || !["open", "cancel", "revoke"].includes(input.action) || Object.keys(input).length !== 2)
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ result: Record<string, unknown> | null }>(
        "SELECT app_internal.act_on_time_capsule($1,$2,$3) AS result",
        [sessionDigest(session), id, input.action],
      );
      if (!result.rows[0]?.result) throw new AuthProviderError("denied");
      return result.rows[0].result;
    } catch (error) {
      mapError(error);
    }
  }

  async cancel(session: string, id: string): Promise<{ cancelled: boolean }> {
    if (!uuid(id)) throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ cancelled: boolean }>(
        "SELECT app_internal.cancel_secret_surprise($1,$2) AS cancelled",
        [sessionDigest(session), id],
      );
      return result.rows[0] ?? { cancelled: false };
    } catch (error) {
      mapError(error);
    }
  }
}
