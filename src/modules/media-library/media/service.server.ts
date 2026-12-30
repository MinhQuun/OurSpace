import "server-only";
import { createHash } from "node:crypto";
import type { createDatabase } from "@/server/shared/database.server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";

export type MediaItem = {
  id: string;
  title: string;
  mime_type: string;
  uploaded_by: string;
  created_at: Date;
  byte_size: number;
  sha256: string;
};
type MediaStorageDashboardRow = {
  photo_count: string;
  video_count: string;
  logical_asset_count: string;
  trash_asset_count: string;
  original_bytes: string;
  preview_variant_bytes: string;
  trash_bytes: string;
  total_bytes: string;
  recent_uploads: Array<{
    id: string;
    title: string;
    mimeType: string;
    createdAt: string;
  }>;
};
type MediaPickerVariantRow = {
  media_id: string;
  variant_id: string;
  source_variant_id: string | null;
  mime_type: string;
  byte_size: string;
  created_at: Date;
};
export type MediaRegisterInput = {
  commandId: string;
  title: string;
  mimeType: string;
  bucket: string;
  objectKey: string;
  byteSize: number;
  sha256: string;
};
export type MediaShareInput = {
  commandId: string;
  mediaId: string;
  granteeId: string;
  spaceId: string;
  mode: "private" | "share_existing" | "shared_copy";
  version: number;
  confirmed: boolean;
  canDownload?: boolean;
};
export type MediaTrashInput = {
  commandId: string;
  mediaId: string;
  version: string;
  confirmed: true;
};
export type MediaUsageModule = "M01" | "M03" | "M04" | "M05" | "M08" | "M10";
export type MediaUsageType =
  | "photobook_page"
  | "diary_entry"
  | "place"
  | "visit"
  | "date_plan"
  | "trip"
  | "activity"
  | "trip_recap"
  | "event"
  | "anniversary"
  | "moment"
  | "capsule"
  | "avatar"
  | "cover";
