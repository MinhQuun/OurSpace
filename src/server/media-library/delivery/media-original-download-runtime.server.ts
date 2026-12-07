import "server-only";
import { MediaOriginalDownloadService } from "@/modules/media-library/media/delivery/original-download.server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { createDatabase } from "@/server/shared/database.server";
import { mediaOriginalDownloadHandler } from "./media-original-download-http.server";
import { PrivateStorage } from "@/server/shared/private-storage.server";

let handler: ReturnType<typeof mediaOriginalDownloadHandler> | undefined;

export function mediaOriginalDownloadRuntime() {
  if (handler) return handler;
  const auth = authRuntime();
  const storage = new PrivateStorage(
    process.env.SUPABASE_STORAGE_URL ?? "",
    async () => process.env.SUPABASE_STORAGE_SERVER_TOKEN ?? "",
    Number(process.env.MEDIA_MAX_UPLOAD_BYTES),
  );
  handler = mediaOriginalDownloadHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    downloads: new MediaOriginalDownloadService(
      createDatabase(process.env.DATABASE_URL ?? ""),
      storage,
    ),
  });
  return handler;
}
