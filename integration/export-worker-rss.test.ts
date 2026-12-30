import { MediaExportArtifactService } from "../src/modules/media-library/media/exports/export-artifact.server";
import { MediaExportWorker } from "../src/modules/media-library/media/exports/export-worker.server";
import { createHmac, randomUUID } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { freemem } from "node:os";
import { PrivateStorage, type BinaryLocation } from "../src/server/shared/private-storage.server";
import { expect, test } from "vitest";

const storageBase = "http://127.0.0.1:55435";
const maxBytes = 524_288_000;
// Fixed-width UUIDs and the manifest + ZIP headers for this single binary fixture.
const sourceBytes = maxBytes - 868;

function localStorageCredential() {
  const key = readFileSync(".local/storage-jwt-secret", "utf8").trim();
  const now = Math.floor(Date.now() / 1000);
  const data = [
    { alg: "HS256", typ: "JWT" },
    { role: "service_role", iat: now, exp: now + 300 },
  ].map((value) => Buffer.from(JSON.stringify(value)).toString("base64url")).join(".");
  return `${data}.${createHmac("sha256", key).update(data).digest("base64url")}`;
}

function repeatedBytes(byteLength: number) {
  let remaining = byteLength;
  const chunk = Buffer.alloc(64 * 1024, 0x5a);
  return new ReadableStream<Uint8Array>({
    pull(controller) {
      if (remaining === 0) {
        controller.close();
        return;
      }
      const size = Math.min(remaining, chunk.byteLength);
      controller.enqueue(chunk.subarray(0, size));
      remaining -= size;
    },
  }, { highWaterMark: 1 });
}

