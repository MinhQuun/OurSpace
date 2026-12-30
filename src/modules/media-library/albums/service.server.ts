import "server-only";
import { createHash } from "node:crypto";
import type { createDatabase } from "@/server/shared/database.server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";

export type AlbumItem = {
  id: string;
  title: string;
  description: string | null;
  created_by: string;
  created_at: Date;
  version: number;
};
export type AlbumCreateInput = {
  commandId: string;
  title: string;
  description?: string | null;
};
export type AlbumMediaInput = {
  commandId: string;
  albumId: string;
  mediaId: string;
};
const uuid = (value: unknown): value is string =>
  typeof value === "string" &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
function digest(session: string) {
  if (
    !/^[A-Za-z0-9_-]{43}$/.test(session) ||
    Buffer.from(session, "base64url").toString("base64url") !== session
  )
    throw new AuthProviderError("denied");
  return createHash("sha256").update(session).digest("hex");
}
export class AlbumService {
  constructor(private readonly db: ReturnType<typeof createDatabase>) {}
  async create(
    session: string,
    input: AlbumCreateInput,
  ): Promise<{ id: string }> {
    const hash = digest(session);
    if (
      !input ||
      typeof input !== "object" ||
      Array.isArray(input) ||
      Object.keys(input).some(
        (key) => !["commandId", "title", "description"].includes(key),
      ) ||
      !uuid(input.commandId) ||
      typeof input.title !== "string" ||
      !input.title.trim() ||
      input.title.trim().length > 200 ||
      (input.description !== undefined &&
        input.description !== null &&
        typeof input.description !== "string")
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.register_album($1,$2,$3,$4) AS id",
      [hash, input.commandId, input.title.trim(), input.description ?? null],
    );
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return { id: result.rows[0].id };
  }
  async update(session: string, input: unknown) {
    const hash = digest(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).sort().join(",") !==
        "albumId,commandId,description,title,version" ||
      !uuid(value.commandId) ||
      !uuid(value.albumId) ||
      typeof value.title !== "string" ||
      !value.title.trim() ||
      value.title.trim().length > 200 ||
      (value.description !== null && typeof value.description !== "string") ||
      typeof value.version !== "string" ||
      !/^[1-9][0-9]{0,18}$/.test(value.version) ||
      BigInt(value.version) > 9223372036854775807n
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.update_album_metadata($1,$2,$3,$4,$5,$6) AS id",
      [
        hash,
        value.commandId,
        value.albumId,
        value.version,
        value.title.trim(),
        value.description,
      ],
    );
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return { id: result.rows[0].id };
  }
  async trash(session: string, input: unknown) {
    const hash = digest(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).sort().join(",") !==
        "albumId,commandId,confirmed,version" ||
      !uuid(value.commandId) ||
      !uuid(value.albumId) ||
      value.confirmed !== true ||
      typeof value.version !== "string" ||
      !/^[1-9][0-9]{0,18}$/.test(value.version) ||
      BigInt(value.version) > 9223372036854775807n
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.trash_album($1,$2,$3,$4,$5) AS id",
      [hash, value.commandId, value.albumId, value.version, value.confirmed],
    );
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return { id: result.rows[0].id };
  }
  async cover(session: string, input: unknown) {
    const hash = digest(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).sort().join(",") !==
        "albumId,commandId,mediaId,version" ||
      !uuid(value.commandId) ||
      !uuid(value.albumId) ||
      (value.mediaId !== null && !uuid(value.mediaId)) ||
      typeof value.version !== "string" ||
      !/^[1-9][0-9]{0,18}$/.test(value.version) ||
      BigInt(value.version) > 9223372036854775807n
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.set_album_cover($1,$2,$3,$4,$5) AS id",
      [hash, value.commandId, value.albumId, value.version, value.mediaId],
    );
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return { id: result.rows[0].id };
  }
  async detail(session: string, id: string) {
    const hash = digest(session);
    if (!uuid(id)) throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{
      id: string;
      title: string;
      description: string | null;
      version: string;
      can_edit: boolean;
      is_shared: boolean;
      cover_media_id: string | null;
      can_trash: boolean;
    }>(
      "SELECT d.*,app_internal.read_album_cover($1,$2) AS cover_media_id,app_internal.album_can_trash($1,$2) AS can_trash FROM app_internal.read_album_detail($1,$2) d",
      [hash, id],
    );
    return result.rows[0] ?? null;
  }
  async list(session: string): Promise<AlbumItem[]> {
    const hash = digest(session);
    const result = await this.db.query<AlbumItem>(
      "SELECT id,title,description,created_by,created_at,version FROM app_internal.list_albums($1)",
      [hash],
    );
    return result.rows;
  }
  async library(session: string, params: URLSearchParams) {
    const hash = digest(session);
    const scope = params.get("scope") ?? "all",
      search = (params.get("q") ?? "").trim(),
      sort = params.get("sort") ?? "updated";
    if (
      !["all", "mine", "shared", "received"].includes(scope) ||
      !["name", "created", "updated"].includes(sort) ||
      search.length > 200
    )
      throw new AuthProviderError("invalid_input");
    let key: string | null = null,
      id: string | null = null;
    const after = params.get("after");
    if (after !== null) {
      try {
        if (after.length > 3000 || !/^[A-Za-z0-9_-]+$/.test(after))
          throw new Error();
        const decoded = Buffer.from(after, "base64url");
        if (decoded.toString("base64url") !== after) throw new Error();
        const value = JSON.parse(
          new TextDecoder("utf-8", { fatal: true }).decode(decoded),
        );
        if (
          !value ||
          Array.isArray(value) ||
          Object.keys(value).sort().join(",") !== "id,key,q,scope,sort" ||
          value.scope !== scope ||
          value.q !== search ||
          value.sort !== sort ||
          !uuid(value.id) ||
          typeof value.key !== "string" ||
          value.key.length > 200 ||
          (sort !== "name" &&
            !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6}$/.test(value.key))
        )
          throw new Error();
        key = value.key;
        id = value.id;
      } catch {
        throw new AuthProviderError("invalid_input");
      }
    }
    const result = await this.db.query<{
      id: string;
      title: string;
      description: string | null;
      owner_id: string;
      created_at: Date;
      updated_at: Date;
      is_shared: boolean;
      cover_media_id: string | null;
      access_role: string;
      page_key: string;
    }>("SELECT * FROM app_internal.album_gallery_page($1,$2,$3,$4,$5,$6)", [
      hash,
      scope,
      search,
      sort,
      key,
      id,
    ]);
    const rows = result.rows.slice(0, 50),
      last = rows.at(-1);
    return {
      albums: rows.map(({ page_key, ...card }) => {
        void page_key;
        return card;
      }),
      nextCursor:
        result.rows.length > 50 && last
          ? Buffer.from(
              JSON.stringify({
                scope,
                q: search,
                sort,
                key: last.page_key,
                id: last.id,
              }),
            ).toString("base64url")
          : null,
    };
  }
  async choices(session: string, after?: string, editable = false) {
    const hash = digest(session);
    if (after !== undefined && !uuid(after))
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{
      id: string;
      title: string;
      is_shared?: boolean;
    }>(
      editable
        ? "SELECT id,title,is_shared FROM app_internal.list_editable_album_choices($1,$2)"
        : "SELECT id,title FROM app_internal.list_album_choices($1,$2)",
      [hash, after ?? null],
    );
    const albums = result.rows.slice(0, 50);
    return {
      albums,
      nextCursor: result.rows.length > 50 ? albums[albums.length - 1].id : null,
    };
  }
  async decide(session: string, input: unknown) {
    const hash = digest(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      (Object.keys(value).sort().join(",") !==
        "albumId,commandId,confirmed,mediaId,mode,sourceVersion" &&
        Object.keys(value).sort().join(",") !==
          "albumId,canDownload,commandId,confirmed,mediaId,mode,sourceVersion") ||
      !uuid(value.commandId) ||
      !uuid(value.albumId) ||
      !uuid(value.mediaId) ||
      value.confirmed !== true ||
      (value.canDownload !== undefined &&
        typeof value.canDownload !== "boolean") ||
      !["private", "share_existing", "shared_copy"].includes(
        value.mode as string,
      ) ||
      (value.sourceVersion !== null &&
        (typeof value.sourceVersion !== "string" ||
          !/^[1-9][0-9]{0,18}$/.test(value.sourceVersion) ||
          BigInt(value.sourceVersion) > 9223372036854775807n)) ||
      (value.mode !== "private" && value.sourceVersion === null)
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.add_media_to_album_decision($1,$2,$3,$4,$5,$6,$7,$8) AS id",
      [
        hash,
        value.commandId,
        value.albumId,
        value.mediaId,
        value.mode,
        value.sourceVersion,
        value.confirmed,
        value.canDownload ?? false,
      ],
    );
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return { id: result.rows[0].id };
  }
  async addMedia(session: string, input: AlbumMediaInput): Promise<void> {
    const hash = digest(session);
    if (
      !input ||
      typeof input !== "object" ||
      Array.isArray(input) ||
      Object.keys(input).some(
        (key) => !["commandId", "albumId", "mediaId"].includes(key),
      ) ||
      !uuid(input.commandId) ||
      !uuid(input.albumId) ||
      !uuid(input.mediaId)
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ ok: boolean }>(
      "SELECT app_internal.add_media_to_album($1,$2,$3,$4) AS ok",
      [hash, input.commandId, input.albumId, input.mediaId],
    );
    if (!result.rows[0]?.ok) throw new AuthProviderError("denied");
  }
  async reorder(session: string, input: unknown): Promise<{ id: string }> {
    const hash = digest(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).sort().join(",") !==
        "albumId,commandId,mediaIds,version" ||
      !uuid(value.commandId) ||
      !uuid(value.albumId) ||
      typeof value.version !== "string" ||
      !/^[1-9][0-9]{0,18}$/.test(value.version) ||
      BigInt(value.version) > 9223372036854775807n ||
      !Array.isArray(value.mediaIds) ||
      value.mediaIds.some((id) => !uuid(id))
    )
      throw new AuthProviderError("invalid_input");
    const mediaIds = (value.mediaIds as string[]).map((id) => id.toLowerCase());
    if (new Set(mediaIds).size !== mediaIds.length)
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.reorder_album_media($1,$2,$3,$4,$5::uuid[]) AS id",
      [hash, value.commandId, value.albumId, value.version, mediaIds],
    );
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return { id: result.rows[0].id };
  }
  async removeMedia(session: string, input: AlbumMediaInput): Promise<void> {
    const hash = digest(session);
    if (
      !input ||
      typeof input !== "object" ||
      Array.isArray(input) ||
      Object.keys(input).some(
        (key) => !["commandId", "albumId", "mediaId"].includes(key),
      ) ||
      !uuid(input.commandId) ||
      !uuid(input.albumId) ||
      !uuid(input.mediaId)
    )
      throw new AuthProviderError("invalid_input");
    await this.db.query(
      "SELECT app_internal.remove_media_from_album($1,$2,$3,$4)",
      [hash, input.commandId, input.albumId, input.mediaId],
    );
  }
}
