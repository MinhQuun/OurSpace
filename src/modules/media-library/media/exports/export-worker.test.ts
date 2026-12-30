import { createHash } from "node:crypto";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import {
  StorageObjectUnavailableError,
  StorageUnavailableError,
} from "@/server/shared/private-storage.server";
import { PrivateStorage } from "@/server/shared/private-storage.server";
import { MediaExportWorker } from "./export-worker.server";

async function collectStream(
  stream: ReadableStream<Uint8Array>,
): Promise<Buffer> {
  const reader = stream.getReader();
  const chunks: Uint8Array[] = [];
  try {
    for (;;) {
      const part = await reader.read();
      if (part.done)
        return Buffer.concat(chunks.map((chunk) => Buffer.from(chunk)));
      chunks.push(part.value);
    }
  } finally {
    await reader.cancel().catch(() => undefined);
    reader.releaseLock();
  }
}

function readableBytes(bytes: Uint8Array): ReadableStream<Uint8Array> {
  return new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(bytes);
      controller.close();
    },
  });
}
function withDigest(
  location: { bucket: string; object_key: string; byte_size: number },
  bytes: Uint8Array,
) {
  return {
    ...location,
    sha256: createHash("sha256").update(bytes).digest("hex"),
  };
}

function readStoredZipEntry(archive: Buffer, wanted: string): Buffer {
  let offset = 0;
  while (archive.readUInt32LE(offset) === 0x04034b50) {
    const nameLength = archive.readUInt16LE(offset + 26);
    const extraLength = archive.readUInt16LE(offset + 28);
    const byteLength = archive.readUInt32LE(offset + 18);
    const nameStart = offset + 30;
    const name = archive.toString("utf8", nameStart, nameStart + nameLength);
    const dataStart = nameStart + nameLength + extraLength;
    if (name === wanted)
      return archive.subarray(dataStart, dataStart + byteLength);
    offset = dataStart + byteLength;
  }
  throw new Error(`ZIP entry not found: ${wanted}`);
}

