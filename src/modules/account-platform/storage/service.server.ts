import "server-only";
import { createHash } from "node:crypto";
import type { createDatabase } from "@/server/shared/database.server";
import { AuthProviderError } from "../auth/provider.server";

export type StorageOverview = {
  accountId: string;
  media: {
    photoCount: number;
    videoCount: number;
    logicalAssetCount: number;
    trashAssetCount: number;
    originalBytes: number;
    previewVariantBytes: number;
    trashBytes: number;
    totalBytes: number;
  };
  moduleCounts: Record<string, number>;
  trashCount: number;
  excludesPartnerPrivate: boolean;
  excludesUnopenedSecrets: boolean;
};

function digest(session: string) {
  if (
    !/^[A-Za-z0-9_-]{43}$/.test(session) ||
    Buffer.from(session, "base64url").toString("base64url") !== session
  )
    throw new AuthProviderError("denied");
  return createHash("sha256").update(session).digest("hex");
}

export class StorageOverviewService {
  constructor(private readonly db: ReturnType<typeof createDatabase>) {}

  async overview(session: string): Promise<StorageOverview | null> {
    const result = await this.db.query<{ overview: StorageOverview | null }>(
      "SELECT app_internal.read_storage_overview($1) AS overview",
      [digest(session)],
    );
    return result.rows[0]?.overview ?? null;
  }
}
