import "server-only";
import { createHash } from "node:crypto";
import type { createDatabase } from "@/server/shared/database.server";
import { BinaryDownloadService } from "@/server/shared/binary-download.server";
import type { PrivateStorage } from "@/server/shared/private-storage.server";

type Original = { binary_id: string; original_name: string | null };

function sessionHash(session: string) {
  if (
    !/^[A-Za-z0-9_-]{43}$/.test(session) ||
    Buffer.from(session, "base64url").toString("base64url") !== session
  )
    return null;
  return createHash("sha256").update(session).digest("hex");
}

export class MediaOriginalDownloadService {
  private readonly binaries: BinaryDownloadService;

  constructor(
    private readonly db: ReturnType<typeof createDatabase>,
    storage: PrivateStorage,
  ) {
    this.binaries = new BinaryDownloadService(
      db,
      storage,
      async (session, resource, purpose) => {
        if (purpose !== "original") return false;
        const hash = sessionHash(session);
        if (!hash) return false;
        const result = await this.db.query<{ allowed: boolean }>(
          "SELECT app_internal.media_can_download_original($1,$2) AS allowed",
          [hash, resource],
        );
        return result.rows[0]?.allowed === true;
      },
    );
  }

  async read(
    session: string,
    mediaId: string,
    signal?: AbortSignal,
  ): Promise<{ bytes: Buffer; filename: string } | null> {
    const hash = sessionHash(session);
    if (
      !hash ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
        mediaId,
      )
    )
      return null;
    const resolved = await this.db.query<Original>(
      "SELECT binary_id,original_name FROM app_internal.resolve_media_original_download($1,$2)",
      [hash, mediaId],
    );
    const original = resolved.rows[0];
    if (!original) return null;
    const bytes = await this.binaries.read(session, original.binary_id, signal);
    if (!bytes || signal?.aborted) return null;
    return { bytes, filename: original.original_name ?? "original" };
  }
}