test("measures a maximum export through local Storage upload, read-back and delivery", async () => {
  expect(freemem()).toBeGreaterThan(1_400_000_000);
  expect(readFileSync(".local/storage-jwt-secret", "utf8").trim().length).toBeGreaterThan(0);
  const headers = { Authorization: `Bearer ${localStorageCredential()}` };
  const bucket = await fetch(`${storageBase}/bucket/media-exports`, { headers });
  expect(bucket.status).toBe(200);
  expect((await bucket.json()).public).toBe(false);

  const storage = new PrivateStorage(storageBase, async () => localStorageCredential(), maxBytes);
  const jobId = randomUUID();
  const mediaId = randomUUID();
  const sourceKey = randomUUID();
  const session = Buffer.alloc(32, 0x42).toString("base64url");
  const sourceAddress: BinaryLocation = {
    bucket: "media",
    object_key: sourceKey,
    byte_size: sourceBytes,
    sha256: "0".repeat(64),
  };
  let source: BinaryLocation = sourceAddress;
  let artifact: BinaryLocation | undefined;
  const workerStorage = {
    openReadStream: storage.openReadStream.bind(storage),
    writeStream: async (
      address: { bucket: string; object_key: string; byte_size: number },
      body: ReadableStream<Uint8Array>,
    ) => {
      artifact = { ...address, sha256: "0".repeat(64) };
      artifact = await storage.writeStream(address, body);
      return artifact;
    },
    remove: storage.remove.bind(storage),
  };
  const db = {
    async query(statement: string, params?: unknown[]) {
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
          bucket: "media",
          object_key: sourceKey,
          byte_size: source.byte_size,
          sha256: source.sha256,
          original_name: "synthetic.bin",
          mime_type: "application/octet-stream",
          title: null,
          album_title: null,
          memory_date: null,
          tags: [],
          source_variant_id: null,
        }] };
      if (statement.includes("complete_media_export_job")) {
        artifact = {
          bucket: "media-exports",
          object_key: String(params?.[2]),
          byte_size: Number(params?.[3]),
          sha256: String(params?.[4]),
        };
        return { rows: [{ complete_media_export_job: true }] };
      }
      if (statement.includes("read_media_export_artifact"))
        return { rows: artifact ? [{ ...artifact, expires_at: new Date(Date.now() + 60_000) }] : [] };
      if (statement.includes("fail_media_export_job"))
        return { rows: [{ fail_media_export_job: true }] };
      return { rows: [{ record_media_export_progress: true }] };
    },
  };

  const rssSamples = [process.memoryUsage().rss];
  const interval = setInterval(() => rssSamples.push(process.memoryUsage().rss), 25);
  let deliveryBytes = 0;
  try {
    const uploadedSource = await storage.writeStream(
      sourceAddress,
      repeatedBytes(sourceBytes),
    );
    source = uploadedSource;
    const worker = new MediaExportWorker(db as never, workerStorage as never, maxBytes);
    await expect(worker.processNext()).resolves.toBe("completed");
    expect(artifact).toBeDefined();

    const artifactService = new MediaExportArtifactService(db as never, storage);
    const delivery = await artifactService.read(session, jobId);
    expect(delivery).not.toBeNull();
    const reader = delivery!.stream.getReader();
    try {
      for (;;) {
        const part = await reader.read();
        if (part.done) break;
        deliveryBytes += part.value.byteLength;
      }
    } finally {
      reader.releaseLock();
    }
    expect(deliveryBytes).toBe(delivery!.byteSize);
    expect(delivery!.byteSize).toBe(maxBytes);
  } finally {
    clearInterval(interval);
    await storage.remove(source).catch(() => undefined);
    if (artifact) await storage.remove(artifact).catch(() => undefined);
  }

  const peakRss = Math.max(...rssSamples);
  const measurement = {
    baselineRssBytes: rssSamples[0],
    peakRssBytes: peakRss,
    peakRssMiB: Math.round((peakRss / 1024 / 1024) * 10) / 10,
    peakIncreaseMiB: Math.round(((peakRss - rssSamples[0]) / 1024 / 1024) * 10) / 10,
    workers: 1,
    sourceBytes,
    deliveredArtifactBytes: deliveryBytes,
    path: "PrivateStorage openReadStream/ZIP stream/writeStream/read-back/artifact delivery on local loopback Storage",
  };
  mkdirSync(".local", { recursive: true });
  writeFileSync(".local/m02-worker-rss-storage-measurement.json", `${JSON.stringify(measurement, null, 2)}\n`);
  expect(peakRss).toBeGreaterThan(rssSamples[0]);
}, 180_000);

