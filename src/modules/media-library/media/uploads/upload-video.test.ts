import { createHash, randomBytes } from "node:crypto";
import { expect, test, vi } from "vitest";
import type { createDatabase } from "@/server/shared/database.server";
import type { PrivateStorage } from "@/server/shared/private-storage.server";
import { MediaUploadService } from "./upload.server";

vi.mock("server-only", () => ({}));

function box(type: string, payload: Buffer) {
  const header = Buffer.alloc(8);
  header.writeUInt32BE(payload.length + 8);
  header.write(type, 4, "ascii");
  return Buffer.concat([header, payload]);
}
function validMp4() {
  const ftyp = box(
    "ftyp",
    Buffer.concat([Buffer.from("mp42"), Buffer.alloc(4), Buffer.from("mp42")]),
  );
  const hdlr = box(
    "hdlr",
    Buffer.concat([Buffer.alloc(8), Buffer.from("vide"), Buffer.alloc(4)]),
  );
  return Buffer.concat([
    ftyp,
    box("moov", box("trak", box("mdia", hdlr))),
    box("mdat", Buffer.from([1, 2, 3, 4])),
  ]);
}

test("uploads validated video bytes to private storage before finalizing media", async () => {
  const bytes = validMp4();
  const mediaId = "10000000-0000-4000-8000-000000000002";
  const status = {
    id: "10000000-0000-4000-8000-000000000001",
    mime_type: "video/mp4",
    byte_size: String(bytes.length),
    sha256: createHash("sha256").update(bytes).digest("hex"),
    media_id: null,
    reused: false,
    separate: true,
    cancelled_at: null,
    bucket: "private-media",
    object_key: "10000000-0000-4000-8000-000000000003",
  };
  const query = vi
    .fn()
    .mockResolvedValueOnce({ rows: [status] })
    .mockResolvedValueOnce({ rows: [{ id: mediaId }] });
  const write = vi.fn().mockResolvedValue(undefined);
  const service = new MediaUploadService(
    { query } as unknown as ReturnType<typeof createDatabase>,
    { write } as unknown as PrivateStorage,
    { maxBytes: 1_000, maxPixels: 100, timeoutSeconds: 5 },
  );

  await expect(
    service.upload(randomBytes(32).toString("base64url"), status.id, bytes),
  ).resolves.toEqual({ mediaId });
  expect(write).toHaveBeenCalledWith(
    expect.objectContaining({ byte_size: bytes.length, sha256: status.sha256 }),
    bytes,
    undefined,
  );
  expect(query).toHaveBeenLastCalledWith(
    expect.stringContaining("finalize_media_upload"),
    expect.arrayContaining(["video/mp4", bytes.length, status.sha256]),
  );
});

test("rejects mismatched video MIME and extension at upload intent time", async () => {
  const query = vi.fn();
  const service = new MediaUploadService(
    { query } as unknown as ReturnType<typeof createDatabase>,
    {} as PrivateStorage,
    { maxBytes: 1_000, maxPixels: 100, timeoutSeconds: 5 },
  );
  const intent = {
    commandId: "10000000-0000-4000-8000-000000000001",
    title: "Video",
    originalName: "clip.mov",
    mimeType: "video/mp4",
    byteSize: 10,
    sha256: "a".repeat(64),
  };
  await expect(
    service.begin(randomBytes(32).toString("base64url"), intent),
  ).rejects.toMatchObject({ kind: "invalid_input" });
  expect(query).not.toHaveBeenCalled();
});
