import { afterEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
import { PrivateStorage, StorageObjectUnavailableError } from "./private-storage.server";

describe("PrivateStorage integrity classification", () => {
  afterEach(() => vi.unstubAllGlobals());

  it("classifies a streamed overlength object as an item integrity failure", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response(
      new ReadableStream({
        start(controller) {
          controller.enqueue(new Uint8Array([1, 2, 3, 4]));
          controller.close();
        },
      }),
      { status: 200 },
    )));
    const storage = new PrivateStorage("http://127.0.0.1:55435", async () => "test-token", 1024);
    await expect(storage.read({
      bucket: "media",
      object_key: "00000000-0000-4000-8000-000000000001",
      byte_size: 3,
      sha256: "a".repeat(64),
    })).rejects.toBeInstanceOf(StorageObjectUnavailableError);
  });
});