export type MediaUsageLinkInput = {
  commandId: string;
  mediaId: string;
  variantId: string | null;
  consumerModule: MediaUsageModule;
  consumerResourceId: string;
  placementId: string;
  usageType: MediaUsageType;
  confirmed: true;
};
const mediaUsageModuleByType: Record<MediaUsageType, MediaUsageModule> = {
  photobook_page: "M01",
  diary_entry: "M01",
  place: "M03",
  visit: "M03",
  date_plan: "M03",
  trip: "M04",
  activity: "M04",
  trip_recap: "M04",
  event: "M05",
  anniversary: "M05",
  moment: "M08",
  capsule: "M08",
  avatar: "M10",
  cover: "M10",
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
export class MediaService {
  constructor(private readonly db: ReturnType<typeof createDatabase>) {}

  async storageDashboard(session: string) {
    const result = await this.db.query<MediaStorageDashboardRow>(
      "SELECT * FROM app_internal.media_storage_dashboard($1)",
      [digest(session)],
    );
    const row = result.rows[0];
    if (!row) throw new AuthProviderError("denied");
    return {
      scope: "owned" as const,
      counts: {
        photos: row.photo_count,
        videos: row.video_count,
        logicalAssets: row.logical_asset_count,
        trashAssets: row.trash_asset_count,
      },
      storage: {
        originalBytes: row.original_bytes,
        previewVariantBytes: row.preview_variant_bytes,
        trashBytes: row.trash_bytes,
        totalBytes: row.total_bytes,
      },
      recentUploads: row.recent_uploads,
    };
  }

  async linkUsage(session: string, input: MediaUsageLinkInput) {
    const hash = digest(session);
    if (
      !input ||
      !uuid(input.commandId) ||
      !uuid(input.mediaId) ||
      (input.variantId !== null && !uuid(input.variantId)) ||
      !uuid(input.consumerResourceId) ||
      !uuid(input.placementId) ||
      mediaUsageModuleByType[input.usageType] !== input.consumerModule ||
      input.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.register_media_usage_link($1,$2,$3,$4,$5,$6,$7,$8,$9) AS id",
      [
        hash,
        input.commandId,
        input.mediaId,
        input.variantId,
        input.consumerModule,
        input.consumerResourceId,
        input.placementId,
        input.usageType,
        input.confirmed,
      ],
    );
    const row = result.rows[0];
    if (!row?.id) throw new DatabaseUnavailableError("unavailable");
    return { id: row.id };
  }

  async dependencies(session: string, mediaId: string) {
    const { rows } = await this.db.query<{ usage_types: string[]; missing_types: string[] }>(
      "SELECT * FROM app_internal.media_dependency_summary($1,$2)",
      [digest(session), mediaId],
    );
    if (rows[0]) return { usageTypes: rows[0].usage_types, missingTypes: rows[0].missing_types };
    const links = await this.usageLinks(session, mediaId);
    return { usageTypes: [...new Set(links.map((link) => link.usageType))], missingTypes: [] };
  }

  async usageLinks(session: string, mediaId: string) {
    if (!uuid(mediaId)) throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{
      id: string;
      media_id: string;
      variant_id: string | null;
      consumer_module: MediaUsageModule;
      consumer_resource_id: string;
      placement_id: string;
      usage_type: MediaUsageType;
      created_at: Date;
    }>("SELECT * FROM app_internal.read_media_usage_links($1,$2)", [
      digest(session),
      mediaId,
    ]);
    return result.rows.map((row) => ({
      id: row.id,
      mediaId: row.media_id,
      variantId: row.variant_id,
      consumerModule: row.consumer_module,
      consumerResourceId: row.consumer_resource_id,
      placementId: row.placement_id,
      usageType: row.usage_type,
      createdAt: row.created_at,
    }));
  }

  async revokeUsage(
    session: string,
    input: { commandId: string; usageId: string; confirmed: true },
  ) {
    const hash = digest(session);
    if (
      !input ||
      !uuid(input.commandId) ||
      !uuid(input.usageId) ||
      input.confirmed !== true
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.revoke_media_usage_link($1,$2,$3,$4) AS id",
      [hash, input.commandId, input.usageId, input.confirmed],
    );
    const row = result.rows[0];
    if (!row?.id) throw new DatabaseUnavailableError("unavailable");
    return { id: row.id };
  }
  async picker(
    session: string,
    input: {
      after?: string;
      query?: string;
      tag?: string;
      type?: string;
      album?: string;
      mediaIds?: string[];
    },
  ) {
    const hash = digest(session);
    if (input.mediaIds !== undefined) {
      if (
        !Array.isArray(input.mediaIds) ||
        input.mediaIds.length < 1 ||
        input.mediaIds.length > 1000 ||
        input.mediaIds.some((id) => !uuid(id)) ||
        new Set(input.mediaIds).size !== input.mediaIds.length
      )
        throw new AuthProviderError("invalid_input");
      const result = await this.db.query<{
        media_id: string;
        media_title: string;
        variant_id: string;
        mime_type: string;
        byte_size: string;
      }>(
        "SELECT * FROM app_internal.list_media_export_variant_choices($1,$2::uuid[])",
        [hash, input.mediaIds],
      );
      const byMedia = new Map<
        string,
        {
          title: string;
          variants: Array<{ id: string; mimeType: string; byteSize: number }>;
        }
      >();
      for (const variant of result.rows) {
        const current = byMedia.get(variant.media_id) ?? {
          title: variant.media_title,
          variants: [],
        };
        current.variants.push({
          id: variant.variant_id,
          mimeType: variant.mime_type,
          byteSize: Number(variant.byte_size),
        });
        byMedia.set(variant.media_id, current);
      }
      return {
        variantOptions: input.mediaIds.map((mediaId) => ({
          mediaId,
          title: byMedia.get(mediaId)?.title ?? "",
          variants: byMedia.get(mediaId)?.variants ?? [],
        })),
      };
    }
    const page = await this.page(
      session,
      input.after,
      false,
      input.query,
      input.tag,
      input.type,
      undefined,
      undefined,
      undefined,
      undefined,
      undefined,
      undefined,
      input.album,
      undefined,
      undefined,
      "uploaded",
    );
    const mediaIds = page.media.map((item) => item.id);
    const variants = mediaIds.length
      ? await this.db.query<MediaPickerVariantRow>(
          "SELECT * FROM app_internal.list_media_picker_variants($1,$2::uuid[])",
          [hash, mediaIds],
        )
      : { rows: [] as MediaPickerVariantRow[] };
    const byMedia = new Map<string, MediaPickerVariantRow[]>();
    for (const variant of variants.rows) {
      const current = byMedia.get(variant.media_id) ?? [];
      current.push(variant);
      byMedia.set(variant.media_id, current);
    }
    return {
      media: page.media.map((item) => ({
        ...item,
        variants: (byMedia.get(item.id) ?? []).map((variant) => ({
          id: variant.variant_id,
          sourceVariantId: variant.source_variant_id,
          mimeType: variant.mime_type,
          byteSize: variant.byte_size,
          createdAt: variant.created_at,
        })),
      })),
      nextCursor: page.nextCursor,
    };
  }

  async createExportRequest(
    session: string,
    input: {
      commandId: string;
      scope: "selection" | "album" | "library";
      albumId: string | null;
      mediaIds: string[];
      variantChoices?: Array<{ mediaId: string; variantId: string }>;
    },
  ): Promise<string> {
    const hash = digest(session);
    const variantChoices = input.variantChoices ?? [];
    if (
      !uuid(input.commandId) ||
      !["selection", "album", "library"].includes(input.scope) ||
      (input.albumId !== null && !uuid(input.albumId)) ||
      !Array.isArray(input.mediaIds) ||
      input.mediaIds.some((id) => !uuid(id)) ||
      !Array.isArray(variantChoices) ||
      variantChoices.length > 65534 ||
      variantChoices.some(
        (choice) =>
          !choice ||
          typeof choice !== "object" ||
          Object.keys(choice).sort().join(",") !== "mediaId,variantId" ||
          !uuid(choice.mediaId) ||
          !uuid(choice.variantId),
      ) ||
      new Set(variantChoices.map((choice) => choice.mediaId)).size !==
        variantChoices.length ||
      (input.scope === "selection" &&
        variantChoices.some(
          (choice) => !input.mediaIds.includes(choice.mediaId),
        ))
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ create_media_export_request: string }>(
      "SELECT app_internal.create_media_export_request($1,$2,$3,$4,$5::uuid[],$6::jsonb) AS create_media_export_request",
      [
        hash,
        input.commandId,
        input.scope,
        input.albumId,
        input.mediaIds,
        JSON.stringify(variantChoices),
      ],
    );
    const id = result.rows[0]?.create_media_export_request;
    if (!id) throw new AuthProviderError("unavailable");
    return id;
  }

  async listExportRequests(session: string): Promise<
    Array<{
      id: string;
      scope: "selection" | "album" | "library";
      status:
        | "queued"
        | "processing"
        | "completed"
        | "failed"
        | "cancelled"
        | "expired";
      item_count: number;
      exported_count: number;
      skipped_count: number;
      created_at: string;
      completed_at: string | null;
      expires_at: string | null;
      parts: Array<{ partNumber: number; expiresAt: string }>;
    }>
  > {
    const hash = digest(session);
    const result = await this.db.query<{
      id: string;
      scope: "selection" | "album" | "library";
      status:
        | "queued"
        | "processing"
        | "completed"
        | "failed"
        | "cancelled"
        | "expired";
      item_count: string | number;
      exported_count: string | number;
      skipped_count: string | number;
      created_at: string;
      completed_at: string | null;
      expires_at: string | null;
      parts: Array<{ partNumber: number; expiresAt: string }>;
    }>(
      "SELECT id,scope,status,item_count,exported_count,skipped_count,created_at,completed_at,expires_at,parts FROM app_internal.list_media_export_progress($1)",
      [hash],
    );
    return result.rows.map((row) => {
      const item_count = Number(row.item_count);
      const exported_count = Number(row.exported_count);
      const skipped_count = Number(row.skipped_count);
      if (
        ![item_count, exported_count, skipped_count].every(Number.isSafeInteger)
      )
        throw new Error("Media export count exceeds the safe response range");
      return {
        ...row,
        item_count,
        exported_count,
        skipped_count,
        parts: row.parts ?? [],
      };
    });
  }

  async cancelExportRequest(session: string, jobId: string): Promise<boolean> {
    if (!uuid(jobId)) throw new AuthProviderError("invalid_input");
    const hash = digest(session);
    const result = await this.db.query<{
      cancel_media_export_request: boolean;
    }>(
      "SELECT app_internal.cancel_media_export_request($1,$2) AS cancel_media_export_request",
      [hash, jobId],
    );
    return result.rows[0]?.cancel_media_export_request === true;
  }

  async albumMetadata(session: string, albumId: string) {
    if (!uuid(albumId)) throw new AuthProviderError("invalid_input");
    const items: Array<{
      id: string;
      title: string;
      mimeType: string;
      createdAt: string;
      byteSize: number;
    }> = [];
    const seenIds = new Set<string>();
    const seenCursors = new Set<string>();
    let after: string | undefined;
    for (;;) {
      const page = await this.page(
        session,
        after,
        false,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        albumId,
        undefined,
        undefined,
        "uploaded",
      );
      for (const item of page.media) {
        if (seenIds.has(item.id)) throw new AuthProviderError("unavailable");
        seenIds.add(item.id);
        items.push({
          id: item.id,
          title: item.title,
          mimeType: item.mimeType,
          createdAt: item.createdAt,
          byteSize: item.byteSize,
        });
      }
      if (!page.nextCursor) break;
      if (seenCursors.has(page.nextCursor))
        throw new AuthProviderError("unavailable");
      seenCursors.add(page.nextCursor);
      after = page.nextCursor;
    }
    return items;
  }

  async register(
    session: string,
    input: MediaRegisterInput,
  ): Promise<{ id: string }> {
    const hash = digest(session);
    if (
      !input ||
      typeof input !== "object" ||
      Array.isArray(input) ||
      Object.keys(input).some(
        (key) =>
          ![
            "commandId",
            "title",
            "mimeType",
            "bucket",
            "objectKey",
            "byteSize",
            "sha256",
          ].includes(key),
      ) ||
      !uuid(input.commandId) ||
      typeof input.title !== "string" ||
      !input.title.trim() ||
      input.title.trim().length > 200 ||
      typeof input.mimeType !== "string" ||
      !input.mimeType.trim() ||
      typeof input.bucket !== "string" ||
      !/^[a-z][a-z0-9-]{0,62}$/.test(input.bucket) ||
      !uuid(input.objectKey) ||
      !Number.isSafeInteger(input.byteSize) ||
      input.byteSize < 0 ||
      typeof input.sha256 !== "string" ||
      !/^[a-f0-9]{64}$/.test(input.sha256)
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.register_media($1,$2,$3,$4,$5,$6,$7,$8) AS id",
      [
        hash,
        input.commandId,
        input.title.trim(),
        input.mimeType.trim(),
        input.bucket,
        input.objectKey,
        input.byteSize,
        input.sha256,
      ],
    );
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return { id: result.rows[0].id };
  }
  async updateMetadata(session: string, mediaId: string, input: unknown) {
    const hash = digest(session);
    if (
      !uuid(mediaId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).sort().join(",") !==
        "commandId,description,spaceId,title,version" ||
      !uuid(value.commandId) ||
      (value.spaceId !== null && !uuid(value.spaceId)) ||
      typeof value.version !== "string" ||
      !/^[1-9][0-9]{0,18}$/.test(value.version) ||
      BigInt(value.version) >= 9223372036854775807n ||
      typeof value.title !== "string" ||
      !value.title.trim() ||
      Array.from(value.title.trim()).length > 200 ||
      (value.description !== null && typeof value.description !== "string")
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.update_media_metadata($1,$2,$3,$4,$5,$6,$7) AS id",
      [
        hash,
        value.commandId,
        mediaId,
        value.spaceId,
        value.version,
        value.title,
        value.description,
      ],
    );
    return { mediaId: result.rows[0].id };
  }
  async updateMemoryDate(session: string, mediaId: string, input: unknown) {
    const hash = digest(session);
    if (
      !uuid(mediaId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).sort().join(",") !==
        "commandId,memoryDate,spaceId,version" ||
      !uuid(value.commandId) ||
      (value.spaceId !== null && !uuid(value.spaceId)) ||
      typeof value.version !== "string" ||
      !/^[1-9][0-9]{0,18}$/.test(value.version) ||
      BigInt(value.version) >= 9223372036854775807n
    )
      throw new AuthProviderError("invalid_input");
    if (value.memoryDate !== null) {
      if (
        typeof value.memoryDate !== "string" ||
        !/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(value.memoryDate)
      )
        throw new AuthProviderError("invalid_input");
      const [year, month, day] = value.memoryDate.split("-").map(Number);
      const leap = year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0);
      const days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
      if (
        year < 1 ||
        month < 1 ||
        month > 12 ||
        day < 1 ||
        day > days[month - 1]
      )
        throw new AuthProviderError("invalid_input");
    }
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.update_media_memory_date($1,$2,$3,$4,$5,$6) AS id",
      [
        hash,
        value.commandId,
        mediaId,
        value.spaceId,
        value.version,
        value.memoryDate,
      ],
    );
    return { mediaId: result.rows[0].id };
  }
  async setFavorite(session: string, mediaId: string, input: unknown) {
    const hash = digest(session);
    if (
      !uuid(mediaId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).sort().join(",") !==
        "commandId,favoriteVersion,favorited" ||
      !uuid(value.commandId) ||
      typeof value.favorited !== "boolean" ||
      typeof value.favoriteVersion !== "string" ||
      !/^(0|[1-9][0-9]{0,18})$/.test(value.favoriteVersion) ||
      BigInt(value.favoriteVersion) >= 9223372036854775807n
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.set_media_favorite($1,$2,$3,$4,$5) AS id",
      [hash, value.commandId, mediaId, value.favoriteVersion, value.favorited],
    );
    return { mediaId: result.rows[0].id };
  }
  async updateTags(session: string, mediaId: string, input: unknown) {
    const hash = digest(session);
    if (
      !uuid(mediaId) ||
      !input ||
      typeof input !== "object" ||
      Array.isArray(input)
    )
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).sort().join(",") !==
        "commandId,spaceId,tags,version" ||
      !uuid(value.commandId) ||
      (value.spaceId !== null && !uuid(value.spaceId)) ||
      typeof value.version !== "string" ||
      !/^[1-9][0-9]{0,18}$/.test(value.version) ||
      BigInt(value.version) >= 9223372036854775807n ||
      !Array.isArray(value.tags) ||
      value.tags.some(
        (tag) => typeof tag !== "string" || !tag.trim() || tag !== tag.trim(),
      ) ||
      new Set(value.tags).size !== value.tags.length
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.update_media_tags($1,$2,$3,$4,$5,$6) AS id",
      [
        hash,
        value.commandId,
        mediaId,
        value.spaceId,
        value.version,
        value.tags,
      ],
    );
    return { mediaId: result.rows[0].id };
  }
  async detail(session: string, mediaId: string) {
    const hash = digest(session);
    if (!uuid(mediaId)) throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{
      id: string;
      title: string;
      original_name: string | null;
      description: string | null;
      mime_type: string;
      created_at: Date;
      updated_at: Date;
      version: string;
      byte_size: string;
      edit: { spaceId: string | null } | null;
      can_download_original: boolean;
      memory_date: string | null;
      sharing_version: string | null;
      favorite: { favorited: boolean; version: string };
      tags: { id: string; value: string }[];
    }>(
      "SELECT d.*, app_internal.read_media_original_name($1,$2) AS original_name, app_internal.media_can_download_original($1,$2) AS can_download_original, app_internal.media_sharing_version($1,$2) AS sharing_version, (SELECT coalesce(json_agg(t ORDER BY t.value COLLATE \"C\",t.id),'[]'::json) FROM app_internal.read_media_tags($1,$2) t) AS tags, (SELECT json_build_object('favorited',f.favorited,'version',f.version::text) FROM app_internal.read_media_favorite($1,$2) f) AS favorite, (SELECT memory_date FROM app_internal.read_media_memory_date($1,$2)) AS memory_date, (SELECT json_build_object('spaceId',e.space_id) FROM app_internal.media_metadata_edit_context($1,$2) e) AS edit FROM app_internal.read_media_detail($1,$2) d",
      [hash, mediaId],
    );
    const row = result.rows[0];
    if (!row) return null;
    return {
      id: row.id,
      title: row.title,
      originalName: row.original_name,
      description: row.description,
      mimeType: row.mime_type,
      createdAt: row.created_at.toISOString(),
      updatedAt: row.updated_at.toISOString(),
      version: row.version,
      sharingVersion: row.sharing_version,
      byteSize: Number(row.byte_size),
      edit: row.edit,
      canDownloadOriginal: row.can_download_original,
      memoryDate: row.memory_date,
      favorite: row.favorite,
      tags: row.tags,
    };
  }
  async uploaders(session: string, after?: string) {
    const hash = digest(session);
    if (after !== undefined && !uuid(after))
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{
      id: string;
      is_self: boolean;
      display_name: string | null;
    }>("SELECT * FROM app_internal.list_media_uploaders($1,$2)", [
      hash,
      after ?? null,
    ]);
    const rows = result.rows.slice(0, 50);
    return {
      uploaders: rows.map((row) => ({
        id: row.id,
        isSelf: row.is_self,
        displayName: row.display_name,
      })),
      nextCursor: result.rows.length > 50 ? rows.at(-1)!.id : null,
    };
  }
  async page(
    session: string,
    after?: string,
    favorites = false,
    query?: string,
    tag?: string,
    type?: string,
    uploader?: string,
    memoryFrom?: string,
    memoryTo?: string,
    uploadedFrom?: string,
    uploadedTo?: string,
    timezone?: string,
    album?: string,
    capturedFrom?: string,
    capturedTo?: string,
    sortBy = album ? "album" : "uploaded",
    shared = false,
  ) {
    const hash = digest(session);
    const uploaded = uploadedFrom !== undefined || uploadedTo !== undefined;
    if (
      !["memory", "captured", "uploaded", "album", "name", "updated"].includes(sortBy) ||
      (sortBy === "album" && album === undefined)
    )
      throw new AuthProviderError("invalid_input");
    if (
      (uploaded && timezone === undefined) ||
      (timezone !== undefined && (!timezone.length || timezone.length > 100))
    )
      throw new AuthProviderError("invalid_input");
    if (timezone !== undefined) {
      const zone = await this.db.query<{ valid: boolean }>(
        "SELECT EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=$1) AS valid",
        [timezone],
      );
      if (!zone.rows[0]?.valid) throw new AuthProviderError("invalid_input");
    }
    for (const date of [
      memoryFrom,
      memoryTo,
      uploadedFrom,
      uploadedTo,
      capturedFrom,
      capturedTo,
    ]) {
      if (date === undefined) continue;
      if (!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(date))
        throw new AuthProviderError("invalid_input");
      const [year, month, day] = date.split("-").map(Number);
      const leap = year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0);
      const days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
      if (
        year < 1 ||
        month < 1 ||
        month > 12 ||
        day < 1 ||
        day > days[month - 1]
      )
        throw new AuthProviderError("invalid_input");
    }
    if (memoryFrom && memoryTo && memoryFrom > memoryTo)
      throw new AuthProviderError("invalid_input");
    if (uploadedFrom && uploadedTo && uploadedFrom > uploadedTo)
      throw new AuthProviderError("invalid_input");
    if (capturedFrom && capturedTo && capturedFrom > capturedTo)
      throw new AuthProviderError("invalid_input");
    if (album !== undefined && !uuid(album))
      throw new AuthProviderError("invalid_input");
    if (uploader !== undefined && !uuid(uploader))
      throw new AuthProviderError("invalid_input");
    if (type !== undefined && type !== "photo" && type !== "video")
      throw new AuthProviderError("invalid_input");
    if (
      [query, tag].some(
        (value) =>
          value !== undefined &&
          (!value.trim() || value.includes(String.fromCharCode(0))),
      ) ||
      Buffer.byteLength(JSON.stringify([query, tag]), "utf8") > 16384
    )
      throw new AuthProviderError("invalid_input");
    const scope = createHash("sha256")
      .update(
        JSON.stringify([
          "media-gallery-v2",
          shared,
          sortBy,
          album ?? null,
          query ?? null,
          tag ?? null,
          favorites,
          type ?? null,
          uploader ?? null,
          memoryFrom ?? null,
          memoryTo ?? null,
          uploadedFrom ?? null,
          uploadedTo ?? null,
          timezone ?? "UTC",
          capturedFrom ?? null,
          capturedTo ?? null,
        ]),
      )
      .digest("hex");
    let beforeMissing: boolean | null = null;
    let beforeSort: string | null = null;
    let beforeCreated: string | null = null;
    let beforeId: string | null = null;
    if (after !== undefined) {
      try {
        if (
          after.length > (sortBy === "name" ? 16384 : 400) ||
          !after.length ||
          !/^[A-Za-z0-9_-]+$/.test(after)
        )
          throw new Error();
        const raw = Buffer.from(after, "base64url");
        if (raw.toString("base64url") !== after) throw new Error();
        const cursor = JSON.parse(raw.toString("utf8"));
        if (
          !Array.isArray(cursor) ||
          cursor.length !== 6 ||
          cursor[0] !== sortBy ||
          cursor[5] !== scope ||
          typeof cursor[1] !== "boolean" ||
          (cursor[2] !== null &&
            (typeof cursor[2] !== "string" ||
              cursor[2].includes("\u0000") ||
              (sortBy !== "name" && (!/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}(?:\.\d{1,6})?$/.test(
                cursor[2],
              ) ||
              !Number.isFinite(Date.parse(`${cursor[2]}Z`)))))) ||
          cursor[1] !== (cursor[2] === null) ||
          typeof cursor[3] !== "string" ||
          !/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}(?:\.\d{1,6})?[+-]\d{2}(?::\d{2})?$/.test(
            cursor[3],
          ) ||
          !Number.isFinite(Date.parse(cursor[3])) ||
          !uuid(cursor[4])
        )
          throw new Error();
        [beforeMissing, beforeSort, beforeCreated, beforeId] = [
          cursor[1],
          cursor[2],
          cursor[3],
          cursor[4],
        ];
      } catch {
        throw new AuthProviderError("invalid_input");
      }
    }
    const result = await this.db.query<{
      id: string;
      title: string;
      mime_type: string;
      created_at: string;
      byte_size: string;
      access_role: string;
      can_download: boolean;
      captured_at: string | null;
      timeline_date: string | null;
      timeline_missing: boolean;
      sort_value: string | null;
    }>(
      "SELECT * FROM app_internal.media_gallery_page($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20)",
      [
        hash,
        query ?? null,
        tag ?? null,
        favorites,
        type ?? null,
        uploader ?? null,
        memoryFrom ?? null,
        memoryTo ?? null,
        uploadedFrom ?? null,
        uploadedTo ?? null,
        timezone ?? "UTC",
        capturedFrom ?? null,
        capturedTo ?? null,
        album ?? null,
        sortBy,
        beforeMissing,
        beforeSort,
        beforeCreated,
        beforeId,
        shared,
      ],
    );
    const rows = result.rows.slice(0, 50),
      last = rows.at(-1);
    return {
      media: rows.map((row) => ({
        id: row.id,
        title: row.title,
        mimeType: row.mime_type,
        createdAt: row.created_at,
        byteSize: Number(row.byte_size),
        accessRole: row.access_role,
        canDownload: row.can_download,
        capturedAt: row.captured_at,
        timelineDate: row.timeline_date,
        timelineMissing: row.timeline_missing,
      })),
      nextCursor:
        result.rows.length > 50 && last
          ? Buffer.from(
              JSON.stringify([
                sortBy,
                last.timeline_missing,
                last.sort_value,
                last.created_at,
                last.id,
                scope,
              ]),
            ).toString("base64url")
          : null,
    };
  }
  async list(session: string, limit = 50): Promise<MediaItem[]> {
    const hash = digest(session);
    const result = await this.db.query<MediaItem>(
      "SELECT id,title,mime_type,uploaded_by,created_at,byte_size,sha256 FROM app_internal.list_media($1,$2)",
      [hash, Math.max(1, Math.min(limit, 100))],
    );
    return result.rows;
  }
  async trash(session: string, input: unknown): Promise<{ id: string }> {
    const hash = digest(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).sort().join(",") !==
        "commandId,confirmed,mediaId,version" ||
      !uuid(value.commandId) ||
      !uuid(value.mediaId) ||
      value.confirmed !== true ||
      typeof value.version !== "string" ||
      !/^[1-9][0-9]{0,18}$/.test(value.version) ||
      BigInt(value.version) > 9223372036854775807n
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.trash_media($1,$2,$3,$4,$5) AS id",
      [hash, value.commandId, value.mediaId, value.version, value.confirmed],
    );
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return { id: result.rows[0].id };
  }
  async trashBatch(
    session: string,
    input: unknown,
  ): Promise<{
    items: Array<{ mediaId: string; id?: string; error?: string }>;
  }> {
    if (!Array.isArray(input) || input.length === 0 || input.length > 100)
      throw new AuthProviderError("invalid_input");
    const mediaIds = new Set<string>();
    for (const item of input) {
      if (!item || typeof item !== "object" || Array.isArray(item))
        throw new AuthProviderError("invalid_input");
      const value = item as Record<string, unknown>;
      if (
        Object.keys(value).sort().join(",") !==
          "commandId,confirmed,mediaId,version" ||
        !uuid(value.commandId) ||
        !uuid(value.mediaId) ||
        mediaIds.has(value.mediaId) ||
        value.confirmed !== true ||
        typeof value.version !== "string" ||
        !/^[1-9][0-9]{0,18}$/.test(value.version) ||
        BigInt(value.version) > 9223372036854775807n
      )
        throw new AuthProviderError("invalid_input");
      mediaIds.add(value.mediaId);
    }

    const items: Array<{ mediaId: string; id?: string; error?: string }> = [];
    for (const value of input as Array<MediaTrashInput>) {
      try {
        const result = await this.trash(session, value);
        items.push({ mediaId: value.mediaId, id: result.id });
      } catch (error) {
        const code =
          error && typeof error === "object" && "code" in error
            ? String(error.code)
            : "";
        const reason =
          error instanceof AuthProviderError
            ? error.kind
            : error instanceof DatabaseUnavailableError
              ? error.reason
              : code === "42501"
                ? "denied"
                : code === "23505" || code === "22023"
                  ? "conflict"
                  : "unavailable";
        items.push({ mediaId: value.mediaId, error: reason });
      }
    }
    return { items };
  }
  async share(
    session: string,
    input: MediaShareInput,
  ): Promise<{ id: string }> {
    const hash = digest(session);
    if (
      !input ||
      typeof input !== "object" ||
      Array.isArray(input) ||
      Object.keys(input).some(
        (key) =>
          ![
            "commandId",
            "mediaId",
            "granteeId",
            "spaceId",
            "mode",
            "version",
            "confirmed",
            "canDownload",
          ].includes(key),
      ) ||
      !uuid(input.commandId) ||
      !uuid(input.mediaId) ||
      !uuid(input.granteeId) ||
      !uuid(input.spaceId) ||
      !["private", "share_existing", "shared_copy"].includes(input.mode) ||
      !Number.isSafeInteger(input.version) ||
      input.version < 1 ||
      input.confirmed !== true ||
      (input.canDownload !== undefined &&
        typeof input.canDownload !== "boolean")
    )
      throw new AuthProviderError("invalid_input");
    const result = await this.db.query<{ id: string }>(
      "SELECT app_internal.share_media($1,$2,$3,$4,$5,$6,$7,$8,$9) AS id",
      [
        hash,
        input.commandId,
        input.mediaId,
        input.granteeId,
        input.spaceId,
        input.mode,
        input.version,
        input.confirmed,
        input.canDownload ?? false,
      ],
    );
    if (!result.rows[0]?.id) throw new AuthProviderError("denied");
    return { id: result.rows[0].id };
  }
}
