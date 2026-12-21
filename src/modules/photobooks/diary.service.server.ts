import "server-only";
import { createHash } from "node:crypto";
import { DatabaseUnavailableError } from "@/server/shared/database.server";
import type { createDatabase } from "@/server/shared/database.server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";

export type DiaryEntry = {
  id: string;
  event_date: string;
  title: string | null;
  body: string;
  mood: string | null;
  tags: string[];
  status: "draft" | "published" | "archived" | "trashed";
  published_at: Date | null;
  created_at: Date;
  updated_at: Date;
  version: number;
};

export type DiaryCursor = { eventDate: string; id: string };
export type DiaryPage = {
  entries: DiaryEntry[];
  nextCursor: DiaryCursor | null;
};

const DIARY_PAGE_SIZE = 100;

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
  const parsed = new Date(`${value}T00:00:00.000Z`);
  return (
    !Number.isNaN(parsed.valueOf()) &&
    parsed.toISOString().slice(0, 10) === value
  );
}

type DiaryDatabaseRow = Omit<DiaryEntry, "event_date" | "version" | "tags"> & {
  event_date: string | Date;
  tags: string[] | null;
  version: number | string;
};

function normalizeDiaryEntry(row: DiaryDatabaseRow): DiaryEntry {
  const eventDate =
    row.event_date instanceof Date
      ? [
          row.event_date.getFullYear(),
          String(row.event_date.getMonth() + 1).padStart(2, "0"),
          String(row.event_date.getDate()).padStart(2, "0"),
        ].join("-")
      : String(row.event_date).slice(0, 10);
  return {
    ...row,
    event_date: eventDate,
    mood: row.mood ?? null,
    tags: Array.isArray(row.tags) ? row.tags : [],
    version: Number(row.version),
  };
}

function fail(error: unknown): never {
  if (error instanceof AuthProviderError) throw error;
  if (
    error instanceof DatabaseUnavailableError &&
    ["conflict", "denied", "invalid_input"].includes(error.reason)
  )
    throw new AuthProviderError(
      error.reason as "conflict" | "denied" | "invalid_input",
    );
  const code = (error as { code?: string }).code;
  if (code === "22023") throw new AuthProviderError("invalid_input");
  if (code === "40001") throw new AuthProviderError("conflict");
  if (code === "42501") throw new AuthProviderError("denied");
  throw error;
}

type DiaryMediaLink = {
  id: string;
  media_id: string;
  variant_id: string | null;
  media_title: string;
  mime_type: string;
  byte_size: string | number;
  created_at: Date;
};
export class DiaryService {
  constructor(private readonly db: ReturnType<typeof createDatabase>) {}

  async create(session: string, input: unknown): Promise<{ id: string }> {
    const tokenHash = sessionDigest(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    const tags = value.tags === undefined ? [] : value.tags;
    const mood = value.mood === undefined ? null : value.mood;
    if (
      Object.keys(value).some(
        (key) =>
          !["commandId", "eventDate", "title", "body", "mood", "tags"].includes(
            key,
          ),
      ) ||
      !uuid(value.commandId) ||
      !validDate(value.eventDate) ||
      (value.title !== undefined &&
        value.title !== null &&
        typeof value.title !== "string") ||
      (typeof value.title === "string" && value.title.length > 300) ||
      typeof value.body !== "string" ||
      value.body.length > 20_000 ||
      (mood !== null &&
        (typeof mood !== "string" || mood.trim().length > 200)) ||
      !Array.isArray(tags) ||
      tags.length > 30 ||
      tags.some(
        (tag) =>
          typeof tag !== "string" ||
          tag.trim().length === 0 ||
          tag.trim().length > 100,
      ) ||
      new Set((tags as string[]).map((tag) => tag.trim().toLowerCase()))
        .size !== tags.length
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ id: string }>(
        "SELECT app_internal.create_diary_entry_with_metadata($1,$2,$3,$4,$5,$6,$7) AS id",
        [
          tokenHash,
          value.commandId,
          value.eventDate,
          typeof value.title === "string"
            ? value.title.trim()
            : (value.title ?? null),
          value.body,
          typeof mood === "string" ? mood.trim() || null : null,
          (tags as string[]).map((tag) => tag.trim()),
        ],
      );
      if (!result.rows[0]?.id) throw new AuthProviderError("denied");
      return { id: result.rows[0].id };
    } catch (error) {
      return fail(error);
    }
  }

