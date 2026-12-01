import { randomBytes } from "node:crypto";
import { expect, test, vi } from "vitest";
import type { createDatabase } from "../../../server/database.server";
import type { PrivateStorage } from "../../../server/private-storage.server";
import { MediaUploadService } from "./upload.server";

vi.mock("server-only", () => ({}));

const limits = { maxBytes: 1_000, maxPixels: 100, timeoutSeconds: 5 };
const session = randomBytes(32).toString("base64url");
const intent = {
  commandId: "10000000-0000-4000-8000-000000000001",
  title: "Renamed title",
  originalName: "camera export.png",
  mimeType: "image/png",
  byteSize: 3,
  sha256: "a".repeat(64),
};

function service(query = vi.fn().mockResolvedValue({ rows: [{ id: "upload-id" }] })) {
  return {
    instance: new MediaUploadService(
      { query } as unknown as ReturnType<typeof createDatabase>,
      { write: vi.fn() } as unknown as PrivateStorage,
      limits,
    ),
    query,
  };
}

test("upload intent sends originalName separately from title", async () => {
  const { instance, query } = service();
  await expect(instance.begin(session, intent)).resolves.toEqual({
    uploadId: "upload-id",
  });
  expect(query).toHaveBeenCalledWith(
    expect.stringContaining("begin_media_upload_with_name"),
    [
      expect.any(String),
      intent.commandId,
      intent.title,
      intent.originalName,
      intent.mimeType,
      intent.byteSize,
      intent.sha256,
    ],
  );
});

test.each(["../private.png", "folder\\private.png", "line\nbreak.png", " ", "x".repeat(256)])(
  "rejects unsafe or overlong original filename %s",
  async (originalName) => {
    const { instance, query } = service();
    await expect(
      instance.begin(session, { ...intent, originalName }),
    ).rejects.toThrow();
    expect(query).not.toHaveBeenCalled();
  },
);
