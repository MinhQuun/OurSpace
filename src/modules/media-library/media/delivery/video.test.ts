import { createHash } from "node:crypto";
import { describe, expect, it, vi } from "vitest";
import { MediaVideoService } from "./video.server";

vi.mock("server-only", () => ({}));

const session = "a".repeat(42) + "Q";
const mediaId = "10000000-0000-4000-8000-000000000001";
const source = {
  media_id: mediaId,
  mime_type: "video/mp4",
  bucket: "private-media",
  object_key: mediaId,
  byte_size: "16",
  sha256: "b".repeat(64),
};

function fixture(sources = [source, source]) {
  const query = vi.fn(async () => {
    const next = sources.shift();
    return { rows: next ? [next] : [] };
  });
  const read = vi.fn(async () => Buffer.from("verified video"));
  const service = new MediaVideoService(
    { query } as never,
    { read } as never,
    1024,
  );
  return { query, read, service };
}

describe("private media video service", () => {
  it("resolves View access before and after reading exact private bytes", async () => {
    const f = fixture();
    const result = await f.service.read(session, mediaId);
    expect(result).toEqual({
      bytes: Buffer.from("verified video"),
      mimeType: "video/mp4",
    });
    const sessionHash = createHash("sha256").update(session).digest("hex");
    expect(f.query).toHaveBeenNthCalledWith(
      1,
      "SELECT * FROM app_internal.read_media_video_source($1,$2)",
      [sessionHash, mediaId],
    );
    expect(f.query).toHaveBeenCalledTimes(2);
    expect(f.read).toHaveBeenCalledWith(
      { ...source, byte_size: 16 },
      undefined,
    );
  });

  it("returns no bytes when access disappears during the storage read", async () => {
    const f = fixture([source]);
    expect(await f.service.read(session, mediaId)).toBeNull();
    expect(f.read).toHaveBeenCalledTimes(1);
  });

  it("does not read unsupported formats or inaccessible sources", async () => {
    const unsupported = { ...source, mime_type: "video/quicktime" };
    const unsupportedFixture = fixture([unsupported]);
    expect(await unsupportedFixture.service.read(session, mediaId)).toBeNull();
    expect(unsupportedFixture.read).not.toHaveBeenCalled();

    const missingFixture = fixture([]);
    expect(await missingFixture.service.read(session, mediaId)).toBeNull();
    expect(missingFixture.read).not.toHaveBeenCalled();
  });
});
