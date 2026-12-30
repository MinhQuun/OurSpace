import "server-only";
import { randomUUID } from "node:crypto";
import type { createDatabase } from "@/server/shared/database.server";
import { StorageObjectUnavailableError } from "@/server/shared/private-storage.server";
import type {
  BinaryLocation,
  PrivateStorage,
} from "@/server/shared/private-storage.server";
import { finalizeMediaExport } from "./export-finalization";
import {
  createStoredZipStream,
  inspectStoredZipSource,
  type ZipStreamSource,
} from "./zip-archive";

type ClaimedJob = {
  job_id: string;
  actor_id: string;
  scope: "selection" | "album" | "library";
  album_id: string | null;
  media_ids: string[];
  lease_token: string;
  item_count: string | number;
  exported_count: string | number;
  skipped_count: string | number;
  library_cursor: string | number;
  next_part: number;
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
  ["image/heic", ".heic"],
  ["image/heif", ".heif"],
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
    if (
      !Number.isSafeInteger(maxBytes) ||
      maxBytes < 1024 ||
      maxBytes > 524288000
    )
      throw new Error("Invalid media export limit");
  }

  async processNext(): Promise<"idle" | "completed" | "failed" | "unknown"> {
    const claim = await this.db.query<ClaimedJob>(
      "SELECT * FROM app_internal.claim_media_export_job($1)",
      [120],
    );
    const job = claim.rows[0];
    if (!job) return "idle";
    if (job.scope === "library") return this.processLibrary(job);
    let artifact: BinaryLocation | undefined;
    try {
      const entries: Array<
        { name: string; bytes: Uint8Array } | ZipStreamSource
      > = [];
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
          if (!source.album_title)
            throw new Error("Album export authorization changed");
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
        let inspected: { checksum: number; byteSize: number };
        try {
          const sourceStream = await this.storage.openReadStream(location);
          inspected = await inspectStoredZipSource(sourceStream);
        } catch (error) {
          if (!(error instanceof StorageObjectUnavailableError)) throw error;
          skipped++;
          await this.recordProgress(job, exported.length, skipped);
          continue;
        }
        if (inspected.byteSize !== location.byte_size)
          throw new StorageObjectUnavailableError();
        sourceBytes += location.byte_size;
        if (sourceBytes > this.maxBytes)
          throw new Error("Export exceeds configured size limit");
        const archivePath = `media/${mediaId}${extensionByMime.get(source.mime_type) ?? ".bin"}`;
        entries.push({
          name: archivePath,
          byteSize: inspected.byteSize,
          checksum: inspected.checksum,
          open: () => this.reopenSource(job, mediaId, source),
        });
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
      if (exported.length === 0)
        throw new Error("No currently authorized media");

      const manifest = Buffer.from(
        JSON.stringify(
          {
            format: "our-space.media-export",
            version: 2,
            jobId: job.job_id,
            scope: job.scope,
            album: job.album_id
              ? { id: job.album_id, title: albumTitle }
              : null,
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
      await this.reserveUpload(job, location.object_key);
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
          }>(
            "SELECT app_internal.fail_media_export_job($1,$2) AS fail_media_export_job",
            [job.job_id, job.lease_token],
          );
          return result.rows[0]?.fail_media_export_job === true;
        },
        removeCancelledOrphan: async () => {
          const result = await this.db.query<{
            can_remove_cancelled_media_export_artifact: boolean;
          }>(
            "SELECT app_internal.can_remove_cancelled_media_export_artifact($1,$2) AS can_remove_cancelled_media_export_artifact",
            [job.job_id, location.object_key],
          );
          return (
            result.rows[0]?.can_remove_cancelled_media_export_artifact === true
          );
        },
        queueOrphanCleanup: async () => {
          const result = await this.db.query<{
            queue_media_export_orphan_cleanup: boolean;
          }>(
            "SELECT app_internal.queue_media_export_orphan_cleanup($1,$2) AS queue_media_export_orphan_cleanup",
            [job.job_id, location.object_key],
          );
          return result.rows[0]?.queue_media_export_orphan_cleanup === true;
        },
        remove: () => this.storage.remove(location),
      });
    } catch {
      try {
        const failed = await this.db.query<{
          fail_media_export_job: boolean;
        }>(
          "SELECT app_internal.fail_media_export_job($1,$2) AS fail_media_export_job",
          [job.job_id, job.lease_token],
        );
        if (failed.rows[0]?.fail_media_export_job === true) {
          if (artifact)
            await this.storage.remove(artifact).catch(() => undefined);
          return "failed";
        }
        if (artifact) {
          const cancelled = await this.db.query<{
            can_remove_cancelled_media_export_artifact: boolean;
          }>(
            "SELECT app_internal.can_remove_cancelled_media_export_artifact($1,$2) AS can_remove_cancelled_media_export_artifact",
            [job.job_id, artifact.object_key],
          );
          if (
            cancelled.rows[0]?.can_remove_cancelled_media_export_artifact ===
            true
          ) {
            await this.storage.remove(artifact).catch(() => undefined);
            return "failed";
          }
          await this.db.query(
            "SELECT app_internal.queue_media_export_orphan_cleanup($1,$2)",
            [job.job_id, artifact.object_key],
          );
        }
      } catch {
        return "unknown";
      }
      return "unknown";
    }
  }

  private async processLibrary(
    job: ClaimedJob,
  ): Promise<"completed" | "failed" | "unknown"> {
    const partByteLimit = Math.min(this.maxBytes, 67108864);
    const archiveReserve = 2 * 1024 * 1024;
    const maxSourceBytes = Math.max(1024, this.maxBytes - archiveReserve);
    let cursor = Number(job.library_cursor);
    let nextPart = job.next_part;
    let completedExported = Number(job.exported_count);
    let completedSkipped = Number(job.skipped_count);
    let entries: Array<{ name: string; bytes: Uint8Array } | ZipStreamSource> =
      [];
    let exported: ExportedItem[] = [];
    let exportedIds: string[] = [];
    let skippedIds: string[] = [];
    let sourceBytes = 0;
    let artifact: BinaryLocation | undefined;
    let checkpointFailed = false;

    const flush = async (after: number): Promise<boolean> => {
      if (exportedIds.length === 0 && skippedIds.length === 0) return true;
      let location: BinaryLocation | null = null;
      if (exported.length > 0) {
        entries.push({
          name: "manifest.json",
          bytes: Buffer.from(
            JSON.stringify(
              {
                format: "our-space.media-export",
                version: 3,
                jobId: job.job_id,
                scope: "library",
                partNumber: nextPart,
                requestedCount: Number(job.item_count),
                exportedCount: exported.length,
                skippedCount: skippedIds.length,
                items: exported,
              },
              null,
              2,
            ),
            "utf8",
          ),
        });
        const archive = createStoredZipStream(entries, this.maxBytes);
        location = {
          bucket: "media-exports",
          object_key: randomUUID(),
          byte_size: archive.byteSize,
          sha256: "0".repeat(64),
        };
        artifact = location;
        await this.reserveUpload(job, location.object_key);
        location = await this.storage.writeStream(location, archive.stream);
        artifact = location;
      }
      const expiresAt = new Date(Date.now() + 24 * 60 * 60 * 1000);
      const args = [
        job.job_id,
        job.lease_token,
        nextPart,
        location?.object_key ?? null,
        location?.byte_size ?? null,
        location?.sha256 ?? null,
        exportedIds,
        skippedIds,
        after,
        expiresAt,
      ];
      let committed = false;
      try {
        const result = await this.db.query<{
          complete_media_export_library_part: boolean;
        }>(
          "SELECT app_internal.complete_media_export_library_part($1,$2,$3,$4,$5,$6,$7::uuid[],$8::uuid[],$9,$10) AS complete_media_export_library_part",
          args,
        );
        committed = result.rows[0]?.complete_media_export_library_part === true;
      } catch {
        // The database may have committed while its response was lost. Repeat
        // the exact checkpoint so SQL can confirm the persisted artifact.
        try {
          const retry = await this.db.query<{
            complete_media_export_library_part: boolean;
          }>(
            "SELECT app_internal.complete_media_export_library_part($1,$2,$3,$4,$5,$6,$7::uuid[],$8::uuid[],$9,$10) AS complete_media_export_library_part",
            args,
          );
          committed =
            retry.rows[0]?.complete_media_export_library_part === true;
        } catch {
          committed = false;
        }
      }
      if (!committed) {
        try {
          const terminal = await this.db.query<{
            fail_media_export_library_part: boolean;
          }>(
            "SELECT app_internal.fail_media_export_library_part($1,$2,$3) AS fail_media_export_library_part",
            [job.job_id, job.lease_token, location?.object_key ?? null],
          );
          checkpointFailed =
            terminal.rows[0]?.fail_media_export_library_part === true;
        } catch {
          checkpointFailed = false;
        }
        if (!checkpointFailed && location) {
          try {
            await this.db.query(
              "SELECT app_internal.queue_media_export_orphan_cleanup($1,$2)",
              [job.job_id, location.object_key],
            );
          } catch {
            // Keep the object when the database cannot safely enqueue its cleanup.
          }
        }
        return false;
      }
      completedExported += exportedIds.length;
      completedSkipped += skippedIds.length;
      cursor = after;
      nextPart++;
      entries = [];
      exported = [];
      exportedIds = [];
      skippedIds = [];
      sourceBytes = 0;
      artifact = undefined;
      return true;
    };

    try {
      while (cursor < Number(job.item_count)) {
        const page = await this.db.query<{
          ordinal: string | number;
          media_id: string;
        }>(
          "SELECT ordinal,media_id FROM app_internal.list_media_export_snapshot_page($1,$2,$3,$4)",
          [job.job_id, job.lease_token, cursor, 200],
        );
        if (page.rows.length === 0) break;
        for (const item of page.rows) {
          const ordinal = Number(item.ordinal);
          const resolved = await this.db.query<Source>(
            "SELECT * FROM app_internal.resolve_media_export_source($1,$2,$3)",
            [job.job_id, job.lease_token, item.media_id],
          );
          const source = resolved.rows[0];
          if (!source) {
            skippedIds.push(item.media_id);
            await this.recordProgress(
              job,
              completedExported + exportedIds.length,
              completedSkipped + skippedIds.length,
            );
            cursor = ordinal;
            if (
              exportedIds.length + skippedIds.length >= 1000 &&
              !(await flush(cursor))
            )
              return checkpointFailed ? "failed" : "unknown";
            continue;
          }
          const byteSize = Number(source.byte_size);
          if (
            !Number.isSafeInteger(byteSize) ||
            byteSize < 1 ||
            byteSize > maxSourceBytes
          ) {
            skippedIds.push(item.media_id);
            await this.recordProgress(
              job,
              completedExported + exportedIds.length,
              completedSkipped + skippedIds.length,
            );
            cursor = ordinal;
            if (
              exportedIds.length + skippedIds.length >= 1000 &&
              !(await flush(cursor))
            )
              return checkpointFailed ? "failed" : "unknown";
            continue;
          }
          const wouldOverflow =
            exportedIds.length + skippedIds.length >= 1000 ||
            (exported.length > 0 && sourceBytes + byteSize > partByteLimit);
          if (wouldOverflow && !(await flush(cursor)))
            return checkpointFailed ? "failed" : "unknown";
          const location = {
            bucket: source.bucket,
            object_key: source.object_key,
            byte_size: byteSize,
            sha256: source.sha256,
          } satisfies BinaryLocation;
          let inspected: { checksum: number; byteSize: number };
          try {
            const sourceStream = await this.storage.openReadStream(location);
            inspected = await inspectStoredZipSource(sourceStream);
          } catch (error) {
            if (!(error instanceof StorageObjectUnavailableError)) throw error;
            skippedIds.push(item.media_id);
            await this.recordProgress(
              job,
              completedExported + exportedIds.length,
              completedSkipped + skippedIds.length,
            );
            cursor = ordinal;
            if (
              exportedIds.length + skippedIds.length >= 1000 &&
              !(await flush(cursor))
            )
              return checkpointFailed ? "failed" : "unknown";
            continue;
          }
          if (inspected.byteSize !== location.byte_size)
            throw new StorageObjectUnavailableError();
          const archivePath = `media/${item.media_id}${extensionByMime.get(source.mime_type) ?? ".bin"}`;
          entries.push({
            name: archivePath,
            byteSize: inspected.byteSize,
            checksum: inspected.checksum,
            open: () => this.reopenSource(job, item.media_id, source),
          });
          exported.push({
            id: item.media_id,
            sourceVariantId: source.source_variant_id,
            originalName: source.original_name,
            title: source.title,
            mimeType: source.mime_type,
            byteSize,
            memoryDate: source.memory_date ?? null,
            tags: source.tags ?? [],
            archivePath,
          });
          exportedIds.push(item.media_id);
          sourceBytes += byteSize;
          cursor = ordinal;
          await this.recordProgress(
            job,
            completedExported + exportedIds.length,
            completedSkipped + skippedIds.length,
          );
          if (
            exportedIds.length + skippedIds.length >= 1000 &&
            !(await flush(cursor))
          )
            return checkpointFailed ? "failed" : "unknown";
        }
      }
      if (exportedIds.length + skippedIds.length > 0 && !(await flush(cursor)))
        return checkpointFailed ? "failed" : "unknown";
      return "completed";
    } catch {
      try {
        const failed = await this.db.query<{ fail_media_export_job: boolean }>(
          "SELECT app_internal.fail_media_export_job($1,$2) AS fail_media_export_job",
          [job.job_id, job.lease_token],
        );
        if (failed.rows[0]?.fail_media_export_job && artifact) {
          await this.storage.remove(artifact).catch(() => undefined);
        } else if (artifact) {
          await this.db.query(
            "SELECT app_internal.queue_media_export_orphan_cleanup($1,$2)",
            [job.job_id, artifact.object_key],
          );
        }
        return failed.rows[0]?.fail_media_export_job ? "failed" : "unknown";
      } catch {
        return "unknown";
      }
    }
  }

  // A crash between PUT and checkpoint must leave a durable cleanup receipt.
  private async reserveUpload(job: ClaimedJob, objectKey: string) {
    await this.db.query(
      "SELECT app_internal.reserve_media_export_upload($1,$2,$3)",
      [job.job_id, job.lease_token, objectKey],
    );
  }

  private async reopenSource(job: ClaimedJob, mediaId: string, source: Source) {
    const result = await this.db.query<Source>(
      "SELECT * FROM app_internal.resolve_media_export_source($1,$2,$3)",
      [job.job_id, job.lease_token, mediaId],
    );
    const current = result.rows[0];
    if (
      !current ||
      (job.scope === "album" && !current.album_title) ||
      current.bucket !== source.bucket ||
      current.object_key !== source.object_key ||
      Number(current.byte_size) !== Number(source.byte_size) ||
      current.sha256 !== source.sha256 ||
      current.source_variant_id !== source.source_variant_id
    )
      throw new Error("Export source unavailable");
    return this.storage.openReadStream({
      bucket: current.bucket,
      object_key: current.object_key,
      byte_size: Number(current.byte_size),
      sha256: current.sha256,
    });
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
