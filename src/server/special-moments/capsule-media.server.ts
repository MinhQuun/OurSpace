import "server-only";

import { MediaPreviewService } from "@/modules/media-library/media/delivery/preview.server";
import { MediaVideoService } from "@/modules/media-library/media/delivery/video.server";
import type { createDatabase } from "@/server/shared/database.server";
import { PrivateStorage } from "@/server/shared/private-storage.server";

export type CapsuleAsset = {
  kind: "photo" | "video";
  media: string;
  digest: string;
  binary: string;
  position: number;
};

// M02 owns both the storage check and the distinction between View and
// Download. Never give a Capsule viewer an original-download capability.
export async function readCapsuleMedia(
  db: ReturnType<typeof createDatabase>,
  session: string,
  asset: CapsuleAsset,
  signal?: AbortSignal,
) {
  const maxBytes = Number(process.env.MEDIA_MAX_UPLOAD_BYTES);
  const storage = new PrivateStorage(
    process.env.SUPABASE_STORAGE_URL ?? "",
    async () => process.env.SUPABASE_STORAGE_SERVER_TOKEN ?? "",
    maxBytes,
  );
  if (asset.kind === "video") {
    return new MediaVideoService(db, storage, maxBytes).read(
      session,
      asset.media,
      signal,
    );
  }
  const preview = new MediaPreviewService(
    db,
    storage,
    {
      maxBytes,
      maxPixels: Number(process.env.MEDIA_MAX_IMAGE_PIXELS),
      timeoutSeconds: Number(process.env.MEDIA_DECODE_TIMEOUT_SECONDS),
    },
    Number(process.env.MEDIA_VIEWER_MAX_EDGE),
  );
  const bytes = await preview.read(session, asset.media, signal);
  return bytes ? { bytes, mimeType: "image/webp" } : null;
}