  async browse(session: string, input: unknown) {
    const digest = sessionDigest(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const filters = input as Record<string, unknown>;
    const keys = Object.keys(filters);
    const allowed: Record<string, (value: string) => boolean> = {
      status: (v) =>
        ["active", "draft", "published", "archived", "trashed"].includes(v),
      author: (v) => ["all", "mine", "partner"].includes(v),
      access: (v) => ["all", "private", "shared"].includes(v),
      sort: (v) => ["event", "created"].includes(v),
      query: (v) => v.length <= 300,
      mood: (v) => v.length <= 200,
      tag: (v) => v.length <= 100,
      place: (v) => v.length <= 200,
      from: validDate,
      to: validDate,
      before: (v) =>
        /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,6})?(?:Z|[+-]\d\d:\d\d)$/.test(
          v,
        ) && Number.isFinite(Date.parse(v)),
      beforeId: uuid,
      entryId: uuid,
    };
    if (
      keys.some((key) => {
        const value = filters[key];
        return (
          !Object.hasOwn(allowed, key) ||
          typeof value !== "string" ||
          !value.trim() ||
          value.includes("\0") ||
          !allowed[key](value)
        );
      }) ||
      (filters.before === undefined) !== (filters.beforeId === undefined) ||
      (typeof filters.from === "string" &&
        typeof filters.to === "string" &&
        filters.from > filters.to) ||
      (filters.entryId &&
        keys.some((key) => key !== "entryId" && key !== "status"))
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        entry: { id: string; sortKey: string };
      }>("SELECT app_internal.browse_diary($1,$2::jsonb) AS entry", [
        digest,
        JSON.stringify(filters),
      ]);
      const entries = result.rows.slice(0, 25).map((r) => r.entry);
      const last = entries.at(-1);
      return {
        entries,
        nextCursor:
          last && result.rows.length > 25
            ? { before: last.sortKey, beforeId: last.id }
            : null,
      };
    } catch (error) {
      return fail(error);
    }
  }

  async history(session: string, entryId: string, before?: number) {
    const digest = sessionDigest(session);
    if (
      !uuid(entryId) ||
      (before !== undefined && (!Number.isSafeInteger(before) || before < 1))
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ entry: { version: number } }>(
        "SELECT app_internal.read_diary_history($1,$2,$3) AS entry",
        [digest, entryId, before ?? null],
      );
      return {
        entries: result.rows.slice(0, 10).map((r) => r.entry),
        nextVersion:
          result.rows.length > 10 ? result.rows[9].entry.version : null,
      };
    } catch (error) {
      return fail(error);
    }
  }

  async changeAccess(session: string, input: unknown) {
    const digest = sessionDigest(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const data = input as Record<string, unknown>;
    if (
      Object.keys(data).some(
        (k) =>
          ![
            "entryId",
            "commandId",
            "expectedVersion",
            "action",
            "confirmed",
            "spaceId",
            "place",
          ].includes(k),
      ) ||
      !uuid(data.entryId) ||
      !uuid(data.commandId) ||
      data.confirmed !== true ||
      typeof data.expectedVersion !== "number" ||
      !Number.isSafeInteger(data.expectedVersion) ||
      data.expectedVersion < 1 ||
      typeof data.action !== "string" ||
      ![
        "share",
        "revoke",
        "archive",
        "unarchive",
        "trash",
        "restore",
        "place",
      ].includes(data.action) ||
      (data.action === "share"
        ? !uuid(data.spaceId)
        : data.spaceId !== undefined) ||
      (data.action === "place"
        ? typeof data.place !== "string" ||
          data.place.length > 200 ||
          data.place.includes("\0")
        : data.place !== undefined)
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ id: string }>(
        "SELECT app_internal.change_diary_access($1,$2,$3,$4,$5,$6,$7,$8) AS id",
        [
          digest,
          data.commandId,
          data.entryId,
          data.expectedVersion,
          data.action,
          data.spaceId ?? null,
          data.place ?? null,
          true,
        ],
      );
      if (result.rows[0]?.id !== data.entryId)
        throw new AuthProviderError("denied");
      return { id: data.entryId, commandId: data.commandId };
    } catch (error) {
      return fail(error);
    }
  }

  async list(session: string, cursor?: DiaryCursor): Promise<DiaryPage> {
    if (cursor && (!validDate(cursor.eventDate) || !uuid(cursor.id)))
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<DiaryDatabaseRow>(
      "SELECT id,event_date::text AS event_date,title,body,mood,tags,status,published_at,created_at,updated_at,version FROM app_internal.list_diary_entries_editor_page($1,$2,$3,$4)",
      [
        sessionDigest(session),
        cursor?.eventDate ?? null,
        cursor?.id ?? null,
        DIARY_PAGE_SIZE,
      ],
    );
    const rows = result.rows.map(normalizeDiaryEntry);
    const entries = rows.slice(0, DIARY_PAGE_SIZE);
    const last = entries.at(-1);
    return {
      entries,
      nextCursor:
        rows.length > DIARY_PAGE_SIZE && last
          ? { eventDate: last.event_date, id: last.id }
          : null,
    };
  }

  async detail(session: string, entryId: string): Promise<DiaryEntry | null> {
    const tokenHash = sessionDigest(session);
    if (!uuid(entryId)) throw new AuthProviderError("invalid_input");
    const result = await this.db.query<DiaryDatabaseRow>(
      "SELECT id,event_date::text AS event_date,title,body,mood,tags,status,published_at,created_at,updated_at,version FROM app_internal.read_diary_entry_editor($1,$2)",
      [tokenHash, entryId],
    );
    return result.rows[0] ? normalizeDiaryEntry(result.rows[0]) : null;
  }

  async update(
    session: string,
    entryId: string,
    input: unknown,
  ): Promise<{ version: number }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(entryId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    const tags = value.tags === undefined ? [] : value.tags;
    const mood = value.mood === undefined ? null : value.mood;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "expectedVersion",
            "eventDate",
            "title",
            "body",
            "mood",
            "tags",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !validDate(value.eventDate) ||
      (value.title !== undefined &&
        value.title !== null &&
        typeof value.title !== "string") ||
      (typeof value.title === "string" && value.title.length > 300) ||
      typeof value.body !== "string" ||
      value.body.length > 20_000 ||
      (mood !== null &&
        (typeof mood !== "string" || mood.trim().length > 200)) ||
      !Array.isArray(tags) ||
      tags.length > 30 ||
      tags.some(
        (tag) =>
          typeof tag !== "string" ||
          tag.trim().length === 0 ||
          tag.trim().length > 100,
      ) ||
      new Set((tags as string[]).map((tag) => tag.trim().toLowerCase()))
        .size !== tags.length
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ version: string | number }>(
        "SELECT app_internal.update_diary_entry_with_metadata($1,$2,$3,$4,$5,$6,$7,$8,$9) AS version",
        [
          tokenHash,
          value.commandId,
          entryId,
          value.expectedVersion,
          value.eventDate,
          typeof value.title === "string"
            ? value.title.trim()
            : (value.title ?? null),
          value.body,
          typeof mood === "string" ? mood.trim() || null : null,
          (tags as string[]).map((tag) => tag.trim()),
        ],
      );
      if (result.rows[0]?.version === undefined)
        throw new AuthProviderError("denied");
      return { version: Number(result.rows[0].version) };
    } catch (error) {
      return fail(error);
    }
  }

  async publish(
    session: string,
    entryId: string,
    input: unknown,
  ): Promise<{ version: number }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(entryId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) => !["commandId", "expectedVersion"].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ version: string | number }>(
        "SELECT app_internal.publish_diary_entry($1,$2,$3,$4) AS version",
        [tokenHash, value.commandId, entryId, value.expectedVersion],
      );
      if (result.rows[0]?.version === undefined)
        throw new AuthProviderError("denied");
      return { version: Number(result.rows[0].version) };
    } catch (error) {
      return fail(error);
    }
  }

  async mediaLinks(
    session: string,
    entryId: string,
  ): Promise<DiaryMediaLink[]> {
    const tokenHash = sessionDigest(session);
    if (!uuid(entryId)) throw new AuthProviderError("invalid_input");
    const result = await this.db.query<DiaryMediaLink>(
      "SELECT id,media_id,variant_id,media_title,mime_type,byte_size,created_at FROM app_internal.read_diary_media_usage_links($1,$2)",
      [tokenHash, entryId],
    );
    return result.rows;
  }

  async attachMedia(
    session: string,
    entryId: string,
    input: unknown,
  ): Promise<{ usageId: string; version: number }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(entryId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          !["commandId", "expectedVersion", "mediaId", "variantId"].includes(
            key,
          ),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !uuid(value.mediaId) ||
      (value.variantId !== null &&
        value.variantId !== undefined &&
        !uuid(value.variantId))
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        usage_id: string;
        version: string | number;
      }>(
        "SELECT usage_id,version FROM app_internal.attach_diary_media($1,$2,$3,$4,$5,$6)",
        [
          tokenHash,
          value.commandId,
          entryId,
          value.expectedVersion,
          value.mediaId,
          value.variantId ?? null,
        ],
      );
      const row = result.rows[0];
      if (!row?.usage_id || row.version === undefined)
        throw new AuthProviderError("denied");
      return { usageId: row.usage_id, version: Number(row.version) };
    } catch (error) {
      return fail(error);
    }
  }

  async unlinkMedia(
    session: string,
    entryId: string,
    input: unknown,
  ): Promise<{ version: number }> {
    const tokenHash = sessionDigest(session);
    if (
      !uuid(entryId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) => !["commandId", "expectedVersion", "usageId"].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !Number.isSafeInteger(value.expectedVersion) ||
      Number(value.expectedVersion) < 1 ||
      !uuid(value.usageId)
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{ version: string | number }>(
        "SELECT app_internal.unlink_diary_media($1,$2,$3,$4,$5) AS version",
        [
          tokenHash,
          value.commandId,
          entryId,
          value.expectedVersion,
          value.usageId,
        ],
      );
      if (result.rows[0]?.version === undefined)
        throw new AuthProviderError("denied");
      return { version: Number(result.rows[0].version) };
    } catch (error) {
      return fail(error);
    }
  }

  private snapshotInput(entryId: string, input: unknown, insert: boolean) {
    if (
      !uuid(entryId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    const keys = ["bookId", "pageId", "mediaUsageIds"];
    if (insert)
      keys.push("commandId", "confirmation", "confirmedSharedSnapshot");
    if (
      Object.keys(value).some((key) => !keys.includes(key)) ||
      !uuid(value.bookId) ||
      (value.pageId !== null && !uuid(value.pageId)) ||
      !Array.isArray(value.mediaUsageIds) ||
      value.mediaUsageIds.length > 30 ||
      !value.mediaUsageIds.every(uuid) ||
      new Set(value.mediaUsageIds).size !== value.mediaUsageIds.length
    )
      throw new AuthProviderError("invalid_input");
    return value;
  }

  async previewPhotobookSnapshot(
    session: string,
    entryId: string,
    input: unknown,
  ) {
    const value = this.snapshotInput(entryId, input, false);
    try {
      const result = await this.db.query<{ preview: unknown }>(
        "SELECT app_internal.preview_diary_snapshot($1,$2,$3,$4,$5::uuid[]) AS preview",
        [
          sessionDigest(session),
          entryId,
          value.bookId,
          value.pageId,
          value.mediaUsageIds,
        ],
      );
      const preview = result.rows[0]?.preview;
      if (!preview) throw new AuthProviderError("denied");
      return preview;
    } catch (error) {
      return fail(error);
    }
  }

  async createPhotobookSnapshot(
    session: string,
    entryId: string,
    input: unknown,
  ) {
    const value = this.snapshotInput(entryId, input, true);
    if (
      !uuid(value.commandId) ||
      value.confirmedSharedSnapshot !== true ||
      typeof value.confirmation !== "string" ||
      !/^[a-f0-9]{64}$/.test(value.confirmation)
    )
      throw new AuthProviderError("invalid_input");
    try {
      const result = await this.db.query<{
        snapshot_id: string;
        page_id: string;
        page_version: string | number;
      }>(
        "SELECT * FROM app_internal.insert_confirmed_diary_snapshot($1,$2,$3,$4,$5,$6::uuid[],$7)",
        [
          sessionDigest(session),
          value.commandId,
          entryId,
          value.bookId,
          value.pageId,
          value.mediaUsageIds,
          value.confirmation,
        ],
      );
      const row = result.rows[0];
      if (!row?.snapshot_id || !row.page_id || row.page_version === undefined)
        throw new AuthProviderError("denied");
      return {
        snapshotId: row.snapshot_id,
        pageId: row.page_id,
        pageVersion: Number(row.page_version),
      };
    } catch (error) {
      return fail(error);
    }
  }
}