describe("MediaExportWorker finalization recovery", () => {
  beforeEach(() => vi.clearAllMocks());
  afterEach(() => vi.unstubAllGlobals());

  it("does not reopen a revoked source during ZIP assembly", async () => {
    const bytes = Buffer.from("photo");
    let checks = 0;
    const query = async (sql: string) => {
      if (sql.includes("claim_media_export_job"))
        return { rows: [{ scope: "selection", media_ids: ["photo"] }] };
      if (sql.includes("resolve_media_export_source"))
        return { rows: ++checks === 1 ? [withDigest(
          { bucket: "media", object_key: "photo", byte_size: bytes.length }, bytes,
        )] : [] };
      return { rows: [{ record_media_export_progress: true, fail_media_export_job: true }] };
    };
    const openReadStream = vi.fn(async () => readableBytes(bytes));
    const storage = {
      openReadStream,
      writeStream: async (_: unknown, stream: ReadableStream<Uint8Array>) => collectStream(stream),
      remove: async () => undefined,
    };
    const worker = new MediaExportWorker({ query } as never, storage as never, 1024 * 1024);
    await expect(worker.processNext()).resolves.toBe("failed");
    expect(checks).toBe(2);
    expect(openReadStream).toHaveBeenCalledOnce();
  });

  it("keeps the uploaded artifact when completion committed but its response was lost", async () => {
    const sourceBytes = Buffer.from("image");
    const objects = new Map<string, Buffer>();
    let completed = false;
    const job = {
      job_id: "00000000-0000-4000-8000-000000000001",
      actor_id: "00000000-0000-4000-8000-000000000002",
      scope: "album" as const,
      album_id: "00000000-0000-4000-8000-000000000006",
      media_ids: ["00000000-0000-4000-8000-000000000003"],
      lease_token: "00000000-0000-4000-8000-000000000004",
    };
    const query = vi.fn(async (statement: string) => {
      if (statement.includes("claim_media_export_job")) return { rows: [job] };
      if (statement.includes("resolve_media_export_source"))
        return {
          rows: [
            {
              bucket: "media",
              object_key: "00000000-0000-4000-8000-000000000005",
              byte_size: String(sourceBytes.byteLength),
              sha256: createHash("sha256").update(sourceBytes).digest("hex"),
              original_name: "camera.jpg",
              mime_type: "image/jpeg",
              title: "Synthetic photo",
              album_title: "Our anniversary",
              memory_date: "2024-05-06",
              tags: [{ id: "tag-1", value: "anniversary" }],
              source_variant_id: "00000000-0000-4000-8000-000000000007",
            },
          ],
        };
      if (statement.includes("complete_media_export_job")) {
        if (completed) return { rows: [{ complete_media_export_job: true }] };
        completed = true;
        throw new Error("connection dropped after transaction commit");
      }
      if (statement.includes("fail_media_export_job"))
        return { rows: [{ fail_media_export_job: !completed }] };
      return { rows: [{ record_media_export_progress: true }] };
    });
    const storage = {
      openReadStream: vi.fn(async () => readableBytes(sourceBytes)),
      writeStream: vi.fn(
        async (
          location: { bucket: string; object_key: string; byte_size: number },
          stream: ReadableStream<Uint8Array>,
        ) => {
          const bytes = await collectStream(stream);
          objects.set(location.object_key, bytes);
          return withDigest(location, bytes);
        },
      ),
      remove: vi.fn(async (location: { object_key: string }) => {
        objects.delete(location.object_key);
      }),
    };
    const worker = new MediaExportWorker(
      { query } as never,
      storage as never,
      1024 * 1024,
    );

    await expect(worker.processNext()).resolves.toBe("completed");
    expect(completed).toBe(true);
    expect(storage.writeStream).toHaveBeenCalledOnce();
    expect(
      query.mock.calls.filter(([statement]) =>
        statement.includes("complete_media_export_job"),
      ),
    ).toHaveLength(2);
    expect(query).not.toHaveBeenCalledWith(
      expect.stringContaining("fail_media_export_job"),
      expect.anything(),
    );
    expect(storage.remove).not.toHaveBeenCalled();
    expect(objects.size).toBe(1);
    const manifest = JSON.parse(
      readStoredZipEntry([...objects.values()][0], "manifest.json").toString(
        "utf8",
      ),
    );
    expect(manifest.version).toBe(2);
    expect(manifest.album).toEqual({
      id: job.album_id,
      title: "Our anniversary",
    });
    expect(manifest.items).toEqual([
      expect.objectContaining({
        id: job.media_ids[0],
        sourceVariantId: "00000000-0000-4000-8000-000000000007",
        memoryDate: "2024-05-06",
        tags: [{ id: "tag-1", value: "anniversary" }],
      }),
    ]);
  });

  it("packages the exact requested variant bytes and source metadata", async () => {
    const mediaId = "00000000-0000-4000-8000-000000000061";
    const variantId = "00000000-0000-4000-8000-000000000062";
    const originalBytes = Buffer.from("original with sensitive metadata");
    const variantBytes = Buffer.from("processed variant bytes");
    const variantObjectKey = "00000000-0000-4000-8000-000000000063";
    let archive: Buffer<ArrayBufferLike> = Buffer.alloc(0);
    const query = vi.fn(async (statement: string) => {
      if (statement.includes("claim_media_export_job"))
        return {
          rows: [
            {
              job_id: "00000000-0000-4000-8000-000000000064",
              actor_id: "00000000-0000-4000-8000-000000000065",
              scope: "selection",
              album_id: null,
              media_ids: [mediaId],
              lease_token: "00000000-0000-4000-8000-000000000066",
            },
          ],
        };
      if (statement.includes("resolve_media_export_source"))
        return {
          rows: [
            {
              bucket: "media",
              object_key: variantObjectKey,
              byte_size: variantBytes.byteLength,
              sha256: createHash("sha256").update(variantBytes).digest("hex"),
              original_name: "camera-original.jpg",
              mime_type: "image/webp",
              title: "Processed photo",
              album_title: null,
              memory_date: null,
              tags: [],
              source_variant_id: variantId,
            },
          ],
        };
      if (statement.includes("complete_media_export_job"))
        return { rows: [{ complete_media_export_job: true }] };
      if (statement.includes("fail_media_export_job"))
        return { rows: [{ fail_media_export_job: true }] };
      return { rows: [{ record_media_export_progress: true }] };
    });
    const storage = {
      openReadStream: vi.fn(async (location: { object_key: string }) =>
        readableBytes(
          location.object_key === variantObjectKey
            ? variantBytes
            : originalBytes,
        ),
      ),
      writeStream: vi.fn(
        async (
          location: { bucket: string; object_key: string; byte_size: number },
          stream: ReadableStream<Uint8Array>,
        ) => {
          archive = await collectStream(stream);
          return withDigest(location, archive);
        },
      ),
      remove: vi.fn(async () => undefined),
    };
    const worker = new MediaExportWorker(
      { query } as never,
      storage as never,
      1024 * 1024,
    );

    await expect(worker.processNext()).resolves.toBe("completed");
    expect(storage.openReadStream).toHaveBeenCalledWith(
      expect.objectContaining({
        bucket: "media",
        object_key: variantObjectKey,
        byte_size: variantBytes.byteLength,
      }),
    );
    expect(readStoredZipEntry(archive, `media/${mediaId}.webp`)).toEqual(
      variantBytes,
    );
    expect(archive.includes(originalBytes)).toBe(false);
    const manifest = JSON.parse(
      readStoredZipEntry(archive, "manifest.json").toString("utf8"),
    );
    expect(manifest.items).toEqual([
      expect.objectContaining({
        id: mediaId,
        sourceVariantId: variantId,
        mimeType: "image/webp",
        byteSize: variantBytes.byteLength,
        archivePath: `media/${mediaId}.webp`,
      }),
    ]);
  });

  it("exports HEIC originals with the HEIC extension and exact original bytes", async () => {
    const mediaId = "00000000-0000-4000-8000-000000000071";
    const sourceBytes = Buffer.from("synthetic private HEIC source bytes");
    const objectKey = "00000000-0000-4000-8000-000000000072";
    let archive: Buffer<ArrayBufferLike> = Buffer.alloc(0);
    const query = vi.fn(async (statement: string) => {
      if (statement.includes("claim_media_export_job"))
        return {
          rows: [
            {
              job_id: "00000000-0000-4000-8000-000000000073",
              actor_id: "00000000-0000-4000-8000-000000000074",
              scope: "selection",
              album_id: null,
              media_ids: [mediaId],
              lease_token: "00000000-0000-4000-8000-000000000075",
            },
          ],
        };
      if (statement.includes("resolve_media_export_source"))
        return {
          rows: [
            {
              bucket: "media",
              object_key: objectKey,
              byte_size: sourceBytes.byteLength,
              sha256: createHash("sha256").update(sourceBytes).digest("hex"),
              original_name: "chart.heic",
              mime_type: "image/heic",
              title: "Synthetic HEIC",
              album_title: null,
              memory_date: null,
              tags: [],
              source_variant_id: null,
            },
          ],
        };
      if (statement.includes("complete_media_export_job"))
        return { rows: [{ complete_media_export_job: true }] };
      if (statement.includes("fail_media_export_job"))
        return { rows: [{ fail_media_export_job: true }] };
      return { rows: [{ record_media_export_progress: true }] };
    });
    const storage = {
      openReadStream: vi.fn(async () => readableBytes(sourceBytes)),
      writeStream: vi.fn(
        async (
          location: { bucket: string; object_key: string; byte_size: number },
          stream: ReadableStream<Uint8Array>,
        ) => {
          archive = await collectStream(stream);
          return withDigest(location, archive);
        },
      ),
      remove: vi.fn(async () => undefined),
    };
    const worker = new MediaExportWorker(
      { query } as never,
      storage as never,
      1024 * 1024,
    );

    await expect(worker.processNext()).resolves.toBe("completed");
    expect(readStoredZipEntry(archive, `media/${mediaId}.heic`)).toEqual(
      sourceBytes,
    );
    const manifest = JSON.parse(
      readStoredZipEntry(archive, "manifest.json").toString("utf8"),
    );
    expect(manifest.items).toEqual([
      expect.objectContaining({
        id: mediaId,
        originalName: "chart.heic",
        mimeType: "image/heic",
        archivePath: `media/${mediaId}.heic`,
        byteSize: sourceBytes.byteLength,
      }),
    ]);
  });

  it("removes an unreferenced artifact after a queued cancellation wins finalization", async () => {
    const sourceBytes = Buffer.from("image");
    let objectKey = "";
    const query = vi.fn(async (statement: string) => {
      if (statement.includes("claim_media_export_job"))
        return {
          rows: [
            {
              job_id: "00000000-0000-4000-8000-000000000051",
              actor_id: "00000000-0000-4000-8000-000000000052",
              scope: "selection",
              album_id: null,
              media_ids: ["00000000-0000-4000-8000-000000000053"],
              lease_token: "00000000-0000-4000-8000-000000000054",
            },
          ],
        };
      if (statement.includes("resolve_media_export_source"))
        return {
          rows: [
            {
              bucket: "media",
              object_key: "00000000-0000-4000-8000-000000000055",
              byte_size: sourceBytes.length,
              sha256: createHash("sha256").update(sourceBytes).digest("hex"),
              original_name: null,
              mime_type: "image/jpeg",
              title: "Photo",
            },
          ],
        };
      if (statement.includes("complete_media_export_job"))
        throw new Error("job was cancelled before completion");
      if (statement.includes("fail_media_export_job"))
        return { rows: [{ fail_media_export_job: false }] };
      if (statement.includes("can_remove_cancelled_media_export_artifact"))
        return { rows: [{ can_remove_cancelled_media_export_artifact: true }] };
      return { rows: [{ record_media_export_progress: true }] };
    });
    const storage = {
      openReadStream: vi.fn(async () => readableBytes(sourceBytes)),
      writeStream: vi.fn(
        async (
          location: { bucket: string; object_key: string; byte_size: number },
          stream: ReadableStream<Uint8Array>,
        ) => {
          const bytes = await collectStream(stream);
          objectKey = location.object_key;
          return withDigest(location, bytes);
        },
      ),
      remove: vi.fn(async () => {
        objectKey = "";
      }),
    };
    const worker = new MediaExportWorker(
      { query } as never,
      storage as never,
      1024 * 1024,
    );

    await expect(worker.processNext()).resolves.toBe("failed");
    expect(storage.writeStream).toHaveBeenCalledOnce();
    expect(
      query.mock.calls.filter(([statement]) =>
        statement.includes("complete_media_export_job"),
      ),
    ).toHaveLength(2);
    expect(query).toHaveBeenCalledWith(
      expect.stringContaining("can_remove_cancelled_media_export_artifact"),
      expect.anything(),
    );
    expect(storage.remove).toHaveBeenCalledOnce();
    expect(objectKey).toBe("");
  });

  it("skips one unavailable object and exports remaining readable media", async () => {
    const healthy = Buffer.from("healthy image");
    const unavailableId = "00000000-0000-4000-8000-000000000013";
    const healthyId = "00000000-0000-4000-8000-000000000014";
    const ids = [unavailableId, healthyId];
    let resolvedIndex = 0;
    const query = vi.fn(async (statement: string) => {
      if (statement.includes("claim_media_export_job"))
        return {
          rows: [
            {
              job_id: "00000000-0000-4000-8000-000000000011",
              actor_id: "00000000-0000-4000-8000-000000000012",
              scope: "selection",
              album_id: null,
              media_ids: ids,
              lease_token: "00000000-0000-4000-8000-000000000015",
            },
          ],
        };
      if (statement.includes("resolve_media_export_source")) {
        const index = resolvedIndex++;
        const bytes = index === 0 ? Buffer.from("lost") : healthy;
        return {
          rows: [
            {
              bucket: "media",
              object_key: index === 0 ? unavailableId : healthyId,
              byte_size: String(bytes.byteLength),
              sha256: createHash("sha256").update(bytes).digest("hex"),
              original_name: null,
              mime_type: "image/jpeg",
              title: "Photo",
            },
          ],
        };
      }
      if (statement.includes("complete_media_export_job"))
        return { rows: [{ complete_media_export_job: true }] };
      if (statement.includes("fail_media_export_job"))
        return { rows: [{ fail_media_export_job: true }] };
      return { rows: [{ record_media_export_progress: true }] };
    });
    let uploaded: Uint8Array | undefined;
    const storage = {
      openReadStream: vi.fn(async (location: { object_key: string }) => {
        if (location.object_key === unavailableId)
          throw new StorageObjectUnavailableError();
        return readableBytes(healthy);
      }),
      writeStream: vi.fn(
        async (
          location: { bucket: string; object_key: string; byte_size: number },
          stream: ReadableStream<Uint8Array>,
        ) => {
          uploaded = await collectStream(stream);
          return withDigest(location, uploaded);
        },
      ),
      remove: vi.fn(async () => undefined),
    };
    const worker = new MediaExportWorker(
      { query } as never,
      storage as never,
      1024 * 1024,
    );

    await expect(worker.processNext()).resolves.toBe("completed");
    const archive = Buffer.from(uploaded!);
    const archiveText = archive.toString("utf8");
    expect(archiveText).toContain('"requestedCount": 2');
    expect(archiveText).toContain('"exportedCount": 1');
    expect(archiveText).toContain('"skippedCount": 1');
    expect(archiveText).toContain(`media/${healthyId}.jpg`);
    expect(archive.indexOf(healthy)).toBeGreaterThanOrEqual(0);
    expect(storage.openReadStream).toHaveBeenCalledTimes(3);
  });

  it("fails safely on a global Storage outage", async () => {
    const mediaId = "00000000-0000-4000-8000-000000000023";
    const bytes = Buffer.from("image");
    const query = vi.fn(async (statement: string) => {
      if (statement.includes("claim_media_export_job"))
        return {
          rows: [
            {
              job_id: "00000000-0000-4000-8000-000000000021",
              actor_id: "00000000-0000-4000-8000-000000000022",
              scope: "selection",
              album_id: null,
              media_ids: [mediaId],
              lease_token: "00000000-0000-4000-8000-000000000024",
            },
          ],
        };
      if (statement.includes("resolve_media_export_source"))
        return {
          rows: [
            {
              bucket: "media",
              object_key: mediaId,
              byte_size: String(bytes.byteLength),
              sha256: createHash("sha256").update(bytes).digest("hex"),
              original_name: null,
              mime_type: "image/jpeg",
              title: "Photo",
            },
          ],
        };
      if (statement.includes("fail_media_export_job"))
        return { rows: [{ fail_media_export_job: true }] };
      return { rows: [{ record_media_export_progress: true }] };
    });
    const storage = {
      openReadStream: vi.fn(async () => {
        throw new StorageUnavailableError();
      }),
      writeStream: vi.fn(async () => {
        throw new Error("unexpected archive upload");
      }),
      remove: vi.fn(async () => undefined),
    };
    const worker = new MediaExportWorker(
      { query } as never,
      storage as never,
      1024 * 1024,
    );

    await expect(worker.processNext()).resolves.toBe("failed");
    expect(storage.writeStream).not.toHaveBeenCalled();
    expect(storage.remove).not.toHaveBeenCalled();
    expect(query).toHaveBeenCalledWith(
      expect.stringContaining("fail_media_export_job"),
      expect.anything(),
    );
  });

  it("does not read an object that exceeds the remaining aggregate budget", async () => {
    const largeId = "00000000-0000-4000-8000-000000000031";
    const healthyId = "00000000-0000-4000-8000-000000000032";
    const healthy = Buffer.from("ok");
    let index = 0;
    const query = vi.fn(async (statement: string) => {
      if (statement.includes("claim_media_export_job"))
        return {
          rows: [
            {
              job_id: "00000000-0000-4000-8000-000000000033",
              actor_id: "00000000-0000-4000-8000-000000000034",
              scope: "selection",
              album_id: null,
              media_ids: [largeId, healthyId],
              lease_token: "00000000-0000-4000-8000-000000000035",
            },
          ],
        };
      if (statement.includes("resolve_media_export_source")) {
        const current = index++ === 0;
        const bytes = current ? Buffer.alloc(1025) : healthy;
        return {
          rows: [
            {
              bucket: "media",
              object_key: current ? largeId : healthyId,
              byte_size: bytes.byteLength,
              sha256: createHash("sha256").update(bytes).digest("hex"),
              original_name: null,
              mime_type: "image/jpeg",
              title: "Photo",
            },
          ],
        };
      }
      if (statement.includes("complete_media_export_job"))
        return { rows: [{ complete_media_export_job: true }] };
      if (statement.includes("fail_media_export_job"))
        return { rows: [{ fail_media_export_job: true }] };
      return { rows: [{ record_media_export_progress: true }] };
    });
    let archive: Uint8Array | undefined;
    const storage = {
      openReadStream: vi.fn(async (location: { object_key: string }) => {
        if (location.object_key === largeId)
          throw new Error("over-budget object must not be read");
        return readableBytes(healthy);
      }),
      writeStream: vi.fn(
        async (
          location: { bucket: string; object_key: string; byte_size: number },
          stream: ReadableStream<Uint8Array>,
        ) => {
          archive = await collectStream(stream);
          return withDigest(location, archive);
        },
      ),
      remove: vi.fn(async () => undefined),
    };
    const worker = new MediaExportWorker(
      { query } as never,
      storage as never,
      1024,
    );

    await expect(worker.processNext()).resolves.toBe("completed");
    expect(storage.openReadStream).toHaveBeenCalledTimes(2);
    expect(storage.openReadStream).toHaveBeenCalledWith(
      expect.objectContaining({ object_key: healthyId }),
    );
    expect(Buffer.from(archive!).toString("utf8")).toContain(
      '"skippedCount": 1',
    );
  });

  it("skips a real overlength Storage stream and packages the next object", async () => {
    const corruptId = "00000000-0000-4000-8000-000000000041";
    const healthyId = "00000000-0000-4000-8000-000000000042";
    const corruptExpected = Buffer.from("bad");
    const healthy = Buffer.from("ok");
    let sourceIndex = 0;
    let uploaded: Uint8Array = Buffer.alloc(0);
    vi.stubGlobal(
      "fetch",
      vi.fn(async (_url: string | URL | Request, init?: RequestInit) => {
        if (init?.method === "POST") {
          uploaded = await collectStream(
            init.body as ReadableStream<Uint8Array>,
          );
          return new Response(null, { status: 200 });
        }
        if (!init?.method && uploaded.length > 0)
          return new Response(Buffer.from(uploaded), {
            status: 200,
            headers: { "content-length": String(uploaded.length) },
          });
        const current = sourceIndex++;
        if (current === 0)
          return new Response(Buffer.from("bad!"), { status: 200 });
        return new Response(healthy, {
          status: 200,
          headers: { "content-length": String(healthy.length) },
        });
      }),
    );
    const query = vi.fn(async (statement: string) => {
      if (statement.includes("claim_media_export_job"))
        return {
          rows: [
            {
              job_id: "00000000-0000-4000-8000-000000000043",
              actor_id: "00000000-0000-4000-8000-000000000044",
              scope: "selection",
              album_id: null,
              media_ids: [corruptId, healthyId],
              lease_token: "00000000-0000-4000-8000-000000000045",
            },
          ],
        };
      if (statement.includes("resolve_media_export_source")) {
        const corrupt = sourceIndex === 0;
        const bytes = corrupt ? corruptExpected : healthy;
        return {
          rows: [
            {
              bucket: "media",
              object_key: corrupt ? corruptId : healthyId,
              byte_size: bytes.length,
              sha256: createHash("sha256").update(bytes).digest("hex"),
              original_name: null,
              mime_type: "image/jpeg",
              title: "Photo",
            },
          ],
        };
      }
      if (statement.includes("complete_media_export_job"))
        return { rows: [{ complete_media_export_job: true }] };
      if (statement.includes("fail_media_export_job"))
        return { rows: [{ fail_media_export_job: true }] };
      return { rows: [{ record_media_export_progress: true }] };
    });
    const storage = new PrivateStorage(
      "http://127.0.0.1:55435",
      async () => "test-token",
      1024,
    );
    const worker = new MediaExportWorker({ query } as never, storage, 1024);

    await expect(worker.processNext()).resolves.toBe("completed");
    expect(Buffer.from(uploaded).toString("utf8")).toContain(
      '"skippedCount": 1',
    );
    expect(Buffer.from(uploaded).indexOf(healthy)).toBeGreaterThanOrEqual(0);
    expect(sourceIndex).toBe(3);
  });

  it("pages a full-library snapshot and emits resumable parts", async () => {
    const mediaIds = Array.from(
      { length: 1005 },
      (_, index) =>
        `00000000-0000-4000-8000-${String(index + 100).padStart(12, "0")}`,
    );
    const bytes = Buffer.from("photo");
    const archives: Buffer[] = [];
    const parts: Array<{ part: number; cursor: number; exported: string[] }> =
      [];
    const query = vi.fn(async (statement: string, values?: unknown[]) => {
      if (statement.includes("claim_media_export_job"))
        return {
          rows: [
            {
              job_id: "00000000-0000-4000-8000-000000000071",
              actor_id: "00000000-0000-4000-8000-000000000072",
              scope: "library",
              album_id: null,
              media_ids: [],
              lease_token: "00000000-0000-4000-8000-000000000073",
              item_count: 1005,
              exported_count: 0,
              skipped_count: 0,
              library_cursor: 0,
              next_part: 1,
            },
          ],
        };
      if (statement.includes("list_media_export_snapshot_page")) {
        const after = Number(values?.[2] ?? 0);
        return {
          rows: mediaIds.slice(after, after + 200).map((media_id, index) => ({
            ordinal: after + index + 1,
            media_id,
          })),
        };
      }
      if (statement.includes("resolve_media_export_source"))
        return {
          rows: [
            {
              bucket: "media",
              object_key: values?.[2],
              byte_size: bytes.length,
              sha256: createHash("sha256").update(bytes).digest("hex"),
              original_name: null,
              mime_type: "image/jpeg",
              title: "Library photo",
              album_title: null,
              memory_date: null,
              tags: [],
              source_variant_id: null,
            },
          ],
        };
      if (statement.includes("complete_media_export_library_part")) {
        parts.push({
          part: Number(values?.[2]),
          cursor: Number(values?.[8]),
          exported: values?.[6] as string[],
        });
        return { rows: [{ complete_media_export_library_part: true }] };
      }
      if (statement.includes("fail_media_export_job"))
        return { rows: [{ fail_media_export_job: true }] };
      if (statement.includes("can_remove_cancelled_media_export_artifact"))
        return {
          rows: [{ can_remove_cancelled_media_export_artifact: false }],
        };
      return { rows: [{ record_media_export_progress: true }] };
    });
    const storage = {
      openReadStream: vi.fn(async () => readableBytes(bytes)),
      writeStream: vi.fn(
        async (
          location: { bucket: string; object_key: string; byte_size: number },
          stream: ReadableStream<Uint8Array>,
        ) => {
          const archive = await collectStream(stream);
          archives.push(archive);
          return withDigest(location, archive);
        },
      ),
      remove: vi.fn(async () => undefined),
    };
    const worker = new MediaExportWorker(
      { query } as never,
      storage as never,
      1024 * 1024,
    );

    await expect(worker.processNext()).resolves.toBe("completed");
    expect(parts.map((part) => part.exported.length)).toEqual([1000, 5]);
    expect(parts.map((part) => part.cursor)).toEqual([1000, 1005]);
    expect(archives).toHaveLength(2);
    const manifests = archives.map((archive) =>
      JSON.parse(readStoredZipEntry(archive, "manifest.json").toString("utf8")),
    );
    expect(manifests.map((manifest) => manifest.partNumber)).toEqual([1, 2]);
    expect(
      manifests.flatMap((manifest) =>
        manifest.items.map((item: { id: string }) => item.id),
      ),
    ).toEqual(mediaIds);
    expect(
      query.mock.calls.filter(([statement]) =>
        statement.includes("list_media_export_snapshot_page"),
      ).length,
    ).toBeGreaterThan(1);
    const resolved = query.mock.calls
      .filter(([statement]) => statement.includes("resolve_media_export_source"))
      .map(([, values]) => values?.[2]);
    // Each of the 1005 distinct IDs must be authorized on both passes.
    expect(resolved.sort()).toEqual([...mediaIds, ...mediaIds].sort());
  });

  it("fails a library job and keeps a rejected uploaded part in the durable cleanup queue", async () => {
    const mediaId = "00000000-0000-4000-8000-000000000081";
    const jobId = "00000000-0000-4000-8000-000000000082";
    const bytes = Buffer.from("library photo");
    let objectKey = "";
    const query = vi.fn(async (statement: string) => {
      if (statement.includes("claim_media_export_job"))
        return {
          rows: [
            {
              job_id: jobId,
              actor_id: "00000000-0000-4000-8000-000000000083",
              scope: "library",
              album_id: null,
              media_ids: [],
              lease_token: "00000000-0000-4000-8000-000000000084",
              item_count: 1,
              exported_count: 0,
              skipped_count: 0,
              library_cursor: 0,
              next_part: 1,
            },
          ],
        };
      if (statement.includes("list_media_export_snapshot_page"))
        return { rows: [{ ordinal: 1, media_id: mediaId }] };
      if (statement.includes("resolve_media_export_source"))
        return {
          rows: [
            {
              bucket: "media",
              object_key: mediaId,
              byte_size: bytes.length,
              sha256: createHash("sha256").update(bytes).digest("hex"),
              original_name: null,
              mime_type: "image/jpeg",
              title: "Library photo",
              memory_date: null,
              tags: [],
              source_variant_id: null,
            },
          ],
        };
      if (statement.includes("complete_media_export_library_part"))
        throw new Error("current media authorization was revoked");
      if (statement.includes("fail_media_export_library_part"))
        return { rows: [{ fail_media_export_library_part: true }] };
      return { rows: [{ record_media_export_progress: true }] };
    });
    const storage = {
      openReadStream: vi.fn(async () => readableBytes(bytes)),
      writeStream: vi.fn(
        async (
          location: { bucket: string; object_key: string; byte_size: number },
          stream: ReadableStream<Uint8Array>,
        ) => {
          await collectStream(stream);
          objectKey = location.object_key;
          return withDigest(location, Buffer.from("uploaded archive"));
        },
      ),
      remove: vi.fn(async () => undefined),
    };
    const worker = new MediaExportWorker(
      { query } as never,
      storage as never,
      1024 * 1024,
    );

    await expect(worker.processNext()).resolves.toBe("failed");
    expect(objectKey).not.toBe("");
    expect(
      query.mock.calls.filter(([statement]) =>
        statement.includes("complete_media_export_library_part"),
      ),
    ).toHaveLength(2);
    expect(query).toHaveBeenCalledWith(
      expect.stringContaining("fail_media_export_library_part"),
      [jobId, "00000000-0000-4000-8000-000000000084", objectKey],
    );
    expect(storage.remove).not.toHaveBeenCalled();
  });

  it("does not fail or queue a library part when retry confirms the checkpoint committed", async () => {
    const mediaId = "00000000-0000-4000-8000-000000000091";
    const bytes = Buffer.from("library photo");
    let checkpointCalls = 0;
    const query = vi.fn(async (statement: string) => {
      if (statement.includes("claim_media_export_job"))
        return {
          rows: [
            {
              job_id: "00000000-0000-4000-8000-000000000092",
              actor_id: "00000000-0000-4000-8000-000000000093",
              scope: "library",
              album_id: null,
              media_ids: [],
              lease_token: "00000000-0000-4000-8000-000000000094",
              item_count: 1,
              exported_count: 0,
              skipped_count: 0,
              library_cursor: 0,
              next_part: 1,
            },
          ],
        };
      if (statement.includes("list_media_export_snapshot_page"))
        return { rows: [{ ordinal: 1, media_id: mediaId }] };
      if (statement.includes("resolve_media_export_source"))
        return {
          rows: [
            {
              bucket: "media",
              object_key: mediaId,
              byte_size: bytes.length,
              sha256: createHash("sha256").update(bytes).digest("hex"),
              original_name: null,
              mime_type: "image/jpeg",
              title: "Library photo",
              memory_date: null,
              tags: [],
              source_variant_id: null,
            },
          ],
        };
      if (statement.includes("complete_media_export_library_part")) {
        checkpointCalls++;
        if (checkpointCalls === 1)
          throw new Error("checkpoint committed but response was lost");
        return { rows: [{ complete_media_export_library_part: true }] };
      }
      return { rows: [{ record_media_export_progress: true }] };
    });
    const storage = {
      openReadStream: vi.fn(async () => readableBytes(bytes)),
      writeStream: vi.fn(
        async (
          location: { bucket: string; object_key: string; byte_size: number },
          stream: ReadableStream<Uint8Array>,
        ) => {
          await collectStream(stream);
          return withDigest(location, Buffer.from("uploaded archive"));
        },
      ),
      remove: vi.fn(async () => undefined),
    };
    const worker = new MediaExportWorker(
      { query } as never,
      storage as never,
      1024 * 1024,
    );

    await expect(worker.processNext()).resolves.toBe("completed");
    expect(checkpointCalls).toBe(2);
    expect(query).not.toHaveBeenCalledWith(
      expect.stringContaining("fail_media_export_library_part"),
      expect.anything(),
    );
    expect(storage.remove).not.toHaveBeenCalled();
  });
});
