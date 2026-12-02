import "server-only";
import { randomUUID } from "node:crypto";
import type { createDatabase } from "../../../server/database.server";
import { StorageObjectUnavailableError } from "../../../server/private-storage.server";
import type { BinaryLocation, PrivateStorage } from "../../../server/private-storage.server";
import { finalizeMediaExport } from "./export-finalization";
import { createStoredZipStream } from "./zip-archive";

type ClaimedJob = {
  job_id: string;
  actor_id: string;
  scope: "selection" | "album" | "library";
  album_id: string | null;
  media_ids: string[];
  lease_token: string;
};

type ExportTag = { id: string; value: string };

type Source = {
  bucket: string;
  object_key: string;
  byte_size: string | number;
  sha256: string;
  original_name: string | null;
  mime_type: string;
  title: string;
  album_title: string | null;
  memory_date: string | null;
  tags: ExportTag[];
  source_variant_id: string | null;
};

type ExportedItem = {
  id: string;
  sourceVariantId: string | null;
  originalName: string | null;
  title: string;
  mimeType: string;
  byteSize: number;
  memoryDate: string | null;
  tags: ExportTag[];
  archivePath: string;
};

const extensionByMime = new Map([
  ["image/jpeg", ".jpg"],
  ["image/png", ".png"],
  ["image/webp", ".webp"],
  ["image/gif", ".gif"],
  ["video/mp4", ".mp4"],
  ["video/webm", ".webm"],
  ["application/pdf", ".pdf"],
]);

export class MediaExportWorker {
  constructor(
    private readonly db: ReturnType<typeof createDatabase>,
    private readonly storage: PrivateStorage,
    private readonly maxBytes: number,
  ) {
    if (!Number.isSafeInteger(maxBytes) || maxBytes < 1024 || maxBytes > 524288000)
      throw new Error("Invalid media export limit");
  }

