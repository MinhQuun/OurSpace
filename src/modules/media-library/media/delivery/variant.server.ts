import "server-only";
import { createHash } from "node:crypto";
import sharp from "sharp";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";
import type { createDatabase } from "@/server/shared/database.server";
import type { PrivateStorage } from "@/server/shared/private-storage.server";
import {
  InvalidMediaError,
  validateImage,
  type ImageLimits,
} from "../images/validate-image";
import {
  parseImageEditRecipe,
  renderImageVariant,
} from "../images/image-variant";

const uuid = (value: unknown): value is string =>
  typeof value === "string" &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
const version = (value: unknown): value is string =>
  typeof value === "string" &&
  /^[1-9][0-9]{0,18}$/.test(value) &&
  BigInt(value) <= 9_223_372_036_854_775_807n;

function tokenHash(session: string) {
  if (
    !/^[A-Za-z0-9_-]{43}$/.test(session) ||
    Buffer.from(session, "base64url").toString("base64url") !== session
  )
    throw new AuthProviderError("denied");
  return createHash("sha256").update(session).digest("hex");
}

function finalizeCommandId(commandId: string) {
  const bytes = createHash("sha256")
    .update(`M02:media.variant.finalize:${commandId}`)
    .digest()
    .subarray(0, 16);
  bytes[6] = (bytes[6] & 0x0f) | 0x50;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = bytes.toString("hex");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

type Reservation = {
  variant_id: string;
  bucket: string;
  object_key: string;
  source_bucket: string;
  source_object_key: string;
  source_byte_size: string;
  source_sha256: string;
  source_mime_type: string;
};
type ListedVariant = {
  id: string;
  source_variant_id: string | null;
  recipe: unknown;
  mime_type: "image/jpeg" | "image/png" | "image/webp";
  byte_size: string;
  created_at: Date;
};
type ResolvedVariant = {
  id: string;
  media_id: string;
  bucket: string;
  object_key: string;
  byte_size: string;
  sha256: string;
  mime_type: "image/jpeg" | "image/png" | "image/webp";
  recipe: unknown;
};
type EditableSource = {
  media_id: string;
  mime_type: "image/jpeg" | "image/png" | "image/webp" | "image/heic";
  bucket: string;
  object_key: string;
  byte_size: string;
  sha256: string;
  can_edit: boolean;
};

export class MediaVariantService {
  private readonly limits: Readonly<ImageLimits>;
  constructor(
    private readonly db: ReturnType<typeof createDatabase>,
    private readonly storage: PrivateStorage,
    limits: ImageLimits,
  ) {
    if (
      ![limits.maxBytes, limits.maxPixels, limits.timeoutSeconds].every(
        (n) => Number.isSafeInteger(n) && n > 0,
      )
    )
      throw new AuthProviderError("unavailable");
    this.limits = Object.freeze({ ...limits });
  }

  async save(session: string, input: unknown, signal?: AbortSignal) {
    const actor = tokenHash(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some(
        (key) =>
          ![
            "commandId",
            "mediaId",
            "expectedMediaVersion",
            "sourceVariantId",
            "recipe",
          ].includes(key),
      ) ||
      !uuid(value.commandId) ||
      !uuid(value.mediaId) ||
      !version(value.expectedMediaVersion) ||
      (value.sourceVariantId !== undefined &&
        value.sourceVariantId !== null &&
        !uuid(value.sourceVariantId))
    )
      throw new AuthProviderError("invalid_input");
    const recipe = parseImageEditRecipe(value.recipe);
    const reservationResult = await this.db.query<Reservation>(
      "SELECT * FROM app_internal.begin_media_variant($1,$2,$3,$4,$5,$6::jsonb)",
      [
        actor,
        value.commandId,
        value.mediaId,
        value.expectedMediaVersion,
        value.sourceVariantId ?? null,
        JSON.stringify(recipe),
      ],
    );
    const reservation = reservationResult.rows[0];
    if (!reservation) throw new DatabaseUnavailableError("denied");
    const byteSize = Number(reservation.source_byte_size);
    if (
      !Number.isSafeInteger(byteSize) ||
      byteSize < 1 ||
      byteSize > this.limits.maxBytes
    )
      throw new InvalidMediaError();
    const source = await this.storage.read(
      {
        bucket: reservation.source_bucket,
        object_key: reservation.source_object_key,
        byte_size: byteSize,
        sha256: reservation.source_sha256,
      },
      signal,
    );
    await validateImage(source, reservation.source_mime_type, this.limits);
    if (signal?.aborted) throw new AuthProviderError("unavailable");
    const rendered = await renderImageVariant(
      source,
      reservation.source_mime_type,
      recipe,
      this.limits,
    );
    if (
      rendered.bytes.byteLength < 1 ||
      rendered.bytes.byteLength > this.limits.maxBytes
    )
      throw new InvalidMediaError();
    const digest = createHash("sha256").update(rendered.bytes).digest("hex");
    await this.storage.write(
      {
        bucket: reservation.bucket,
        object_key: reservation.object_key,
        byte_size: rendered.bytes.byteLength,
        sha256: digest,
      },
      rendered.bytes,
      signal,
    );
    if (signal?.aborted) throw new AuthProviderError("unavailable");
    await this.db.query(
      "SELECT app_internal.finalize_media_variant($1,$2,$3,$4,$5)",
      [
        actor,
        finalizeCommandId(value.commandId),
        reservation.variant_id,
        rendered.bytes.byteLength,
        digest,
      ],
    );
    return {
      variantId: reservation.variant_id,
      mimeType: rendered.mimeType,
      width: rendered.width,
      height: rendered.height,
    };
  }

  async list(session: string, mediaId: string) {
    const actor = tokenHash(session);
    if (!uuid(mediaId)) return null;
    const result = await this.db.query<ListedVariant>(
      "SELECT * FROM app_internal.list_media_variants($1,$2)",
      [actor, mediaId],
    );
    return result.rows.map((row) => ({
      id: row.id,
      sourceVariantId: row.source_variant_id,
      recipe: row.recipe,
      mimeType: row.mime_type,
      byteSize: Number(row.byte_size),
      createdAt: row.created_at,
    }));
  }

  async sourceDimensions(
    session: string,
    mediaId: string,
    signal?: AbortSignal,
  ) {
    const actor = tokenHash(session);
    if (!uuid(mediaId) || signal?.aborted) return null;
    const resolve = async () =>
      (
        await this.db.query<EditableSource>(
          `SELECT source.*, EXISTS(SELECT 1 FROM app_internal.media_metadata_edit_context($1,$2)) AS can_edit
           FROM app_internal.read_media_preview_source($1,$2) source`,
          [actor, mediaId],
        )
      ).rows[0];
    const first = await resolve();
    if (!first?.can_edit) return null;
    const size = Number(first.byte_size);
    if (!Number.isSafeInteger(size) || size < 1 || size > this.limits.maxBytes)
      throw new InvalidMediaError();
    const bytes = await this.storage.read(
      {
        bucket: first.bucket,
        object_key: first.object_key,
        byte_size: size,
        sha256: first.sha256,
      },
      signal,
    );
    const valid = await validateImage(bytes, first.mime_type, this.limits);
    const oriented = await sharp(valid.processingBytes, {
      failOn: "warning",
      limitInputPixels: this.limits.maxPixels,
      animated: false,
    })
      .timeout({ seconds: this.limits.timeoutSeconds })
      .rotate()
      .toBuffer({ resolveWithObject: true });
    const current = await resolve();
    if (
      !current?.can_edit ||
      JSON.stringify(current) !== JSON.stringify(first) ||
      signal?.aborted
    )
      return null;
    return { width: oriented.info.width, height: oriented.info.height };
  }

  async read(session: string, variantId: string, signal?: AbortSignal) {
    const actor = tokenHash(session);
    if (!uuid(variantId) || signal?.aborted) return null;
    const resolve = async () =>
      (
        await this.db.query<ResolvedVariant>(
          "SELECT * FROM app_internal.resolve_media_variant($1,$2)",
          [actor, variantId],
        )
      ).rows[0];
    const first = await resolve();
    if (!first) return null;
    const byteSize = Number(first.byte_size);
    if (
      !Number.isSafeInteger(byteSize) ||
      byteSize < 1 ||
      byteSize > this.limits.maxBytes
    )
      throw new InvalidMediaError();
    const bytes = await this.storage.read(
      {
        bucket: first.bucket,
        object_key: first.object_key,
        byte_size: byteSize,
        sha256: first.sha256,
      },
      signal,
    );
    // Authorization and immutable binding are checked again after private Storage I/O.
    const current = await resolve();
    if (
      !current ||
      JSON.stringify(current) !== JSON.stringify(first) ||
      signal?.aborted
    )
      return null;
    return { bytes, mimeType: first.mime_type };
  }
}
