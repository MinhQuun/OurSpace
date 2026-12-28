import "server-only";
import { deliveryInstant } from "./delivery-time";
import { readCapsuleMedia, type CapsuleAsset } from "@/server/special-moments/capsule-media.server";
import { createHash } from "node:crypto";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { DatabaseUnavailableError, type createDatabase } from "@/server/shared/database.server";

export type SurpriseListItem = {
  id: string;
  title?: string | null;
  state: "draft" | "preparing" | "scheduled" | "revealed" | "cancelled";
  mode?: "secret" | "teaser";
  reveal_at?: string | null;
  revealed_at?: string | null;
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
  state: "draft" | "preparing" | "scheduled" | "revealed" | "cancelled";
  reveal_mode: "secret" | "teaser";
  teaser_text: string | null;
  revealed_at: Date | null;
  opened: boolean;
  anniversary_date: string | null;
};

const uuid = (value: unknown): value is string =>
  typeof value === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
const isoDate = (value: unknown): value is string =>
  typeof value === "string" && /^\d{4}-\d{2}-\d{2}$/.test(value) && Number.isFinite(Date.parse(value));
const isoTime = (value: unknown) =>
  typeof value === "string" && /^([01]\d|2[0-3]):[0-5]\d(?::[0-5]\d)?$/.test(value);
const validTimezone = (value: unknown): value is string => {
  if (typeof value !== "string" || !value || value.length > 80) return false;
  try { new Intl.DateTimeFormat("en", { timeZone: value }); return true; } catch { return false; }
};
const isoTimestamp = (value: unknown): value is string =>
  typeof value === "string" && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2}(?:\.\d{1,6})?)?(?:Z|[+-]\d{2}:\d{2})$/.test(value) && Number.isFinite(Date.parse(value));
