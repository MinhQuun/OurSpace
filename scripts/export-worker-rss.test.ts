import { createHash } from "node:crypto";
import { mkdirSync, writeFileSync } from "node:fs";
import { freemem } from "node:os";
import { afterEach, describe, expect, it } from "vitest";

import { MediaExportWorker } from "../src/modules/media-library/media/exports/export-worker.server";

const MAX_EXPORT_BYTES = 524_288_000;
const SOURCE_BYTES = MAX_EXPORT_BYTES - 2 * 1024 * 1024;

function repeatedBytes(byteLength: number): ReadableStream<Uint8Array> {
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
function makeWorker(workerIndex: number, rssSamples: number[]) {
  let reads = 0;
  const jobId = `00000000-0000-4000-8000-${String(workerIndex).padStart(12, "0")}`;
  const mediaId = `10000000-0000-4000-8000-${String(workerIndex).padStart(12, "0")}`;
  const query = async (statement: string) => {
    if (statement.includes("claim_media_export_job"))
      return {
        rows: [{
          job_id: jobId,
          actor_id: "20000000-0000-4000-8000-000000000001",
          scope: "selection",
          album_id: null,
          media_ids: [mediaId],
          lease_token: `30000000-0000-4000-8000-${String(workerIndex).padStart(12, "0")}`,
        }],
      };
    if (statement.includes("resolve_media_export_source"))
      return {
        rows: [{
          bucket: "media",
          object_key: `synthetic-${workerIndex}`,
          byte_size: SOURCE_BYTES,
          sha256: "0".repeat(64),
          original_name: "synthetic.bin",
          mime_type: "application/octet-stream",
          title: null,
          album_title: null,
          memory_date: null,
          tags: [],
          source_variant_id: null,
        }],
      };
    if (statement.includes("complete_media_export_job"))
      return { rows: [{ complete_media_export_job: true }] };
    if (statement.includes("fail_media_export_job"))
      return { rows: [{ fail_media_export_job: true }] };
    return { rows: [{ record_media_export_progress: true }] };
  };

  const storage = {
    openReadStream: async () => {
      reads++;
      rssSamples.push(process.memoryUsage().rss);
      return repeatedBytes(SOURCE_BYTES);
    },
    writeStream: async (
      location: { bucket: string; object_key: string; byte_size: number },
      stream: ReadableStream<Uint8Array>,
    ) => {
      const digest = createHash("sha256");
      const reader = stream.getReader();
      let bytesWritten = 0;
      try {
        for (;;) {
          const part = await reader.read();
          if (part.done) break;
          bytesWritten += part.value.byteLength;
          digest.update(part.value);
        }
      } finally {
        reader.releaseLock();
      }
      return {
        ...location,
        byte_size: bytesWritten,
        sha256: digest.digest("hex"),
      };
    },
    remove: async () => undefined,
  };

  return {
    worker: new MediaExportWorker({ query } as never, storage as never, MAX_EXPORT_BYTES),
    getReads: () => reads,
  };
}

describe("maximum-size export worker RSS measurement", () => {
  const intervals: NodeJS.Timeout[] = [];
  afterEach(() => intervals.splice(0).forEach(clearInterval));

  it("measures two concurrent workers at the supported export size", async () => {
    const freeMemory = freemem();
    expect(freeMemory).toBeGreaterThan(1_400_000_000);

    const rssSamples = [process.memoryUsage().rss];
    const baselineRss = rssSamples[0];
    intervals.push(setInterval(() => rssSamples.push(process.memoryUsage().rss), 25));
    const workers = [makeWorker(1, rssSamples), makeWorker(2, rssSamples)];

    const results = await Promise.all(workers.map(({ worker }) => worker.processNext()));
    const peakRss = Math.max(...rssSamples);
    const measurement = {
      baselineRssBytes: baselineRss,
      peakRssBytes: peakRss,
      peakRssMiB: Math.round((peakRss / 1024 / 1024) * 10) / 10,
      peakIncreaseMiB: Math.round(((peakRss - baselineRss) / 1024 / 1024) * 10) / 10,
      workers: workers.length,
      sourceBytesPerWorker: SOURCE_BYTES,
      sourceBytesTotal: SOURCE_BYTES * workers.length,
      results,
    };
    mkdirSync(".local", { recursive: true });
    writeFileSync(".local/m02-worker-rss-measurement.json", `${JSON.stringify(measurement, null, 2)}\n`);

    expect(results).toEqual(["completed", "completed"]);
    expect(workers.map(({ getReads }) => getReads())).toEqual([2, 2]);
    expect(peakRss).toBeGreaterThan(baselineRss);
  }, 180_000);
});
