import { loadEnvConfig } from "@next/env";
import { createHash, createHmac, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import { afterAll, describe, expect, it } from "vitest";
import { MediaExportWorker } from "../src/modules/m02/media/export-worker.server";
import { MediaExportArtifactService } from "../src/modules/m02/media/export-artifact.server";
import { AuthProvider } from "../src/modules/m10/auth/provider.server";
import { SessionService } from "../src/modules/m10/auth/session.server";
import { PairingService } from "../src/modules/m10/pairing/service.server";
import { mediaExportArtifactHandler } from "../src/server/media-export-artifact-http.server";
import { mediaExportWorkerRuntime } from "../src/server/media-export-worker-runtime.server";
import { createDatabase } from "../src/server/database.server";
import { PrivateStorage, type BinaryLocation } from "../src/server/private-storage.server";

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

function digest(value: string) {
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

  it("downloads verified ZIP bytes and denies a revocation during Storage verification", async () => {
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
    let mediaId: string = randomUUID();
    const mediaCommandId = randomUUID();
    const exportCommandId = randomUUID();
    const grantId = randomUUID();
    const sourceBytes = Buffer.from(`private-media-${randomUUID()}`);
    const source: BinaryLocation = {
      bucket: "media",
      object_key: randomUUID(),
      byte_size: sourceBytes.byteLength,
      sha256: digest(sourceBytes.toString("utf8")),
    };
    let jobId: string | undefined;
    let artifact: BinaryLocation | undefined;

    try {
      await ownerPool.query("BEGIN");
      await ownerPool.query(
        "INSERT INTO m10.accounts(id,state) VALUES ($1,'active'),($2,'active')",
        [ownerId, partnerId],
      );
      await ownerPool.query(
        "INSERT INTO m10.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,clock_timestamp()+interval '1 hour'),($4,$5,$6,clock_timestamp()+interval '1 hour')",
        [ownerSessionId, ownerId, ownerHash, partnerSessionId, partnerId, partnerHash],
      );
      await ownerPool.query(
        "INSERT INTO m10.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
        [invitationId, ownerId, digest(randomBytes(32).toString("base64url"))],
      );
      await ownerPool.query(
        "UPDATE m10.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
        [invitationId, partnerId],
      );
      await ownerPool.query(
        "UPDATE m10.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
        [invitationId],
      );
      await ownerPool.query(
        "INSERT INTO m10.couple_spaces(id,invitation_id) VALUES ($1,$2)",
        [spaceId, invitationId],
      );
      await ownerPool.query(
        "INSERT INTO m10.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
        [spaceId, ownerId, partnerId],
      );
      await ownerPool.query("COMMIT");

      await storage.write(source, sourceBytes);
      const registered = await ownerPool.query<{ id: string }>(
        "SELECT app_internal.register_media($1,$2,$3,'image/png','media',$4,$5,$6) AS id",
        [ownerHash, mediaCommandId, `Artifact ${mediaId}`, source.object_key, source.byte_size, source.sha256],
      );
      mediaId = registered.rows[0]!.id;
      await ownerPool.query(
        "INSERT INTO m10.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role,can_download) VALUES ($1,$2,$3,$4,$5,'viewer',true)",
        [grantId, mediaId, ownerId, partnerId, spaceId],
      );
      jobId = (await runtimeDb.query<{ id: string }>(
        "SELECT app_internal.create_media_export_request($1,$2,'selection',NULL,ARRAY[$3::uuid],'[]'::jsonb) AS id",
        [partnerHash, exportCommandId, mediaId],
      )).rows[0]?.id;
      expect(jobId).toBeTruthy();

      const claim = await runtimeDb.query<Record<string, unknown>>(
        "SELECT * FROM app_internal.claim_media_export_job($1)",
        [120],
      );
      expect(claim.rows[0]?.job_id).toBe(jobId);
      const workerOperations: string[] = [];
      const workerDatabase = {
        query: async (statement: string, values?: unknown[]) => {
          try {
            return statement.includes("claim_media_export_job")
              ? claim
              : await runtimeDb.query(statement, values);
          } catch (error) {
            workerOperations.push(
              `${statement.match(/(?:claim|resolve|record|complete|fail|can_remove)[a-z_]*/i)?.[0] ?? "database"}:${error instanceof Error && "reason" in error ? String(error.reason) : error instanceof Error ? error.name : "error"}`,
            );
            throw error;
          }
        },
      };
      const workerStorage = {
        openReadStream: storage.openReadStream.bind(storage),
        writeStream: async (
          address: Omit<BinaryLocation, "sha256">,
          body: ReadableStream<Uint8Array>,
        ) => {
          try {
            artifact = await storage.writeStream(address, body);
            return artifact;
          } catch (error) {
            workerOperations.push(`storage-write:${error instanceof Error ? error.name : "error"}`);
            throw error;
          }
        },
        remove: storage.remove.bind(storage),
      };
      const worker = new MediaExportWorker(
        workerDatabase as never,
        workerStorage as never,
        10 * 1024 * 1024,
      );
      const workerResult = await worker.processNext();
      expect(workerResult, workerOperations.join("; ")).toBe("completed");
      expect(artifact).toBeDefined();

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
      const request = () => new Request(`${appOrigin}/api/media/export/${jobId}`, {
        headers: {
          Cookie: `ourspace_session=${partnerSessionId}:${partnerToken}`,
          Origin: appOrigin,
          "Sec-Fetch-Site": "same-origin",
        },
      });
      const allowed = await createHandler(storage)(request(), jobId!);
      expect(allowed.status).toBe(200);
      expect(allowed.headers.get("content-type")).toBe("application/zip");
      expect(allowed.headers.get("cache-control")).toContain("no-store");
      const deliveredBytes = Buffer.from(await allowed.arrayBuffer());
      expect(Number(allowed.headers.get("content-length"))).toBe(deliveredBytes.byteLength);
      expect(readStoredZipEntry(deliveredBytes, `media/${mediaId}.png`)).toEqual(sourceBytes);

      let revokedDuringVerify = false;
      const revokingStorage = {
        verify: async (location: BinaryLocation, signal?: AbortSignal) => {
          await storage.verify(location, signal);
          await ownerPool.query(
            "UPDATE m10.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1 AND revoked_at IS NULL",
            [grantId],
          );
          revokedDuringVerify = true;
        },
        openReadStream: storage.openReadStream.bind(storage),
      } as never;
      const denied = await createHandler(revokingStorage)(request(), jobId!);
      expect(revokedDuringVerify).toBe(true);
      expect(denied.status).toBe(404);
      expect(await denied.text()).not.toContain(sourceBytes.toString("utf8"));
    } finally {
      await ownerPool.query("ROLLBACK").catch(() => undefined);
      if (artifact) await storage.remove(artifact).catch(() => undefined);
      await storage.remove(source).catch(() => undefined);
      if (jobId) {
        await ownerPool.query("DELETE FROM m02.media_export_artifacts WHERE job_id=$1", [jobId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM m02.media_export_jobs WHERE id=$1", [jobId]).catch(() => undefined);
      }
      await ownerPool.query("DELETE FROM m10.resource_grants WHERE id=$1", [grantId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM app_internal.binary_objects WHERE resource_id=$1", [mediaId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM m02.media WHERE id=$1", [mediaId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM m10.resources WHERE id=$1", [mediaId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM m10.sessions WHERE id=ANY($1::uuid[])", [[ownerSessionId, partnerSessionId]]).catch(() => undefined);
      await ownerPool.query("DELETE FROM m10.couple_memberships WHERE space_id=$1", [spaceId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM m10.couple_spaces WHERE id=$1", [spaceId]).catch(() => undefined);
      await ownerPool.query("DELETE FROM m10.pairing_invitations WHERE id=$1", [invitationId]).catch(() => undefined);
      for (const accountId of [ownerId, partnerId]) {
        await ownerPool.query("DELETE FROM app_internal.outbox WHERE actor_id=$1", [accountId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM app_internal.audit_events WHERE actor_id=$1", [accountId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM app_internal.command_receipts WHERE actor_id=$1", [accountId]).catch(() => undefined);
        await ownerPool.query("DELETE FROM m10.accounts WHERE id=$1", [accountId]).catch(() => undefined);
      }
    }
  }, 120_000);

  it("constructs the authenticated worker runtime and safely polls an empty local queue", async () => {
    const pending = await ownerPool.query<{ count: string }>(
      "SELECT count(*)::text AS count FROM m02.media_export_jobs WHERE status IN ('queued','processing')",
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
});