const boundedText = (value: unknown, max: number, allowEmpty = false): value is string =>
  typeof value === "string" && value.length <= max && (allowEmpty || value.trim().length > 0);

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

  private async run<T extends Record<string, unknown>>(statement: string, params: unknown[]): Promise<T[]> {
    try {
      return (await this.db.query<T>(statement, params)).rows;
    } catch (error) {
      mapError(error);
    }
  }

  async list(session: string): Promise<SurpriseListItem[]> {
    const rows = await this.run<{ item: SurpriseListItem }>(
      "SELECT item FROM app_internal.m08_surprise_inbox($1) item", [sessionDigest(session)],
    );
    return rows.map(row => row.item);
  }

  async planSurprise(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id))
      throw new AuthProviderError("invalid_input");
    const h = sessionDigest(session);
    if (input.action === "open" || input.action === "archive" || input.action === "cancel") {
      if (input.action === "cancel" && !Number.isSafeInteger(input.version))
        throw new AuthProviderError("invalid_input");
      const rows = await this.run(
        "SELECT app_internal.m08_surprise_action($1,$2,$3,$4,$5) AS id",
        [h,input.commandId,input.id,input.action === "cancel" ? input.version : null,input.action],
      );
      return rows[0];
    }
    if ((input.action !== "create" && input.action !== "update") ||
        (input.action === "update" && (!Number.isSafeInteger(input.version) || Number(input.version)<1)) ||
        !uuid(input.recipientId) || !boundedText(input.title,160) ||
        !boundedText(input.content,12000,input.state !== "scheduled") ||
        !boundedText(input.notes ?? "",12000,true) ||
        (input.anniversaryId != null && !uuid(input.anniversaryId)) ||
        !["draft","preparing","scheduled"].includes(String(input.state)) ||
        (input.mode !== "secret" && input.mode !== "teaser") ||
        (input.mode === "teaser" && !boundedText(input.teaserText,240)) ||
        (input.mode === "secret" && input.teaserText != null))
      throw new AuthProviderError("invalid_input");
    const reveal = deliveryInstant(input.revealAt,input.timezone,input.offsetMinutes);
    if ((input.state === "scheduled" || input.revealAt != null) && !reveal)
      throw new AuthProviderError("invalid_input");
    const rows = await this.run(
      "SELECT app_internal.m08_plan_surprise($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11::timestamptz,$12,$13,$14) AS id",
      [h,input.commandId,input.id,input.action === "create" ? 0 : input.version,input.state,
        input.title.trim(),input.content,input.notes ?? "",input.recipientId,input.anniversaryId ?? null,
        reveal,reveal ? input.timezone : null,input.mode,input.teaserText ?? null],
    );
    return rows[0];
  }

  async detail(session: string, id: string): Promise<SurpriseDetail> {
    if (!uuid(id)) throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ detail: SurpriseDetail }>(
        "SELECT app_internal.m08_surprise_page($1,$2) AS detail",
        [sessionDigest(session), id],
      );
      if (!result.rows[0]?.detail) throw new AuthProviderError("denied");
      return result.rows[0].detail;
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
      !deliveryInstant(input.revealAt, input.timezone) ||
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
      const result = await this.db.query<{ app_internal: unknown; cancelled?: boolean }>(
        "SELECT app_internal.cancel_secret_surprise($1,$2) AS cancelled",
        [sessionDigest(session), id],
      );
      return (result.rows[0] as unknown as { cancelled: boolean }) ?? { cancelled: false };
    } catch (error) {
      mapError(error);
    }
  }

  async pickSources(session: string, query: URLSearchParams) {
    const id = query.get("storyId");
    const kind = query.get("kind");
    const term = query.get("search") ?? "";
    if (!uuid(id) || !boundedText(kind,32) || term.length>160)
      throw new AuthProviderError("invalid_input");
    return this.run("SELECT * FROM app_internal.m08_picker($1,$2,$3,$4)", [
      sessionDigest(session),id,kind,term,
    ]);
  }

  async changeSource(session: string, input: unknown) {
    if (!record(input) || !uuid(input.id) || !uuid(input.commandId) ||
        !uuid(input.ref) || !boundedText(input.kind,32) ||
        (input.action !== "attach" && input.action !== "detach"))
      throw new AuthProviderError("invalid_input");
    const rows = await this.run(
      "SELECT app_internal.m08_change_link($1,$2,$3,$4,$5,$6) AS id",
      [sessionDigest(session),input.commandId,input.id,input.kind,input.ref,input.action==="attach"],
    );
    return rows[0];
  }

  async workspace(session: string) {
    const rows = await this.run("SELECT app_internal.m08_context($1) AS context", [sessionDigest(session)]);
    if (!rows[0]?.context) throw new AuthProviderError("denied");
    return rows[0].context;
  }

  async timeline(session: string, params: URLSearchParams) {
    const kind = params.get("kind") ?? (params.get("archived") === "false" ? "moment" : "gallery");
    const month = params.get("month") ?? "";
    const query = params.get("search")?.trim() ?? "";
    const detail = params.get("id");
    const day = params.get("day");
    const after = params.get("after");
    if (!["gallery","all","moment","milestone","published","draft","archived"].includes(kind)
      || (month && !/^\d{4}(-(0[1-9]|1[0-2]))?$/.test(month)) || query.length > 160
      || (detail !== null && !uuid(detail)) || (day === null) !== (after === null)
      || (day !== null && !isoDate(day)) || (after !== null && !uuid(after)))
      throw new AuthProviderError("invalid_input");

    const rows = await this.run<{ item: { id: string; day: string } }>(
      "SELECT item || jsonb_build_object('sources',app_internal.m08_story_links($1,(item->>'id')::uuid)) AS item FROM app_internal.m08_timeline($1,$2::date,$3,$4,$5,$6,$7,$8) AS item",
      [sessionDigest(session), day, after, query, month, kind, params.get("order") === "asc", detail],
    );
    const moments = rows.slice(0,12).map(row => row.item);
    const last = moments.at(-1);
    return { moments, next: rows.length > 12 && last ? { after:last.id, day:last.day } : null };
  }

  async shareMoment(session: string, input: unknown) {
    if (!record(input) || !uuid(input.id) || !uuid(input.commandId)
      || !Number.isSafeInteger(input.expectedVersion) || input.confirmed !== true
      || !["private","viewer","editor"].includes(String(input.role))) throw new AuthProviderError("invalid_input");
    const rows = await this.run("SELECT app_internal.m08_share_moment($1,$2,$3,$4,$5) AS id", [
      sessionDigest(session),input.commandId,input.id,input.expectedVersion,input.role,
    ]);
    return rows[0];
  }

  async createMoment(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || !boundedText(input.title, 160) ||
      !boundedText(input.body ?? "", 20000, true) || !isoDate(input.occurredOn) ||
      (input.occurredTime != null && !isoTime(input.occurredTime)) ||
      (input.timezone != null && !validTimezone(input.timezone)) ||
      !["draft", "published"].includes(String(input.state ?? "published")) ||
      (input.shared !== undefined && typeof input.shared !== "boolean")) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.create_moment($1,$2,$3,$4,$5,$6::date,$7::time,$8,$9,$10) AS id", [
      sessionDigest(session), input.commandId, input.id, input.title.trim(), String(input.body ?? ""),
      input.occurredOn, input.occurredTime ?? null, input.timezone ?? null,
      String(input.state ?? "published"), Boolean(input.shared ?? false),
    ]);
    return rows[0];
  }

  async updateMoment(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || !boundedText(input.title, 160) ||
      !boundedText(input.body ?? "", 20000, true) || !isoDate(input.occurredOn) ||
      (input.occurredTime != null && !isoTime(input.occurredTime)) ||
      (input.timezone != null && !validTimezone(input.timezone)) ||
      !["draft", "published", "archived"].includes(String(input.state)) ||
      typeof input.expectedVersion !== "number" || !Number.isInteger(input.expectedVersion) || input.expectedVersion < 1)
      throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.update_moment($1,$2,$3,$4,$5,$6::date,$7::time,$8,$9,$10) AS id", [
      sessionDigest(session), input.commandId, input.id, input.title.trim(), String(input.body ?? ""),
      input.occurredOn, input.occurredTime ?? null, input.timezone ?? null, String(input.state), input.expectedVersion,
    ]);
    return rows[0];
  }

  async listPerspectives(session: string, momentId: string) {
    if (!uuid(momentId)) throw new AuthProviderError("invalid_input");
    return this.run("SELECT moment_id,author_id,body,version,updated_at FROM app_internal.list_moment_perspectives($1,$2)", [sessionDigest(session), momentId]);
  }

  async addPerspective(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.momentId) ||
      !boundedText(input.body, 20000) || !Number.isSafeInteger(input.expectedVersion)) throw new AuthProviderError("invalid_input");
    await this.run("SELECT app_internal.m08_write_perspective($1,$2,$3,$4,$5)", [sessionDigest(session), input.commandId, input.momentId, String(input.body),input.expectedVersion]);
    return { momentId: input.momentId };
  }

  async listCollections(session: string) {
    return this.run("SELECT id,owner_id,title,description,shared,moment_count::int,created_at FROM app_internal.list_collections($1)", [sessionDigest(session)]);
  }

  async createCollection(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || !boundedText(input.title, 160) ||
      !boundedText(input.description ?? "", 4000, true) ||
      (input.shared !== undefined && typeof input.shared !== "boolean")) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.create_collection($1,$2,$3,$4,$5,$6) AS id", [
      sessionDigest(session), input.commandId, input.id, input.title.trim(), String(input.description ?? ""), Boolean(input.shared ?? false),
    ]);
    return rows[0];
  }

  async addCollectionMoment(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.collectionId) || !uuid(input.momentId))
      throw new AuthProviderError("invalid_input");
    await this.run("SELECT app_internal.add_collection_moment($1,$2,$3,$4)", [sessionDigest(session), input.commandId, input.collectionId, input.momentId]);
    return { collectionId: input.collectionId };
  }

  async listCollectionMoments(session: string, collectionId: string) {
    if (!uuid(collectionId)) throw new AuthProviderError("invalid_input");
    return this.run("SELECT id,title,occurred_on::text,state FROM app_internal.list_collection_moments($1,$2)", [sessionDigest(session), collectionId]);
  }

  async removeCollectionMoment(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.collectionId) || !uuid(input.momentId))
      throw new AuthProviderError("invalid_input");
    await this.run("SELECT app_internal.remove_collection_moment($1,$2,$3,$4)", [sessionDigest(session), input.commandId, input.collectionId, input.momentId]);
    return { collectionId: input.collectionId };
  }

  async listMilestones(session: string) {
    return this.run("SELECT id,owner_id,title,description,occurred_on::text,anniversary_id,anniversary_date::text,state,shared,version,app_internal.m08_story_links($1,id) AS sources FROM app_internal.list_milestones($1)", [sessionDigest(session)]);
  }

  async createMilestone(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || !boundedText(input.title, 160) ||
      !boundedText(input.description ?? "", 12000, true) ||
      (input.occurredOn != null && !isoDate(input.occurredOn)) ||
      (input.anniversaryId != null && !uuid(input.anniversaryId)) ||
      ((input.occurredOn == null) === (input.anniversaryId == null)) ||
      (input.shared !== undefined && typeof input.shared !== "boolean")) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.create_milestone($1,$2,$3,$4,$5,$6::date,$7,$8) AS id", [
      sessionDigest(session), input.commandId, input.id, input.title.trim(), String(input.description ?? ""),
      input.occurredOn ?? null, input.anniversaryId ?? null, Boolean(input.shared ?? false),
    ]);
    return rows[0];
  }

  async updateMilestone(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || !boundedText(input.title, 160) ||
      !boundedText(input.description ?? "", 12000, true) ||
      !["draft", "published", "archived"].includes(String(input.state)) ||
      typeof input.expectedVersion !== "number" || !Number.isInteger(input.expectedVersion) || input.expectedVersion < 1)
      throw new AuthProviderError("invalid_input");
    if ((input.anniversaryId == null) === (input.occurredOn == null)
      || (input.anniversaryId != null && !uuid(input.anniversaryId))
      || (input.occurredOn != null && !isoDate(input.occurredOn))) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.m08_edit_milestone($1,$2,$3,$4,$5,$6,$7,$8,$9) AS id", [
      sessionDigest(session), input.commandId, input.id, input.title.trim(), String(input.description ?? ""), String(input.state), input.expectedVersion, input.occurredOn ?? null, input.anniversaryId ?? null,
    ]);
    return rows[0];
  }

  async listLetters(session: string) {
    return this.run("SELECT m.*,app_internal.m08_story_links($1,m.id) AS sources FROM app_internal.m08_mailbox($1) m", [sessionDigest(session)]);
  }

  async createLetter(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || !boundedText(input.title, 200) ||
      !boundedText(input.body, 30000, true) ||
      (input.previousId != null && !uuid(input.previousId)) || (input.anniversaryId != null && !uuid(input.anniversaryId))) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.m08_compose($1,$2,$3,$4,$5,$6,$7) AS id", [
      sessionDigest(session), input.commandId, input.id, input.title.trim(), String(input.body), input.previousId ?? null, input.anniversaryId ?? null,
    ]);
    return rows[0];
  }

  async updateLetter(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || !boundedText(input.title, 200) ||
      !boundedText(input.body, 30000, true) || typeof input.expectedVersion !== "number" ||
      !Number.isInteger(input.expectedVersion) || input.expectedVersion < 1) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.update_letter($1,$2,$3,$4,$5,$6) AS id", [
      sessionDigest(session), input.commandId, input.id, input.title.trim(), String(input.body), input.expectedVersion,
    ]);
    return rows[0];
  }

  async scheduleLetter(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || !uuid(input.recipientId) ||
      !Number.isSafeInteger(input.version)) throw new AuthProviderError("invalid_input");
    const scheduledAt = deliveryInstant(input.scheduledAt,input.timezone,input.offsetMinutes);
    if (!scheduledAt) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.m08_schedule_letter($1,$2,$3,$4,$5::timestamptz,$6,$7) AS id", [
      sessionDigest(session), input.commandId, input.id, input.recipientId, scheduledAt, input.timezone, input.version,
    ]);
    return rows[0];
  }

  async cancelLetter(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id)) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.cancel_letter($1,$2,$3) AS id", [sessionDigest(session), input.commandId, input.id]);
    return rows[0];
  }

  async openLetter(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id)) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ result: Record<string, unknown> }>("SELECT app_internal.m08_read_mail($1,$2,$3) AS result", [sessionDigest(session), input.commandId, input.id]);
    if (!rows[0]?.result) throw new AuthProviderError("denied");
    return rows[0].result;
  }

  async letterAction(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) ||
        !["send", "retry", "archive", "unschedule"].includes(String(input.action)) ||
        !Number.isSafeInteger(input.version) ||
        (input.action === "send" && !uuid(input.recipientId)))
      throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ result: { state: string } }>(
      "SELECT app_internal.m08_letter_action($1,$2,$3,$4,$5,$6) AS result",
      [sessionDigest(session), input.commandId, input.id, input.action,
        input.action === "send" ? input.recipientId : null, input.version],
    );
    return rows[0].result;
  }

  async processDueLetters(session: string) {
    const rows = await this.run<{ result: Record<string, unknown> }>("SELECT app_internal.process_due_letters($1) AS result", [sessionDigest(session)]);
    return rows[0]?.result ?? { delivered: [], delivered_count: 0, paused: 0 };
  }

  async listMyCapsules(session: string) {
    return this.run("SELECT id,title,state,reveal_mode,unlock_at,timezone,sealed_at,version,anniversary_id,recipient_count::int,item_count::int,created_at FROM app_internal.list_my_capsules($1)", [sessionDigest(session)]);
  }

  async readMyCapsule(session: string, id: string) {
    if (!uuid(id)) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ capsule: unknown }>("SELECT app_internal.read_my_capsule($1,$2) AS capsule", [sessionDigest(session), id]);
    if (!rows[0]?.capsule) throw new AuthProviderError("denied");
    return rows[0].capsule;
  }

  async createCapsuleDraft(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || !boundedText(input.title, 160) ||
      !isoTimestamp(input.unlockAt) || !validTimezone(input.timezone) ||
      !["secret", "countdown"].includes(String(input.revealMode ?? "secret")) ||
      (input.anniversaryId != null && !uuid(input.anniversaryId))) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.create_capsule_draft($1,$2,$3,$4,$5::timestamptz,$6,$7,$8) AS id", [
      sessionDigest(session), input.commandId, input.id, input.title.trim(), input.unlockAt,
      input.timezone, String(input.revealMode ?? "secret"), input.anniversaryId ?? null,
    ]);
    return rows[0];
  }

  async updateCapsuleDraft(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || !boundedText(input.title, 160) ||
      !isoTimestamp(input.unlockAt) || !validTimezone(input.timezone) ||
      !["secret", "countdown"].includes(String(input.revealMode)) ||
      typeof input.expectedVersion !== "number" || !Number.isInteger(input.expectedVersion) || input.expectedVersion < 1)
      throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.update_capsule_draft($1,$2,$3,$4,$5::timestamptz,$6,$7,$8) AS id", [
      sessionDigest(session), input.commandId, input.id, input.title.trim(), input.unlockAt,
      input.timezone, String(input.revealMode), input.expectedVersion,
    ]);
    return rows[0];
  }

  async setCapsuleItem(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || typeof input.position !== "number" ||
      !Number.isInteger(input.position) || !["text", "photo", "video", "link"].includes(String(input.kind)) ||
      (input.mediaResourceId != null && !uuid(input.mediaResourceId))) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.set_capsule_item($1,$2,$3,$4,$5,$6,$7,$8) AS id", [
      sessionDigest(session), input.commandId, input.id, input.position, String(input.kind),
      input.text ?? null, input.mediaResourceId ?? null, input.linkUrl ?? null,
    ]);
    return rows[0];
  }

  async removeCapsuleItem(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || typeof input.position !== "number" ||
      !Number.isInteger(input.position)) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.remove_capsule_item($1,$2,$3,$4) AS id", [
      sessionDigest(session), input.commandId, input.id, input.position,
    ]);
    return rows[0];
  }

  async setCapsuleRecipients(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || !Array.isArray(input.recipientIds) ||
      input.recipientIds.some((id) => !uuid(id)) || input.recipientIds.length > 2) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.set_capsule_recipients($1,$2,$3,$4::uuid[]) AS id", [
      sessionDigest(session), input.commandId, input.id, input.recipientIds,
    ]);
    return rows[0];
  }

  async addCapsuleCollaborator(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || !uuid(input.collaboratorId))
      throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.add_capsule_collaborator($1,$2,$3,$4) AS id", [
      sessionDigest(session), input.commandId, input.id, input.collaboratorId,
    ]);
    return rows[0];
  }

  async confirmCapsule(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || typeof input.revision !== "number" ||
      !Number.isInteger(input.revision) || input.revision < 1) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ confirmed: boolean }>("SELECT app_internal.confirm_capsule($1,$2,$3,$4) AS confirmed", [
      sessionDigest(session), input.commandId, input.id, input.revision,
    ]);
    return { confirmed: rows[0]?.confirmed ?? false };
  }

  async sealCapsuleFull(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) || input.confirmed !== true ||
        !Number.isSafeInteger(input.revision)) throw new AuthProviderError("invalid_input");
    const hash = sessionDigest(session);
    const current = await this.readMyCapsule(session, input.id);
    let pins: CapsuleAsset[] = [];
    if (!record(current)) throw new AuthProviderError("denied");
    if (current.state !== "sealed") {
      const rows = await this.run<{ pins: CapsuleAsset[] }>(
        "SELECT app_internal.m08_capsule_plan($1,$2,$3) AS pins",
        [hash, input.id, input.revision],
      );
      pins = rows[0].pins;
      for (const pin of pins) {
        if (!(await readCapsuleMedia(this.db, session, pin)))
          throw new AuthProviderError("denied");
      }
    }
    const rows = await this.run<{ id: string }>(
      "SELECT app_internal.m08_seal_verified($1,$2,$3,true,$4,$5::jsonb) AS id",
      [hash, input.commandId, input.id, input.revision, JSON.stringify(pins)],
    );
    return rows[0];
  }

  async capsuleAsset(session: string, id: string, position: number, signal: AbortSignal) {
    if (!uuid(id) || !Number.isInteger(position) || position < 0 || position > 99)
      throw new AuthProviderError("denied");
    const resolve = async () => {
      const rows = await this.run<{ pin: CapsuleAsset | null }>(
        "SELECT app_internal.m08_open_asset($1,$2,$3) AS pin",
        [sessionDigest(session), id, position],
      );
      return rows[0]?.pin;
    };
    const pin = await resolve();
    if (!pin) throw new AuthProviderError("denied");
    const result = await readCapsuleMedia(this.db, session, pin, signal);
    if (!result || signal.aborted || JSON.stringify(pin) !== JSON.stringify(await resolve()))
      throw new AuthProviderError("denied");
    return result;
  }

  async pendingResume(session: string) {
    return this.run("SELECT * FROM app_internal.m08_pending_resume($1)", [
      sessionDigest(session),
    ]);
  }

  async consentReconnect(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.id) ||
        !uuid(input.spaceId) || input.confirmed !== true ||
        !Number.isSafeInteger(input.revision))
      throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ result: Record<string, unknown> }>(
      "SELECT app_internal.m08_resume_item($1,$2,$3,$4,$5,$6) AS result",
      [sessionDigest(session), input.commandId, input.id, input.revision, input.spaceId, true],
    );
    return rows[0].result;
  }

  async listTrash(session: string) {
    return this.run("SELECT id,source_type,source_id,title_key,trashed_at,expires_at FROM app_internal.m08_list_trash($1)", [sessionDigest(session)]);
  }

  async trashResource(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.resourceId)) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.m08_trash_resource($1,$2,$3) AS id", [sessionDigest(session), input.commandId, input.resourceId]);
    return rows[0];
  }

  async restoreTrash(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.trashId)) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.m08_restore_trash($1,$2,$3) AS id", [sessionDigest(session), input.commandId, input.trashId]);
    return rows[0];
  }

  async purgeTrash(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.trashId)) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.m08_purge_trash($1,$2,$3) AS id", [sessionDigest(session), input.commandId, input.trashId]);
    return rows[0];
  }

  async listExports(session: string) {
    return this.run("SELECT id,scope,created_at FROM app_internal.m08_list_exports($1)", [sessionDigest(session)]);
  }

  async createExport(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !["personal", "shared"].includes(String(input.scope)))
      throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.m08_export_create($1,$2,$3) AS id", [sessionDigest(session), input.commandId, String(input.scope)]);
    return rows[0];
  }

  async readExport(session: string, jobId: string) {
    if (!uuid(jobId)) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ payload: unknown }>("SELECT app_internal.m08_read_export($1,$2) AS payload", [sessionDigest(session), jobId]);
    if (!rows[0]?.payload) throw new AuthProviderError("denied");
    return rows[0].payload;
  }

  async listBackups(session: string) {
    return this.run("SELECT id,scope,created_at FROM app_internal.m08_list_backups($1)", [sessionDigest(session)]);
  }

  async createBackup(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !["personal", "shared"].includes(String(input.scope)))
      throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ id: string }>("SELECT app_internal.m08_backup_create($1,$2,$3) AS id", [sessionDigest(session), input.commandId, String(input.scope)]);
    return rows[0];
  }

  async restoreBackup(session: string, input: unknown) {
    if (!record(input) || !uuid(input.commandId) || !uuid(input.snapshotId)) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ result: Record<string, unknown> }>("SELECT app_internal.m08_restore_backup($1,$2,$3) AS result", [sessionDigest(session), input.commandId, input.snapshotId]);
    return rows[0]?.result;
  }
}
