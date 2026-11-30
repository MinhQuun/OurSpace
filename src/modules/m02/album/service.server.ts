import "server-only";
import { createHash } from "node:crypto";
import type { createDatabase } from "../../../server/database.server";
import { AuthProviderError } from "../../m10/auth/provider.server";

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
  async create(session: string, input: AlbumCreateInput): Promise<{ id: string }> {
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
    if (Object.keys(value).sort().join(",") !== "albumId,commandId,description,title,version" ||
      !uuid(value.commandId) || !uuid(value.albumId) ||
      typeof value.title !== "string" || !value.title.trim() || value.title.trim().length > 200 ||
      (value.description !== null && typeof value.description !== "string") ||
      typeof value.version !== "string" || !/^[1-9][0-9]{0,18}$/.test(value.version) ||
      BigInt(value.version) > 9223372036854775807n)
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.update_album_metadata($1,$2,$3,$4,$5,$6) AS id",
      [hash,value.commandId,value.albumId,value.version,value.title.trim(),value.description]);
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return { id: result.rows[0].id };
  }
  async trash(session: string, input: unknown) {
    const hash = digest(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (Object.keys(value).sort().join(",") !== "albumId,commandId,confirmed,version" ||
      !uuid(value.commandId) || !uuid(value.albumId) || value.confirmed !== true ||
      typeof value.version !== "string" || !/^[1-9][0-9]{0,18}$/.test(value.version) ||
      BigInt(value.version) > 9223372036854775807n)
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{id:string}>(
      "SELECT app_internal.trash_album($1,$2,$3,$4,$5) AS id",
      [hash,value.commandId,value.albumId,value.version,value.confirmed]);
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return {id:result.rows[0].id};
  }
  async cover(session: string, input: unknown) {
    const hash = digest(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (Object.keys(value).sort().join(",") !== "albumId,commandId,mediaId,version" ||
      !uuid(value.commandId) || !uuid(value.albumId) ||
      (value.mediaId !== null && !uuid(value.mediaId)) ||
      typeof value.version !== "string" || !/^[1-9][0-9]{0,18}$/.test(value.version) ||
      BigInt(value.version) > 9223372036854775807n)
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{id:string}>(
      "SELECT app_internal.set_album_cover($1,$2,$3,$4,$5) AS id",
      [hash,value.commandId,value.albumId,value.version,value.mediaId]);
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return {id:result.rows[0].id};
  }
  async detail(session: string, id: string) {
    const hash = digest(session);
    if (!uuid(id)) throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{
      id: string; title: string; description: string | null;
      version: string; can_edit: boolean; is_shared: boolean; cover_media_id: string | null; can_trash: boolean;
    }>("SELECT d.*,app_internal.read_album_cover($1,$2) AS cover_media_id,app_internal.album_can_trash($1,$2) AS can_trash FROM app_internal.read_album_detail($1,$2) d", [hash,id]);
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
  async choices(session: string, after?: string, editable = false) {
    const hash = digest(session);
    if(after !== undefined && !uuid(after)) throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{id:string;title:string;is_shared?:boolean}>(
      editable ? "SELECT id,title,is_shared FROM app_internal.list_editable_album_choices($1,$2)" : "SELECT id,title FROM app_internal.list_album_choices($1,$2)",[hash,after ?? null]);
    const albums=result.rows.slice(0,50);
    return {albums,nextCursor:result.rows.length>50 ? albums[albums.length-1].id : null};
  }
  async decide(session: string, input: unknown) {
    const hash=digest(session);
    if(!input||typeof input!=="object"||Array.isArray(input))throw new AuthProviderError("invalid_input");
    const value=input as Record<string,unknown>;
    if(Object.keys(value).sort().join(",")!=="albumId,commandId,confirmed,mediaId,mode,sourceVersion"||
      !uuid(value.commandId)||!uuid(value.albumId)||!uuid(value.mediaId)||value.confirmed!==true||
      !["private","share_existing","shared_copy"].includes(value.mode as string)||
      (value.sourceVersion!==null&&(typeof value.sourceVersion!=="string"||! /^[1-9][0-9]{0,18}$/.test(value.sourceVersion)||BigInt(value.sourceVersion)>9223372036854775807n))||
      (value.mode!=="private"&&value.sourceVersion===null))throw new AuthProviderError("invalid_input");
    const result=await this.db.query<{id:string}>(
      "SELECT app_internal.add_media_to_album_decision($1,$2,$3,$4,$5,$6,$7) AS id",
      [hash,value.commandId,value.albumId,value.mediaId,value.mode,value.sourceVersion,value.confirmed]);
    if(!result.rows[0]?.id)throw new AuthProviderError("denied");
    return {id:result.rows[0].id};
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
