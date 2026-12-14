import { describe, expect, it, vi } from "vitest";
vi.mock("server-only", () => ({}));
import { MediaVariantService } from "./variant.server";

const session = Buffer.alloc(32).toString("base64url");
const binding = {
  id: "30000000-0000-4000-8000-000000000001",
  media_id: "40000000-0000-4000-8000-000000000001",
  bucket: "media",
  object_key: "50000000-0000-4000-8000-000000000001",
  byte_size: "4",
  sha256: "a".repeat(64),
  mime_type: "image/png" as const,
  recipe: { version: 1 },
};

function serviceAfterRead(resolveAfterRead: () => typeof binding | undefined) {
  let resolves = 0;
  const db = {
    query: vi.fn(async () => {
      resolves += 1;
      if (resolves === 1) return { rows: [binding] };
      const current = resolveAfterRead();
      return { rows: current ? [current] : [] };
    }),
  };
  const storage = {
    read: vi.fn(async () => Buffer.from("bytes")),
  };
  return {
    service: new MediaVariantService(db as never, storage as never, {
      maxBytes: 1024,
      maxPixels: 1024,
      timeoutSeconds: 5,
    }),
    db,
    storage,
  };
}

describe("M02 variant authorized binary read", () => {
  it("discards bytes when a grant is revoked during the private storage read", async () => {
    let authorized = true;
    const d = serviceAfterRead(() => (authorized ? binding : undefined));
    d.storage.read.mockImplementationOnce(async () => {
      authorized = false;
      return Buffer.from("bytes");
    });
    await expect(d.service.read(session, binding.id)).resolves.toBeNull();
    expect(d.db.query).toHaveBeenCalledTimes(2);
    expect(d.storage.read).toHaveBeenCalledTimes(1);
  });

  it("discards bytes when the immutable ready binding changes during storage I/O", async () => {
    const changed = { ...binding, sha256: "b".repeat(64) };
    const d = serviceAfterRead(() => changed);
    await expect(d.service.read(session, binding.id)).resolves.toBeNull();
    expect(d.db.query).toHaveBeenCalledTimes(2);
  });
});
