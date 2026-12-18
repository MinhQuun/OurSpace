import { afterEach, describe, expect, it, vi } from "vitest";
import { createHash } from "node:crypto";

vi.mock("server-only", () => ({}));
import {
  PrivateStorage,
  StorageObjectUnavailableError,
} from "./private-storage.server";

describe("PrivateStorage integrity classification", () => {
  afterEach(() => vi.unstubAllGlobals());

  it("classifies a streamed overlength object as an item integrity failure", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(
        async () =>
          new Response(
            new ReadableStream({
              start(controller) {
                controller.enqueue(new Uint8Array([1, 2, 3, 4]));
                controller.close();
              },
            }),
            { status: 200 },
          ),
      ),
    );
    const storage = new PrivateStorage(
      "http://127.0.0.1:55435",
      async () => "test-token",
      1024,
    );
    await expect(
      storage.read({
        bucket: "media",
        object_key: "00000000-0000-4000-8000-000000000001",
        byte_size: 3,
        sha256: "a".repeat(64),
      }),
    ).rejects.toBeInstanceOf(StorageObjectUnavailableError);
  });

  it("uploads, verifies, and opens large objects with bounded stream chunks", async () => {
    const source = Buffer.alloc(220_000, 0x5a);
    let uploaded = Buffer.alloc(0);
    let maxUploadChunk = 0;
    let reads = 0;
    vi.stubGlobal(
      "fetch",
      vi.fn(async (_url: string | URL | Request, init?: RequestInit) => {
        if (init?.method === "POST") {
          expect(new Headers(init.headers).get("content-length")).toBe(
            String(source.byteLength),
          );
          const reader = (init.body as ReadableStream<Uint8Array>).getReader();
          const chunks: Uint8Array[] = [];
          for (;;) {
            const part = await reader.read();
            if (part.done) break;
            maxUploadChunk = Math.max(maxUploadChunk, part.value.byteLength);
            chunks.push(part.value);
          }
          uploaded = Buffer.concat(chunks.map((chunk) => Buffer.from(chunk)));
          return new Response(null, { status: 201 });
        }
        reads++;
        return new Response(uploaded, {
          status: 200,
          headers: { "content-length": String(uploaded.byteLength) },
        });
      }),
    );
    const storage = new PrivateStorage(
      "http://127.0.0.1:55435",
      async () => "test-token",
      300_000,
    );
    const location = await storage.writeStream(
      {
        bucket: "media-exports",
        object_key: "00000000-0000-4000-8000-000000000002",
        byte_size: source.byteLength,
      },
      new ReadableStream<Uint8Array>({
        start(controller) {
          controller.enqueue(source);
          controller.close();
        },
      }),
    );

    expect(uploaded).toEqual(source);
    expect(location.sha256).toBe(
      createHash("sha256").update(source).digest("hex"),
    );
    expect(maxUploadChunk).toBeLessThanOrEqual(64 * 1024);
    expect(reads).toBe(1); // Integrity verification hashes and discards the read-back stream.

    const stream = await storage.openReadStream(location);
    const reader = stream.getReader();
    const downloaded: Uint8Array[] = [];
    let maxDownloadChunk = 0;
    for (;;) {
      const part = await reader.read();
      if (part.done) break;
      maxDownloadChunk = Math.max(maxDownloadChunk, part.value.byteLength);
      downloaded.push(part.value);
    }
    expect(
      Buffer.concat(downloaded.map((chunk) => Buffer.from(chunk))),
    ).toEqual(source);
    expect(maxDownloadChunk).toBeLessThanOrEqual(64 * 1024);
    expect(reads).toBe(2);
  });
});
