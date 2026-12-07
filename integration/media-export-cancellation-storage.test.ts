import { createHmac, createHash, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { MediaExportWorker } from "../src/modules/media-library/media/exports/export-worker.server";
import { PrivateStorage, StorageObjectUnavailableError, type BinaryLocation } from "../src/server/shared/private-storage.server";
import { expect, test } from "vitest";

const storageBase = "http://127.0.0.1:55435";

function localStorageCredential() {
  const key = readFileSync(".local/storage-jwt-secret", "utf8").trim();
  const now = Math.floor(Date.now() / 1000);
  const data = [
    { alg: "HS256", typ: "JWT" },
    { role: "service_role", iat: now, exp: now + 300 },
  ].map((value) => Buffer.from(JSON.stringify(value)).toString("base64url")).join(".");
  return `${data}.${createHmac("sha256", key).update(data).digest("base64url")}`;
}

async function runRace(completionWins: boolean) {
  const storage = new PrivateStorage(storageBase, async () => localStorageCredential(), 1024 * 1024);
  const mediaId = randomUUID();
  const jobId = randomUUID();
  const source: BinaryLocation = {
    bucket: "media",
    object_key: randomUUID(),
    byte_size: 21,
    sha256: createHash("sha256").update("synthetic race source").digest("hex"),
  };
  const sourceBytes = Buffer.from("synthetic race source");
  let uploaded: BinaryLocation | undefined;
  let cancellationWon = false;
  await storage.write(source, sourceBytes);

  const workerStorage = {
    openReadStream: storage.openReadStream.bind(storage),
    writeStream: async (
      address: Omit<BinaryLocation, "sha256">,
      stream: ReadableStream<Uint8Array>,
    ) => {
      uploaded = { ...address, sha256: "0".repeat(64) };
      const result = await storage.writeStream(address, stream);
      uploaded = result;
      if (!completionWins) cancellationWon = true;
      return result;
    },
    remove: storage.remove.bind(storage),
  };
  let completeCalls = 0;
  let removeChecks = 0;
  const query = async (statement: string) => {
    if (statement.includes("claim_media_export_job"))
      return { rows: [{
        job_id: jobId,
        actor_id: randomUUID(),
        scope: "selection",
        album_id: null,
        media_ids: [mediaId],
        lease_token: randomUUID(),
      }] };
    if (statement.includes("resolve_media_export_source"))
      return { rows: [{
        bucket: source.bucket,
        object_key: source.object_key,
        byte_size: source.byte_size,
        sha256: source.sha256,
        original_name: "synthetic.txt",
        mime_type: "text/plain",
        title: null,
        album_title: null,
        memory_date: null,
        tags: [],
        source_variant_id: null,
      }] };
    if (statement.includes("complete_media_export_job")) {
      completeCalls++;
      return { rows: [{ complete_media_export_job: completionWins }] };
    }
    if (statement.includes("fail_media_export_job"))
      return { rows: [{ fail_media_export_job: false }] };
    if (statement.includes("can_remove_cancelled_media_export_artifact")) {
      removeChecks++;
      return { rows: [{ can_remove_cancelled_media_export_artifact: cancellationWon }] };
    }
    return { rows: [{ record_media_export_progress: true }] };
  };

  try {
    const worker = new MediaExportWorker({ query } as never, workerStorage as never, 1024 * 1024);
    await expect(worker.processNext()).resolves.toBe(completionWins ? "completed" : "failed");
    expect(uploaded).toBeDefined();
    if (completionWins) {
      expect(completeCalls).toBe(1);
      expect(removeChecks).toBe(0);
      expect(await storage.read(uploaded!)).toHaveLength(uploaded!.byte_size);
    } else {
      expect(cancellationWon).toBe(true);
      expect(completeCalls).toBe(2);
      expect(removeChecks).toBe(1);
      await expect(storage.read(uploaded!)).rejects.toThrow(StorageObjectUnavailableError);
    }
  } finally {
    await storage.remove(source).catch(() => undefined);
    if (uploaded) await storage.remove(uploaded).catch(() => undefined);
  }
}

test("removes the real private Storage object when cancellation wins after upload", async () => {
  await runRace(false);
}, 30_000);

test("retains a real artifact when completion wins the cancellation race", async () => {
  await runRace(true);
}, 30_000);
