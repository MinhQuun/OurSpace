import "server-only";
import {
  UnsupportedVideoPlaybackError,
  mp4Preview,
} from "../videos/validate-video";
import { createHash } from "node:crypto";
import type { createDatabase } from "@/server/shared/database.server";
import type { PrivateStorage } from "@/server/shared/private-storage.server";

type Source = {
  media_id: string;
  mime_type: string;
  bucket: string;
  object_key: string;
  byte_size: string;
  sha256: string;
};

export type MediaVideo = {
  bytes: Buffer;
  mimeType: "video/mp4" | "video/webm";
};

const supportedTypes = new Set<MediaVideo["mimeType"]>([
  "video/mp4",
  "video/webm",
]);

/** Delivers a bounded, integrity-checked video only through the current View ACL. */
export class MediaVideoService {
  constructor(
    private readonly db: ReturnType<typeof createDatabase>,
    private readonly storage: PrivateStorage,
    private readonly maxBytes: number,
  ) {
    if (!Number.isSafeInteger(maxBytes) || maxBytes < 1)
      throw new Error("Invalid video delivery configuration");
  }

  async read(
    session: string,
    mediaId: string,
    signal?: AbortSignal,
  ): Promise<MediaVideo | null> {
    if (
      !/^[A-Za-z0-9_-]{43}$/.test(session) ||
      Buffer.from(session, "base64url").toString("base64url") !== session ||
      !/^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$/i.test(
        mediaId,
      ) ||
      signal?.aborted
    )
      return null;

    const sessionHash = createHash("sha256").update(session).digest("hex");
    const resolve = async () =>
      (
        await this.db.query<Source>(
          "SELECT * FROM app_internal.read_media_video_source($1,$2)",
          [sessionHash, mediaId],
        )
      ).rows[0];
    const source = await resolve();
    if (
      !source ||
      !supportedTypes.has(source.mime_type as MediaVideo["mimeType"])
    )
      return null;

    const byteSize = Number(source.byte_size);
    if (
      !Number.isSafeInteger(byteSize) ||
      byteSize < 1 ||
      byteSize > this.maxBytes
    )
      throw new Error("Video unavailable");
    const bytes = await this.storage.read(
      { ...source, byte_size: byteSize },
      signal,
    );
    if (signal?.aborted) return null;

    const current = await resolve();
    if (!current || JSON.stringify(source) !== JSON.stringify(current))
      return null;
    try {
      return {
        bytes: source.mime_type === "video/mp4" ? mp4Preview(bytes) : bytes,
        mimeType: source.mime_type as MediaVideo["mimeType"],
      };
    } catch (error) {
      if (error instanceof UnsupportedVideoPlaybackError) throw error;
      throw new UnsupportedVideoPlaybackError();
    }
  }
}
