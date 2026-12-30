import { createHash } from "node:crypto";
import { describe, expect, it, vi } from "vitest";
import { UnsupportedVideoPlaybackError } from "../videos/validate-video";
import { MediaVideoService } from "./video.server";

vi.mock("server-only", () => ({}));

const session = "a".repeat(42) + "Q";
const mediaId = "10000000-0000-4000-8000-000000000001";
const video = Buffer.from([0, 0, 0, 16, ...Buffer.from("mdat12345678")]);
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
  const read = vi.fn(async () => video);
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
      bytes: video,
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

  it("keeps GPS user data out of playback without altering the original", async () => {
    const f = fixture();
    const original = Buffer.concat([video, Buffer.from([0, 0, 0, 16]), Buffer.from("udtaGPS-data")]);
    f.read.mockResolvedValue(original);
    const preview = await f.service.read(session, mediaId);
    expect(preview?.bytes.subarray(0, 16)).toEqual(video);
    expect(preview?.bytes.length).toBe(original.length);
    expect(preview?.bytes.includes("GPS-data")).toBe(false);
    expect(original.includes("GPS-data")).toBe(true);
  });

  it("strips meco metadata containers while preserving length and mdat", async () => {
    const f = fixture();
    const original = Buffer.concat([video, Buffer.from([0, 0, 0, 16]), Buffer.from("mecoGPS-meta")]);
    f.read.mockResolvedValue(original);
    const preview = await f.service.read(session, mediaId);
    expect(preview?.bytes.subarray(0, 16)).toEqual(video);
    expect(preview?.bytes.length).toBe(original.length);
    expect(preview?.bytes.toString("ascii", 20, 24)).toBe("free");
    expect(preview?.bytes.includes("GPS-meta")).toBe(false);
    expect(original.includes("GPS-meta")).toBe(true);
  });

  it("throws UnsupportedVideoPlaybackError for auxiliary MP4 tracks only after both ACL checks succeed", async () => {
    const hdlr = Buffer.concat([
      Buffer.from([0, 0, 0, 20]),
      Buffer.from("hdlr"),
      Buffer.alloc(8),
      Buffer.from("tmcd"),
    ]);
    const mdia = Buffer.concat([Buffer.from([0, 0, 0, 8 + hdlr.length]), Buffer.from("mdia"), hdlr]);
    const trak = Buffer.concat([Buffer.from([0, 0, 0, 8 + mdia.length]), Buffer.from("trak"), mdia]);
    const moov = Buffer.concat([Buffer.from([0, 0, 0, 8 + trak.length]), Buffer.from("moov"), trak]);
    const allowed = fixture();
    allowed.read.mockResolvedValue(moov);
    await expect(allowed.service.read(session, mediaId)).rejects.toBeInstanceOf(
      UnsupportedVideoPlaybackError,
    );
    expect(allowed.query).toHaveBeenCalledTimes(2);

    const revoked = fixture([source]);
    revoked.read.mockResolvedValue(moov);
    expect(await revoked.service.read(session, mediaId)).toBeNull();
    expect(revoked.query).toHaveBeenCalledTimes(2);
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
