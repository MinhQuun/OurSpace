import "server-only";
import { createDatabase } from "@/server/shared/database.server";
import { PrivateStorage } from "@/server/shared/private-storage.server";
import { MediaExportWorker } from "@/modules/media-library/media/exports/export-worker.server";
import { mediaExportWorkerHandler } from "./media-export-worker-http.server";

let handler: ReturnType<typeof mediaExportWorkerHandler> | undefined;
export function mediaExportWorkerRuntime() {
  if (handler) return handler;
  const maxBytes = Number(
    process.env.MEDIA_MAX_EXPORT_BYTES ||
      process.env.MEDIA_MAX_UPLOAD_BYTES ||
      "524288000",
  );
  const storage = new PrivateStorage(
    process.env.SUPABASE_STORAGE_URL ?? "",
    async () => process.env.SUPABASE_STORAGE_SERVER_TOKEN ?? "",
    maxBytes,
  );
  handler = mediaExportWorkerHandler({
    token: process.env.MEDIA_EXPORT_WORKER_TOKEN ?? "",
    worker: new MediaExportWorker(
      createDatabase(process.env.DATABASE_URL ?? ""),
      storage,
      maxBytes,
    ),
  });
  return handler;
}
