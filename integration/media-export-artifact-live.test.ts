import { loadEnvConfig } from "@next/env";
import { NextRequest } from "next/server";
import { POST as registerMedia } from "../src/app/api/media/register/route";
import { createHash, createHmac, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import { afterAll, describe, expect, it } from "vitest";
import { MediaExportWorker } from "../src/modules/media-library/media/exports/export-worker.server";
import { MediaExportArtifactService } from "../src/modules/media-library/media/exports/export-artifact.server";
import { AuthProvider } from "../src/modules/account-platform/auth/provider.server";
import { SessionService } from "../src/modules/account-platform/auth/session.server";
import { PairingService } from "../src/modules/account-platform/pairing/service.server";
import { MediaService } from "../src/modules/media-library/media/service.server";
import { mediaExportHandler } from "../src/server/media-library/exports/media-export-http.server";
import { mediaExportArtifactHandler } from "../src/server/media-library/exports/media-export-artifact-http.server";
import { mediaExportWorkerRuntime } from "../src/server/media-library/exports/media-export-worker-runtime.server";
import { createDatabase } from "../src/server/shared/database.server";
import { PrivateStorage, type BinaryLocation } from "../src/server/shared/private-storage.server";

loadEnvConfig(process.cwd());

function requiredLocalUrl(name: string) {
  const value = process.env[name];
  if (!value) throw new Error(`Missing local test configuration: ${name}`);
  const url = new URL(value);
  if (!["127.0.0.1", "localhost", "[::1]"].includes(url.hostname))
    throw new Error(`Integration test requires loopback ${name}`);
  return url;
}

function localStorageCredential() {
  const key = readFileSync(".local/storage-jwt-secret", "utf8").trim();
  const now = Math.floor(Date.now() / 1000);
  const data = [
    { alg: "HS256", typ: "JWT" },
    { role: "service_role", iat: now, exp: now + 300 },
  ].map((value) => Buffer.from(JSON.stringify(value)).toString("base64url")).join(".");
  return `${data}.${createHmac("sha256", key).update(data).digest("base64url")}`;
}

function digest(value: string | Uint8Array) {
  return createHash("sha256").update(value).digest("hex");
}

function readStoredZipEntry(archive: Buffer, wanted: string) {
  let offset = 0;
  while (offset + 30 <= archive.length && archive.readUInt32LE(offset) === 0x04034b50) {
    const nameLength = archive.readUInt16LE(offset + 26);
    const extraLength = archive.readUInt16LE(offset + 28);
    const byteLength = archive.readUInt32LE(offset + 18);
    const nameStart = offset + 30;
    const name = archive.toString("utf8", nameStart, nameStart + nameLength);
    const payloadStart = nameStart + nameLength + extraLength;
    if (name === wanted) return archive.subarray(payloadStart, payloadStart + byteLength);
    offset = payloadStart + byteLength;
  }
  throw new Error(`ZIP entry not found: ${wanted}`);
}

describe("M02 private artifact HTTP delivery against local PostgreSQL and Storage", () => {
  const connection = requiredLocalUrl("DATABASE_URL");
  const storageUrl = new URL(process.env.SUPABASE_STORAGE_URL || "http://127.0.0.1:55435");
  if (!["127.0.0.1", "localhost", "[::1]"].includes(storageUrl.hostname))
    throw new Error("Integration test requires loopback SUPABASE_STORAGE_URL");
  const appOrigin = requiredLocalUrl("APP_ORIGIN").origin;
  const ownerPassword = readFileSync(".local/db-password", "utf8").trim();
  const ownerPool = new Pool({
    host: connection.hostname,
    port: Number(connection.port || "5432"),
    database: connection.pathname.slice(1),
    user: "ourspace_owner",
    password: ownerPassword,
    max: 1,
  });
  const runtimeDb = createDatabase(connection.href);
  const storage = new PrivateStorage(
    storageUrl.origin,
    async () => localStorageCredential(),
    10 * 1024 * 1024,
  );

  afterAll(async () => {
    await runtimeDb.close();
    await ownerPool.end();
  });

  it("exports and delivers every bounded library part with live private Storage bytes", async () => {
    const ownerId = randomUUID();
    const partnerId = randomUUID();
    const spaceId = randomUUID();
    const invitationId = randomUUID();
    const ownerSessionId = randomUUID();
    const partnerSessionId = randomUUID();
    const ownerToken = randomBytes(32).toString("base64url");
    const partnerToken = randomBytes(32).toString("base64url");
    const ownerHash = digest(ownerToken);
    const partnerHash = digest(partnerToken);
    const mediaCommandIds = Array.from({ length: 6 }, () => randomUUID());
    const exportCommandId = randomUUID();
    const grantIds = Array.from({ length: 5 }, () => randomUUID());
    const expiryGrantIds = Array.from({ length: 5 }, () => randomUUID());
    const mediaIds: string[] = [];
    const sourceBytes = Array.from({ length: 6 }, (_, index) =>
      Buffer.alloc(index < 5 ? 800 * 1024 : 32, index + 1),
    );
    const sources: BinaryLocation[] = sourceBytes.map((bytes) => ({
      bucket: "media",
      object_key: randomUUID(),
      byte_size: bytes.byteLength,
      sha256: digest(bytes),
    }));
    const artifactLocations: BinaryLocation[] = [];
    let albumId: string | undefined;
    let jobId: string | undefined;

    try {
      await ownerPool.query("BEGIN");
      await ownerPool.query(
        "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')",
        [ownerId, partnerId],
      );
      await ownerPool.query(
        "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,clock_timestamp()+interval '1 hour'),($4,$5,$6,clock_timestamp()+interval '1 hour')",
        [ownerSessionId, ownerId, ownerHash, partnerSessionId, partnerId, partnerHash],
      );
      await ownerPool.query(
        "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
        [invitationId, ownerId, digest(randomBytes(32).toString("base64url"))],
      );
      await ownerPool.query(
        "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
        [invitationId, partnerId],
      );
      await ownerPool.query(
        "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
        [invitationId],
      );
      await ownerPool.query(
        "INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)",
        [spaceId, invitationId],
      );
      await ownerPool.query(
        "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
        [spaceId, ownerId, partnerId],
      );
      await ownerPool.query("COMMIT");

      for (let index = 0; index < sources.length; index++) {
        await storage.write(sources[index]!, sourceBytes[index]!);
        const registered = await ownerPool.query<{ id: string }>(
          "SELECT app_internal.register_media($1,$2,$3,'image/png','media',$4,$5,$6) AS id",
          [ownerHash, mediaCommandIds[index], `Artifact ${index + 1}`, sources[index]!.object_key, sources[index]!.byte_size, sources[index]!.sha256],
        );
        mediaIds.push(registered.rows[0]!.id);
      }
      albumId = (await ownerPool.query<{ id: string }>(
        "SELECT app_internal.register_album($1,$2,$3,NULL) AS id",
        [ownerHash, randomUUID(), "Synthetic library album"],
      )).rows[0]!.id;
      await ownerPool.query(
        "INSERT INTO media_library.album_items(media_id,album_id) SELECT media_id,$1 FROM unnest($2::uuid[]) media_id",
        [albumId, mediaIds.slice(0, 2)],
      );
      await ownerPool.query(
        "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role,can_download) SELECT grant_id,media_id,$3,$4,$5,'viewer',true FROM unnest($1::uuid[],$2::uuid[]) AS grants(grant_id,media_id)",
        [grantIds, mediaIds.slice(0, 5), ownerId, partnerId, spaceId],
      );
      jobId = (await runtimeDb.query<{ id: string }>(
        "SELECT app_internal.create_media_export_request($1,$2,'library',NULL,ARRAY[]::uuid[],'[]'::jsonb) AS id",
        [partnerHash, exportCommandId],
      )).rows[0]?.id;
      expect(jobId).toBeTruthy();
      const workerOperations: string[] = [];
      const workerStorage = {
        openReadStream: storage.openReadStream.bind(storage),
        writeStream: async (
          address: Omit<BinaryLocation, "sha256">,
          body: ReadableStream<Uint8Array>,
        ) => {
          try {
            const artifact = await storage.writeStream(address, body);
            artifactLocations.push(artifact);
            return artifact;
          } catch (error) {
            workerOperations.push(`storage-write:${error instanceof Error ? error.name : "error"}`);
            throw error;
          }
        },
        remove: storage.remove.bind(storage),
      };
      const worker = new MediaExportWorker(
        runtimeDb,
        workerStorage as never,
        3 * 1024 * 1024,
      );
      const workerResult = await worker.processNext();
      expect(workerResult, workerOperations.join("; ")).toBe("completed");
      const job = await ownerPool.query<{ item_count: string; exported_count: string; skipped_count: string; status: string }>(
        "SELECT item_count::text,exported_count::text,skipped_count::text,status FROM media_library.media_export_jobs WHERE id=$1",
        [jobId],
      );
      expect(job.rows[0]).toMatchObject({ item_count: "5", exported_count: "5", skipped_count: "0", status: "completed" });
      const parts = await ownerPool.query<{ part_number: number; object_key: string; byte_size: string }>(
        "SELECT part_number,object_key,byte_size::text FROM media_library.media_export_artifacts WHERE job_id=$1 ORDER BY part_number",
        [jobId],
      );
      expect(parts.rows.map((part) => part.part_number)).toEqual([1, 2]);
      expect(parts.rows.every((part) => Number(part.byte_size) > 0 && Number(part.byte_size) <= 3 * 1024 * 1024)).toBe(true);

      const sessions = new SessionService(
        runtimeDb,
        new AuthProvider("http://127.0.0.1:54321"),
      );
      const pairing = new PairingService(runtimeDb);
      const createHandler = (artifactStorage: PrivateStorage) => mediaExportArtifactHandler({
        origin: appOrigin,
        sessions,
        budgets: pairing,
        artifacts: new MediaExportArtifactService(runtimeDb, artifactStorage),
      });
      const request = (partNumber: number) => new Request(`${appOrigin}/api/media/export/${jobId}?part=${partNumber}`, {
        headers: {
          Cookie: `ourspace_session=${partnerSessionId}:${partnerToken}`,
          Origin: appOrigin,
          "Sec-Fetch-Site": "same-origin",
        },
      });
      const deliveredIds: string[] = [];
      for (const part of parts.rows) {
        const allowed = await createHandler(storage)(request(part.part_number), jobId!);
        expect(allowed.status).toBe(200);
        expect(allowed.headers.get("content-type")).toBe("application/zip");
        expect(allowed.headers.get("cache-control")).toContain("no-store");
        const deliveredBytes = Buffer.from(await allowed.arrayBuffer());
        expect(Number(allowed.headers.get("content-length"))).toBe(deliveredBytes.byteLength);
        const manifest = JSON.parse(readStoredZipEntry(deliveredBytes, "manifest.json").toString("utf8")) as {
          partNumber: number; requestedCount: number; exportedCount: number; skippedCount: number;
          items: Array<{ id: string }>;
        };
        expect(manifest).toMatchObject({ partNumber: part.part_number, requestedCount: 5, skippedCount: 0 });
        expect(manifest.items).toHaveLength(manifest.exportedCount);
        expect(manifest.items.length).toBeGreaterThan(0);
        for (const item of manifest.items) {
          const index = mediaIds.indexOf(item.id);
          expect(index).toBeGreaterThanOrEqual(0);
          expect(index).toBeLessThan(5);
          expect(readStoredZipEntry(deliveredBytes, `media/${item.id}.png`)).toEqual(sourceBytes[index]);
          deliveredIds.push(item.id);
        }
      }
      expect(new Set(deliveredIds)).toEqual(new Set(mediaIds.slice(0, 5)));

      class RevokeOnOpen extends PrivateStorage {
        override async openReadStream(...args: Parameters<PrivateStorage["openReadStream"]>) {
          const stream = await super.openReadStream(...args);
          await ownerPool.query(
            "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[]) AND revoked_at IS NULL",
            [grantIds],
          );
          return stream;
        }
      }
      const revoking = new RevokeOnOpen(storageUrl.origin, async () => localStorageCredential(), 10 * 1024 * 1024);
      // Exercise the real integrity pass without revoking until the delivery GET.
      revoking.verify = storage.verify.bind(storage);
      const raced = await createHandler(revoking)(request(1), jobId!);
      expect(raced.status).toBe(404);
      expect(await raced.json()).toEqual({ error: "not_found" });
      for (const part of parts.rows) {
        const denied = await createHandler(storage)(request(part.part_number), jobId!);
        expect(denied.status).toBe(404);
        expect(await denied.json()).toEqual({ error: "not_found" });
      }

      await ownerPool.query(
        "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role,can_download) SELECT grant_id,media_id,$3,$4,$5,'viewer',true FROM unnest($1::uuid[],$2::uuid[]) AS grants(grant_id,media_id)",
        [expiryGrantIds, mediaIds.slice(0, 5), ownerId, partnerId, spaceId],
      );
      await ownerPool.query(
        "UPDATE media_library.media_export_artifacts SET expires_at=clock_timestamp()-interval '1 second' WHERE job_id=$1",
        [jobId],
      );
      const progressHandler = mediaExportHandler({
        origin: appOrigin,
        maxBodyBytes: 16_384,
        sessions,
        budgets: pairing,
        media: new MediaService(runtimeDb),
      });
      const listing = await progressHandler(new Request(`${appOrigin}/api/media/export`, {
        headers: {
          Cookie: `ourspace_session=${partnerSessionId}:${partnerToken}`,
          Origin: appOrigin,
          "Sec-Fetch-Site": "same-origin",
        },
      }));
      expect(listing.status).toBe(200);
      const listedJobs = (await listing.json() as { jobs: Array<{ id: string; status: string }> }).jobs;
      expect(listedJobs.find((job) => job.id === jobId)?.status).toBe("expired");
      for (const part of parts.rows) {
        const expired = await createHandler(storage)(request(part.part_number), jobId!);
        expect(expired.status).toBe(404);
        expect(await expired.json()).toEqual({ error: "not_found" });
      }
    } finally {
      await ownerPool.query("ROLLBACK").catch(() => undefined);
      await Promise.all([...artifactLocations, ...sources].map((location) => storage.remove(location).catch(() => undefined)));
      if (jobId) {
        await ownerPool.query("DELETE FROM media_library.media_export_part_checkpoints WHERE job_id=$1", [jobId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM media_library.media_export_items WHERE job_id=$1", [jobId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM media_library.media_export_artifacts WHERE job_id=$1", [jobId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM media_library.media_export_jobs WHERE id=$1", [jobId]).catch(() => undefined);
      }
      await ownerPool.query("DELETE FROM account_platform.resource_grants WHERE id=ANY($1::uuid[])", [grantIds]).catch(() => undefined);
      await ownerPool.query("DELETE FROM account_platform.resource_grants WHERE id=ANY($1::uuid[])", [expiryGrantIds]).catch(() => undefined);
      await ownerPool.query("DELETE FROM media_library.album_items WHERE media_id=ANY($1::uuid[])", [mediaIds]).catch(() => undefined);
      if (albumId) await ownerPool.query("DELETE FROM media_library.albums WHERE id=$1", [albumId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM app_internal.binary_objects WHERE resource_id=ANY($1::uuid[])", [mediaIds]).catch(() => undefined);
      await ownerPool.query("DELETE FROM media_library.media WHERE id=ANY($1::uuid[])", [mediaIds]).catch(() => undefined);
      await ownerPool.query("DELETE FROM account_platform.resources WHERE id=ANY($1::uuid[])", [mediaIds]).catch(() => undefined);
      if (albumId) await ownerPool.query("DELETE FROM account_platform.resources WHERE id=$1", [albumId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM account_platform.sessions WHERE id=ANY($1::uuid[])", [[ownerSessionId, partnerSessionId]]).catch(() => undefined);
      await ownerPool.query("DELETE FROM account_platform.couple_memberships WHERE space_id=$1", [spaceId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM account_platform.couple_spaces WHERE id=$1", [spaceId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM account_platform.pairing_invitations WHERE id=$1", [invitationId]).catch(() => undefined);
      for (const accountId of [ownerId, partnerId]) {
        await ownerPool.query("DELETE FROM app_internal.outbox WHERE actor_id=$1", [accountId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM app_internal.audit_events WHERE actor_id=$1", [accountId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM app_internal.command_receipts WHERE actor_id=$1", [accountId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM account_platform.accounts WHERE id=$1", [accountId]).catch(() => undefined);
      }
    }
  }, 120_000);

  it("fences cancellation against a real artifact upload and completion", async () => {
    const runRace = async (cancelAfterUpload: boolean) => {
      const ownerId = randomUUID();
      const partnerId = randomUUID();
      const spaceId = randomUUID();
      const invitationId = randomUUID();
      const ownerSessionId = randomUUID();
      const partnerSessionId = randomUUID();
      const ownerToken = randomBytes(32).toString("base64url");
      const partnerToken = randomBytes(32).toString("base64url");
      const ownerHash = digest(ownerToken);
      const sourceBytes = Buffer.from(cancelAfterUpload ? "cancel-after-upload synthetic source" : "complete-before-cancel synthetic source");
      const source: BinaryLocation = {
        bucket: "media",
        object_key: randomUUID(),
        byte_size: sourceBytes.byteLength,
        sha256: digest(sourceBytes),
      };
      const artifactLocations: BinaryLocation[] = [];
      let mediaId: string | undefined;
      let jobId: string | undefined;
      try {
        await ownerPool.query("BEGIN");
        await ownerPool.query(
          "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')",
          [ownerId, partnerId],
        );
        await ownerPool.query(
          "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,clock_timestamp()+interval '1 hour'),($4,$5,$6,clock_timestamp()+interval '1 hour')",
          [ownerSessionId, ownerId, ownerHash, partnerSessionId, partnerId, digest(partnerToken)],
        );
        await ownerPool.query(
          "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
          [invitationId, ownerId, digest(randomBytes(32).toString("base64url"))],
        );
        await ownerPool.query(
          "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
          [invitationId, partnerId],
        );
        await ownerPool.query(
          "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
          [invitationId],
        );
        await ownerPool.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [spaceId, invitationId]);
        await ownerPool.query(
          "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
          [spaceId, ownerId, partnerId],
        );
        await ownerPool.query("COMMIT");

        await storage.write(source, sourceBytes);
        mediaId = (await ownerPool.query<{ id: string }>(
          "SELECT app_internal.register_media($1,$2,$3,'text/plain','media',$4,$5,$6) AS id",
          [ownerHash, randomUUID(), "Synthetic cancellation race source", source.object_key, source.byte_size, source.sha256],
        )).rows[0]?.id;
        expect(mediaId).toBeTruthy();
        jobId = (await runtimeDb.query<{ id: string }>(
          "SELECT app_internal.create_media_export_request($1,$2,'selection',NULL,$3::uuid[],'[]'::jsonb) AS id",
          [ownerHash, randomUUID(), [mediaId]],
        )).rows[0]?.id;
        expect(jobId).toBeTruthy();

        const workerStorage = {
          openReadStream: storage.openReadStream.bind(storage),
          writeStream: async (
            address: Omit<BinaryLocation, "sha256">,
            body: ReadableStream<Uint8Array>,
          ) => {
            const artifact = await storage.writeStream(address, body);
            artifactLocations.push(artifact);
            if (cancelAfterUpload) {
              const cancelled = await runtimeDb.query<{ cancel_media_export_request: boolean }>(
                "SELECT app_internal.cancel_media_export_request($1,$2) AS cancel_media_export_request",
                [ownerHash, jobId],
              );
              expect(cancelled.rows[0]?.cancel_media_export_request).toBe(true);
            }
            return artifact;
          },
          remove: storage.remove.bind(storage),
        };
        let lostCompletionResponse = false;
        const workerDb = {
          query: async (statement: string, values?: unknown[]) => {
            const result = await runtimeDb.query(statement, values);
            if (
              !cancelAfterUpload &&
              !lostCompletionResponse &&
              statement.includes("complete_media_export_job")
            ) {
              lostCompletionResponse = true;
              throw new Error("completion committed but response was lost");
            }
            return result;
          },
        };
        const result = await new MediaExportWorker(
          workerDb as never,
          workerStorage as never,
          1024 * 1024,
        ).processNext();
        expect(lostCompletionResponse).toBe(!cancelAfterUpload);

        const job = await ownerPool.query<{ status: string; exported_count: string; skipped_count: string }>(
          "SELECT status,exported_count::text,skipped_count::text FROM media_library.media_export_jobs WHERE id=$1",
          [jobId],
        );
        const artifacts = await ownerPool.query<{ object_key: string }>(
          "SELECT object_key FROM media_library.media_export_artifacts WHERE job_id=$1",
          [jobId],
        );
        const retainedSource = await storage.read(source);
        expect(retainedSource).toEqual(sourceBytes);

        if (cancelAfterUpload) {
          expect(result).toBe("failed");
          expect(job.rows[0]).toMatchObject({ status: "cancelled" });
          expect(artifacts.rows).toHaveLength(0);
          expect(artifactLocations).toHaveLength(1);
          await expect(storage.read(artifactLocations[0]!)).rejects.toThrow();
          return;
        }

        expect(result).toBe("completed");
        expect(job.rows[0]).toMatchObject({ status: "completed", exported_count: "1", skipped_count: "0" });
        expect(artifacts.rows).toHaveLength(1);
        expect(artifactLocations).toHaveLength(1);
        const cancelled = await runtimeDb.query<{ cancel_media_export_request: boolean }>(
          "SELECT app_internal.cancel_media_export_request($1,$2) AS cancel_media_export_request",
          [ownerHash, jobId],
        );
        expect(cancelled.rows[0]?.cancel_media_export_request).toBe(false);
        const afterCancel = await ownerPool.query<{ status: string }>(
          "SELECT status FROM media_library.media_export_jobs WHERE id=$1",
          [jobId],
        );
        expect(afterCancel.rows[0]?.status).toBe("completed");

        const sessions = new SessionService(runtimeDb, new AuthProvider("http://127.0.0.1:54321"));
        const pairing = new PairingService(runtimeDb);
        const handler = mediaExportArtifactHandler({
          origin: appOrigin,
          sessions,
          budgets: pairing,
          artifacts: new MediaExportArtifactService(runtimeDb, storage),
        });
        const response = await handler(
          new Request(appOrigin + "/api/media/export/" + jobId, {
            headers: {
              Cookie: "ourspace_session=" + ownerSessionId + ":" + ownerToken,
              Origin: appOrigin,
              "Sec-Fetch-Site": "same-origin",
            },
          }),
          jobId,
        );
        expect(response.status).toBe(200);
        const archive = Buffer.from(await response.arrayBuffer());
        expect(Number(response.headers.get("content-length"))).toBe(archive.byteLength);
        const manifest = JSON.parse(readStoredZipEntry(archive, "manifest.json").toString("utf8")) as {
          items: Array<{ id: string }>;
        };
        expect(manifest.items).toHaveLength(1);
        expect(manifest.items[0]?.id).toBe(mediaId);
        expect(readStoredZipEntry(archive, "media/" + mediaId + ".bin")).toEqual(sourceBytes);
      } finally {
        await ownerPool.query("ROLLBACK").catch(() => undefined);
        await Promise.all([source, ...artifactLocations].map((location) => storage.remove(location).catch(() => undefined)));
        if (jobId) {
          await ownerPool.query("DELETE FROM media_library.media_export_part_checkpoints WHERE job_id=$1", [jobId]).catch(() => undefined);
          await ownerPool.query("DELETE FROM media_library.media_export_items WHERE job_id=$1", [jobId]).catch(() => undefined);
          await ownerPool.query("DELETE FROM media_library.media_export_artifacts WHERE job_id=$1", [jobId]).catch(() => undefined);
          await ownerPool.query("DELETE FROM media_library.media_export_jobs WHERE id=$1", [jobId]).catch(() => undefined);
        }
        if (mediaId) {
          await ownerPool.query("DELETE FROM app_internal.binary_objects WHERE resource_id=$1", [mediaId]).catch(() => undefined);
          await ownerPool.query("DELETE FROM media_library.media WHERE id=$1", [mediaId]).catch(() => undefined);
          await ownerPool.query("DELETE FROM account_platform.resources WHERE id=$1", [mediaId]).catch(() => undefined);
        }
        await ownerPool.query("DELETE FROM account_platform.sessions WHERE id=ANY($1::uuid[])", [[ownerSessionId, partnerSessionId]]).catch(() => undefined);
        await ownerPool.query("DELETE FROM account_platform.couple_memberships WHERE space_id=$1", [spaceId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM account_platform.couple_spaces WHERE id=$1", [spaceId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM account_platform.pairing_invitations WHERE id=$1", [invitationId]).catch(() => undefined);
        for (const accountId of [ownerId, partnerId]) {
          await ownerPool.query("DELETE FROM app_internal.outbox WHERE actor_id=$1", [accountId]).catch(() => undefined);
          await ownerPool.query("DELETE FROM app_internal.audit_events WHERE actor_id=$1", [accountId]).catch(() => undefined);
          await ownerPool.query("DELETE FROM app_internal.command_receipts WHERE actor_id=$1", [accountId]).catch(() => undefined);
          await ownerPool.query("DELETE FROM account_platform.accounts WHERE id=$1", [accountId]).catch(() => undefined);
        }
      }
    };

    await runRace(true);
    await runRace(false);
  }, 120_000);

  it("constructs the authenticated worker runtime and safely polls an empty local queue", async () => {
    const pending = await ownerPool.query<{ count: string }>(
      "SELECT count(*)::text AS count FROM media_library.media_export_jobs WHERE status IN ('queued','processing')",
    );
    expect(pending.rows[0]?.count).toBe("0");
    const keys = [
      "MEDIA_EXPORT_WORKER_TOKEN",
      "SUPABASE_STORAGE_URL",
      "SUPABASE_STORAGE_SERVER_TOKEN",
      "MEDIA_MAX_EXPORT_BYTES",
    ] as const;
    const previous = new Map(keys.map((key) => [key, process.env[key]]));
    process.env.MEDIA_EXPORT_WORKER_TOKEN = randomBytes(32).toString("base64url");
    process.env.SUPABASE_STORAGE_URL = storageUrl.origin;
    process.env.SUPABASE_STORAGE_SERVER_TOKEN = localStorageCredential();
    process.env.MEDIA_MAX_EXPORT_BYTES = String(10 * 1024 * 1024);
    try {
      const handler = mediaExportWorkerRuntime();
      const response = await handler(new Request(`${appOrigin}/api/internal/media-export/worker`, {
        method: "POST",
        headers: { Authorization: `Bearer ${process.env.MEDIA_EXPORT_WORKER_TOKEN}` },
      }));
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ result: "idle" });
    } finally {
      for (const key of keys) {
        const value = previous.get(key);
        if (value === undefined) delete process.env[key];
        else process.env[key] = value;
      }
    }
  });
  it("registers media through the authenticated HTTP route against live PostgreSQL", async () => {
    const accountId = randomUUID();
    const sessionId = randomUUID();
    const token = randomBytes(32).toString("base64url");
    const commandId = randomUUID();
    const objectKey = randomUUID();
    let mediaId: string | undefined;

    try {
      await ownerPool.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [accountId]);
      await ownerPool.query(
        "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,clock_timestamp()+interval '1 hour')",
        [sessionId, accountId, digest(token)],
      );
      const input = {
        commandId,
        title: "HTTP registration regression",
        mimeType: "image/png",
        bucket: "media",
        objectKey,
        byteSize: 128,
        sha256: "a".repeat(64),
      };
      const response = await registerMedia(new NextRequest(`${appOrigin}/api/media/register`, {
        method: "POST",
        headers: {
          Origin: appOrigin,
          "Sec-Fetch-Site": "same-origin",
          Cookie: `ourspace_session=${sessionId}:${token}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(input),
      }));
      const responseBody = await response.json() as { error?: string; id?: string };
      expect(response.status, JSON.stringify(responseBody)).toBe(200);
      const result = responseBody as { id: string };
      expect(result.id).toMatch(/^[0-9a-f-]{36}$/);
      mediaId = result.id;
      const stored = await ownerPool.query<{ title: string; byte_size: string }>(
        "SELECT title,byte_size::text FROM app_internal.read_media_detail($1,$2)",
        [digest(token), mediaId],
      );
      expect(stored.rows[0]).toMatchObject({ title: "HTTP registration regression", byte_size: "128" });
    } finally {
      if (mediaId) {
        await ownerPool.query("DELETE FROM app_internal.binary_objects WHERE resource_id=$1", [mediaId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM media_library.media WHERE id=$1", [mediaId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM account_platform.resources WHERE id=$1", [mediaId]).catch(() => undefined);
      }
      await ownerPool.query("DELETE FROM account_platform.sessions WHERE id=$1", [sessionId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM app_internal.outbox WHERE actor_id=$1", [accountId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM app_internal.audit_events WHERE actor_id=$1", [accountId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM app_internal.command_receipts WHERE actor_id=$1", [accountId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM account_platform.accounts WHERE id=$1", [accountId]).catch(() => undefined);
    }
  }, 30_000);
});