  async processNext(): Promise<"idle" | "completed" | "failed" | "unknown"> {
    const claim = await this.db.query<ClaimedJob>(
      "SELECT * FROM app_internal.claim_media_export_job($1)",
      [120],
    );
    const job = claim.rows[0];
    if (!job) return "idle";
    let artifact: BinaryLocation | undefined;
    try {
      const entries: Array<{ name: string; bytes: Uint8Array }> = [];
      const exported: ExportedItem[] = [];
      let albumTitle: string | null = null;
      let skipped = 0;
      let sourceBytes = 0;
      for (const mediaId of job.media_ids) {
        const resolved = await this.db.query<Source>(
          "SELECT * FROM app_internal.resolve_media_export_source($1,$2,$3)",
          [job.job_id, job.lease_token, mediaId],
        );
        const source = resolved.rows[0];
        if (!source) {
          skipped++;
          await this.recordProgress(job, exported.length, skipped);
          continue;
        }
        if (job.scope === "album") {
          if (!source.album_title) throw new Error("Album export authorization changed");
          albumTitle = source.album_title;
        }
        const location = {
          bucket: source.bucket,
          object_key: source.object_key,
          byte_size: Number(source.byte_size),
          sha256: source.sha256,
        } satisfies BinaryLocation;
        if (sourceBytes + location.byte_size > this.maxBytes) {
          skipped++;
          await this.recordProgress(job, exported.length, skipped);
          continue;
        }
        let bytes: Buffer;
        try {
          bytes = await this.storage.read(location);
        } catch (error) {
          if (!(error instanceof StorageObjectUnavailableError)) throw error;
          skipped++;
          await this.recordProgress(job, exported.length, skipped);
          continue;
        }
        sourceBytes += location.byte_size;
        if (sourceBytes > this.maxBytes)
          throw new Error("Export exceeds configured size limit");
        const archivePath = `media/${mediaId}${extensionByMime.get(source.mime_type) ?? ".bin"}`;
        entries.push({ name: archivePath, bytes });
        exported.push({
          id: mediaId,
          sourceVariantId: source.source_variant_id,
          originalName: source.original_name,
          title: source.title,
          mimeType: source.mime_type,
          byteSize: location.byte_size,
          memoryDate: source.memory_date ?? null,
          tags: source.tags ?? [],
          archivePath,
        });
        await this.recordProgress(job, exported.length, skipped);
      }
      if (exported.length === 0) throw new Error("No currently authorized media");

      const manifest = Buffer.from(
        JSON.stringify(
          {
            format: "our-space.media-export",
            version: 2,
            jobId: job.job_id,
            scope: job.scope,
            album: job.album_id ? { id: job.album_id, title: albumTitle } : null,
            requestedCount: job.media_ids.length,
            exportedCount: exported.length,
            skippedCount: skipped,
            items: exported,
          },
          null,
          2,
        ),
        "utf8",
      );
      entries.push({ name: "manifest.json", bytes: manifest });
      const archive = createStoredZipStream(entries, this.maxBytes);
      let location: BinaryLocation = {
        bucket: "media-exports",
        object_key: randomUUID(),
        byte_size: archive.byteSize,
        sha256: "0".repeat(64),
      } satisfies BinaryLocation;
      artifact = location;
      await this.recordProgress(job, exported.length, skipped);
      location = await this.storage.writeStream(location, archive.stream);
      artifact = location;
      const expiresAt = new Date(Date.now() + 24 * 60 * 60 * 1000);
      return await finalizeMediaExport({
        complete: async () => {
          const result = await this.db.query<{
            complete_media_export_job: boolean;
          }>(
            "SELECT app_internal.complete_media_export_job($1,$2,$3,$4,$5,$6::uuid[],$7) AS complete_media_export_job",
            [
              job.job_id,
              job.lease_token,
              location.object_key,
              location.byte_size,
              location.sha256,
              exported.map((item) => item.id),
              expiresAt,
            ],
          );
          return result.rows[0]?.complete_media_export_job === true;
        },
        fail: async () => {
          const result = await this.db.query<{
            fail_media_export_job: boolean;
          }>("SELECT app_internal.fail_media_export_job($1,$2) AS fail_media_export_job", [
            job.job_id,
            job.lease_token,
          ]);
          return result.rows[0]?.fail_media_export_job === true;
        },
        removeCancelledOrphan: async () => {
          const result = await this.db.query<{
            can_remove_cancelled_media_export_artifact: boolean;
          }>(
            "SELECT app_internal.can_remove_cancelled_media_export_artifact($1,$2) AS can_remove_cancelled_media_export_artifact",
            [job.job_id, location.object_key],
          );
          return result.rows[0]?.can_remove_cancelled_media_export_artifact === true;
        },
        remove: () => this.storage.remove(location),
      });
    } catch {
      try {
        const failed = await this.db.query<{
          fail_media_export_job: boolean;
        }>("SELECT app_internal.fail_media_export_job($1,$2) AS fail_media_export_job", [
          job.job_id,
          job.lease_token,
        ]);
        if (failed.rows[0]?.fail_media_export_job === true) {
          if (artifact) await this.storage.remove(artifact).catch(() => undefined);
          return "failed";
        }
        if (artifact) {
          const cancelled = await this.db.query<{
            can_remove_cancelled_media_export_artifact: boolean;
          }>(
            "SELECT app_internal.can_remove_cancelled_media_export_artifact($1,$2) AS can_remove_cancelled_media_export_artifact",
            [job.job_id, artifact.object_key],
          );
          if (cancelled.rows[0]?.can_remove_cancelled_media_export_artifact === true) {
            await this.storage.remove(artifact).catch(() => undefined);
            return "failed";
          }
        }
      } catch {
        return "unknown";
      }
      return "unknown";
    }
  }

  private async recordProgress(
    job: ClaimedJob,
    exported: number,
    skipped: number,
  ) {
    await this.db.query(
      "SELECT app_internal.record_media_export_progress($1,$2,$3,$4)",
      [job.job_id, job.lease_token, exported, skipped],
    );
  }
}