test("measures two concurrent maximum exports through local Storage upload, read-back and delivery", async () => {
  expect(freemem()).toBeGreaterThan(1_800_000_000);
  expect(readFileSync(".local/storage-jwt-secret", "utf8").trim().length).toBeGreaterThan(0);
  const headers = { Authorization: `Bearer ${localStorageCredential()}` };
  const bucket = await fetch(`${storageBase}/bucket/media-exports`, { headers });
  expect(bucket.status).toBe(200);
  expect((await bucket.json()).public).toBe(false);

  const storage = new PrivateStorage(storageBase, async () => localStorageCredential(), maxBytes);
  const session = Buffer.alloc(32, 0x42).toString("base64url");
  const cases = Array.from({ length: 2 }, () => {
    const jobId = randomUUID();
    const mediaId = randomUUID();
    const sourceKey = randomUUID();
    const sourceAddress: BinaryLocation = {
      bucket: "media",
      object_key: sourceKey,
      byte_size: sourceBytes,
      sha256: "0".repeat(64),
    };
    let source: BinaryLocation = sourceAddress;
    let artifact: BinaryLocation | undefined;
    const workerStorage = {
      openReadStream: storage.openReadStream.bind(storage),
      writeStream: async (
        address: { bucket: string; object_key: string; byte_size: number },
        body: ReadableStream<Uint8Array>,
      ) => {
        artifact = await storage.writeStream(address, body);
        return artifact;
      },
      remove: storage.remove.bind(storage),
    };
    const db = {
      async query(statement: string, params?: unknown[]) {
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
            bucket: "media",
            object_key: sourceKey,
            byte_size: source.byte_size,
            sha256: source.sha256,
            original_name: "synthetic.bin",
            mime_type: "application/octet-stream",
            title: null,
            album_title: null,
            memory_date: null,
            tags: [],
            source_variant_id: null,
          }] };
        if (statement.includes("complete_media_export_job")) {
          artifact = {
            bucket: "media-exports",
            object_key: String(params?.[2]),
            byte_size: Number(params?.[3]),
            sha256: String(params?.[4]),
          };
          return { rows: [{ complete_media_export_job: true }] };
        }
        if (statement.includes("read_media_export_artifact"))
          return { rows: artifact ? [{ ...artifact, expires_at: new Date(Date.now() + 60_000) }] : [] };
        if (statement.includes("fail_media_export_job"))
          return { rows: [{ fail_media_export_job: true }] };
        return { rows: [{ record_media_export_progress: true }] };
      },
    };
    return {
      jobId,
      sourceAddress,
      get source() { return source; },
      set source(value: BinaryLocation) { source = value; },
      get artifact() { return artifact; },
      db,
      workerStorage,
    };
  });

  const rssSamples = [process.memoryUsage().rss];
  const interval = setInterval(() => rssSamples.push(process.memoryUsage().rss), 25);
  const deliveredBytes: number[] = [];
  try {
    await Promise.all(cases.map(async (item) => {
      item.source = await storage.writeStream(item.sourceAddress, repeatedBytes(sourceBytes));
    }));
    const results = await Promise.all(cases.map((item) =>
      new MediaExportWorker(item.db as never, item.workerStorage as never, maxBytes).processNext(),
    ));
    expect(results).toEqual(["completed", "completed"]);

    for (const item of cases) {
      expect(item.artifact).toBeDefined();
      const artifactService = new MediaExportArtifactService(item.db as never, storage);
      const delivery = await artifactService.read(session, item.jobId);
      expect(delivery).not.toBeNull();
      const reader = delivery!.stream.getReader();
      let bytes = 0;
      try {
        for (;;) {
          const part = await reader.read();
          if (part.done) break;
          bytes += part.value.byteLength;
        }
      } finally {
        reader.releaseLock();
      }
      expect(bytes).toBe(delivery!.byteSize);
      expect(delivery!.byteSize).toBe(maxBytes);
      deliveredBytes.push(bytes);
    }
  } finally {
    clearInterval(interval);
    await Promise.all(cases.flatMap((item) => [
      storage.remove(item.source).catch(() => undefined),
      item.artifact ? storage.remove(item.artifact).catch(() => undefined) : Promise.resolve(),
    ]));
  }

  const peakRss = Math.max(...rssSamples);
  const measurement = {
    baselineRssBytes: rssSamples[0],
    peakRssBytes: peakRss,
    peakRssMiB: Math.round((peakRss / 1024 / 1024) * 10) / 10,
    peakIncreaseMiB: Math.round(((peakRss - rssSamples[0]) / 1024 / 1024) * 10) / 10,
    workers: cases.length,
    sourceBytesPerWorker: sourceBytes,
    totalSourceBytes: sourceBytes * cases.length,
    deliveredArtifactBytes: deliveredBytes,
    path: "Two concurrent PrivateStorage openReadStream/ZIP stream/writeStream/read-back/artifact delivery paths on local loopback Storage; DB ACL projection is synthetic",
  };
  mkdirSync(".local", { recursive: true });
  const measurementPath = ".local/m02-worker-rss-concurrent-storage-measurement.json";
  writeFileSync(measurementPath, `${JSON.stringify(measurement, null, 2)}\n`);
  expect(JSON.parse(readFileSync(measurementPath, "utf8"))).toEqual(measurement);
  expect(peakRss).toBeGreaterThan(rssSamples[0]);
}, 300_000);
