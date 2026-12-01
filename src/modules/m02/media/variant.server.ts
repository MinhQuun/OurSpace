import "server-only";
import { createHash } from "node:crypto";
import { AuthProviderError } from "../../m10/auth/provider.server";
import { DatabaseUnavailableError } from "../../../server/database.server";
import type { createDatabase } from "../../../server/database.server";
import type { PrivateStorage } from "../../../server/private-storage.server";
import { InvalidMediaError, validateImage, type ImageLimits } from "./validate-image";
import { parseImageEditRecipe, renderImageVariant } from "./image-variant";

const uuid = (value: unknown): value is string =>
  typeof value === "string" &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
const version = (value: unknown): value is string =>
  typeof value === "string" && /^[1-9][0-9]{0,18}$/.test(value) &&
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

export class MediaVariantService {
  private readonly limits: Readonly<ImageLimits>;
  constructor(
    private readonly db: ReturnType<typeof createDatabase>,
    private readonly storage: PrivateStorage,
    limits: ImageLimits,
  ) {
    if (![limits.maxBytes, limits.maxPixels, limits.timeoutSeconds].every(
      (n) => Number.isSafeInteger(n) && n > 0,
    )) throw new AuthProviderError("unavailable");
    this.limits = Object.freeze({ ...limits });
  }

  async save(session: string, input: unknown, signal?: AbortSignal) {
    const actor = tokenHash(session);
    if (!input || typeof input !== "object" || Array.isArray(input))
      throw new AuthProviderError("invalid_input");
    const value = input as Record<string, unknown>;
    if (
      Object.keys(value).some((key) => !["commandId", "mediaId", "expectedMediaVersion", "sourceVariantId", "recipe"].includes(key)) ||
      !uuid(value.commandId) || !uuid(value.mediaId) ||
      !version(value.expectedMediaVersion) ||
      (value.sourceVariantId !== undefined && value.sourceVariantId !== null && !uuid(value.sourceVariantId))
    ) throw new AuthProviderError("invalid_input");
    const recipe = parseImageEditRecipe(value.recipe);
    const reservationResult = await this.db.query<Reservation>(
      "SELECT * FROM app_internal.begin_media_variant($1,$2,$3,$4,$5,$6::jsonb)",
      [actor, value.commandId, value.mediaId, value.expectedMediaVersion, value.sourceVariantId ?? null, JSON.stringify(recipe)],
    );
    const reservation = reservationResult.rows[0];
    if (!reservation) throw new DatabaseUnavailableError("denied");
    const byteSize = Number(reservation.source_byte_size);
    if (!Number.isSafeInteger(byteSize) || byteSize < 1 || byteSize > this.limits.maxBytes)
      throw new InvalidMediaError();
    const source = await this.storage.read({
      bucket: reservation.source_bucket,
      object_key: reservation.source_object_key,
      byte_size: byteSize,
      sha256: reservation.source_sha256,
    }, signal);
    await validateImage(source, reservation.source_mime_type, this.limits);
    if (signal?.aborted) throw new AuthProviderError("unavailable");
    const rendered = await renderImageVariant(source, reservation.source_mime_type, recipe, this.limits);
    if (rendered.bytes.byteLength < 1 || rendered.bytes.byteLength > this.limits.maxBytes)
      throw new InvalidMediaError();
    const digest = createHash("sha256").update(rendered.bytes).digest("hex");
    await this.storage.write({
      bucket: reservation.bucket,
      object_key: reservation.object_key,
      byte_size: rendered.bytes.byteLength,
      sha256: digest,
    }, rendered.bytes, signal);
    if (signal?.aborted) throw new AuthProviderError("unavailable");
    await this.db.query(
      "SELECT app_internal.finalize_media_variant($1,$2,$3,$4,$5)",
      [actor, finalizeCommandId(value.commandId), reservation.variant_id, rendered.bytes.byteLength, digest],
    );
    return {
      variantId: reservation.variant_id,
      mimeType: rendered.mimeType,
      width: rendered.width,
      height: rendered.height,
    };
  }
}
