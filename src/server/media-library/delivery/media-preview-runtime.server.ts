import "server-only";
import { MediaPreviewService } from "@/modules/media-library/media/delivery/preview.server";
import { MediaVideoService } from "@/modules/media-library/media/delivery/video.server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { createDatabase } from "@/server/shared/database.server";
import {
  mediaPreviewHandler,
  mediaVideoHandler,
} from "./media-preview-http.server";
import { PrivateStorage } from "@/server/shared/private-storage.server";

const handlers: Partial<
  Record<"thumbnail" | "viewer", ReturnType<typeof mediaPreviewHandler>>
> = {};

export function previewRuntime(kind: "thumbnail" | "viewer" = "thumbnail") {
  const cached = handlers[kind];
  if (cached) return cached;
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
  const handler = mediaPreviewHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    previews: new MediaPreviewService(
      createDatabase(process.env.DATABASE_URL ?? ""),
      storage,
      limits,
      Number(
        kind === "viewer"
          ? process.env.MEDIA_VIEWER_MAX_EDGE
          : process.env.MEDIA_PREVIEW_MAX_EDGE,
      ),
    ),
  });
  handlers[kind] = handler;
  return handler;
}

let videoHandler: ReturnType<typeof mediaVideoHandler> | undefined;

export function mediaVideoRuntime() {
  if (videoHandler) return videoHandler;
  const auth = authRuntime();
  const maxBytes = Number(process.env.MEDIA_MAX_UPLOAD_BYTES);
  const storage = new PrivateStorage(
    process.env.SUPABASE_STORAGE_URL ?? "",
    async () => process.env.SUPABASE_STORAGE_SERVER_TOKEN ?? "",
    maxBytes,
  );
  videoHandler = mediaVideoHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    videos: new MediaVideoService(
      createDatabase(process.env.DATABASE_URL ?? ""),
      storage,
      maxBytes,
    ),
  });
  return videoHandler;
}
