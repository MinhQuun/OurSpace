import "server-only";
import { createHash } from "node:crypto";
import type { createDatabase } from "@/server/shared/database.server";
import type { PrivateStorage } from "@/server/shared/private-storage.server";

type Artifact = {
  bucket: string;
  object_key: string;
  byte_size: string | number;
  sha256: string;
  expires_at: Date | string;
};

export class MediaExportArtifactService {
  constructor(
    private readonly db: ReturnType<typeof createDatabase>,
    private readonly storage: PrivateStorage,
  ) {}

  async read(
    session: string,
    jobId: string,
    partNumber = 0,
    signal?: AbortSignal,
  ) {
    if (
      !/^[A-Za-z0-9_-]{43}$/.test(session) ||
      Buffer.from(session, "base64url").toString("base64url") !== session
    )
      return null;
    const sessionHash = createHash("sha256").update(session).digest("hex");
    if (!Number.isSafeInteger(partNumber) || partNumber < 0) return null;
    const query = () =>
      this.db.query<Artifact>(
        partNumber === 0
          ? "SELECT bucket,object_key,byte_size,sha256,expires_at FROM app_internal.read_media_export_artifact($1,$2)"
          : "SELECT bucket,object_key,byte_size,sha256,expires_at FROM app_internal.read_media_export_artifact_part($1,$2,$3)",
        partNumber === 0
          ? [sessionHash, jobId]
          : [sessionHash, jobId, partNumber],
      );
    const first = (await query()).rows[0];
    if (!first || signal?.aborted) return null;
    const location = {
      bucket: first.bucket,
      object_key: first.object_key,
      byte_size: Number(first.byte_size),
      sha256: first.sha256,
    };
    await this.storage.verify(location, signal);
    if (signal?.aborted) return null;
    const authorized = async () => {
      const latest = (await query()).rows[0];
      if (
        signal?.aborted ||
        !latest ||
        latest.bucket !== location.bucket ||
        latest.object_key !== location.object_key ||
        Number(latest.byte_size) !== location.byte_size ||
        latest.sha256 !== location.sha256 ||
        !(new Date(latest.expires_at).getTime() > Date.now())
      )
        return null;
      return latest;
    };
    if (!(await authorized())) return null;
    const stream = await this.storage.openReadStream(location, signal);
    let deliver = false;
    try {
      // Opening the second Storage request can outlive a grant or the artifact.
      const latest = await authorized();
      if (!latest || signal?.aborted) return null;
      deliver = true;
      return {
        stream,
        byteSize: location.byte_size,
        expiresAt: new Date(latest.expires_at),
      };
    } finally {
      if (!deliver) await stream.cancel().catch(() => undefined);
    }
  }
}
