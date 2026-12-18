import "server-only";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { createDatabase } from "@/server/shared/database.server";
import { PrivateStorage } from "@/server/shared/private-storage.server";
import { MediaExportArtifactService } from "@/modules/media-library/media/exports/export-artifact.server";
import { mediaExportArtifactHandler } from "./media-export-artifact-http.server";

let handler: ReturnType<typeof mediaExportArtifactHandler> | undefined;
export function mediaExportArtifactRuntime() {
  if (handler) return handler;
  const auth = authRuntime();
  const storage = new PrivateStorage(
    process.env.SUPABASE_STORAGE_URL ?? "",
    async () => process.env.SUPABASE_STORAGE_SERVER_TOKEN ?? "",
    524288000,
  );
  handler = mediaExportArtifactHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    artifacts: new MediaExportArtifactService(
      createDatabase(process.env.DATABASE_URL ?? ""),
      storage,
    ),
  });
  return handler;
}
