import "server-only";
import { MediaVariantService } from "@/modules/media-library/media/delivery/variant.server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { createDatabase } from "@/server/shared/database.server";
import { mediaVariantHandler } from "./media-variant-http.server";
import { PrivateStorage } from "@/server/shared/private-storage.server";

let handler: ReturnType<typeof mediaVariantHandler> | undefined;
export function mediaVariantRuntime() {
  if (handler) return handler;
  const auth = authRuntime();
  const limits = {
    maxBytes: Number(process.env.MEDIA_MAX_UPLOAD_BYTES),
    maxPixels: Number(process.env.MEDIA_MAX_IMAGE_PIXELS),
    timeoutSeconds: Number(process.env.MEDIA_DECODE_TIMEOUT_SECONDS),
  };
  const storage = new PrivateStorage(
    process.env.SUPABASE_STORAGE_URL ?? "",
    async () => process.env.SUPABASE_STORAGE_SERVER_TOKEN ?? "",
    limits.maxBytes,
  );
  handler = mediaVariantHandler({
    origin: auth.origin,
    maxBodyBytes: 16_384,
    sessions: auth.sessions,
    budgets: auth.pairing,
    variants: new MediaVariantService(
      createDatabase(process.env.DATABASE_URL ?? ""),
      storage,
      limits,
    ),
  });
  return handler;
}
