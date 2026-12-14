import { describe, expect, it, vi } from "vitest";
import { createHash } from "node:crypto";

vi.mock("server-only", () => ({}));
import { MediaService } from "./service.server";

const session = Buffer.alloc(32).toString("base64url");

describe("M02 owner-scoped storage dashboard", () => {
  it("maps exact database counters without converting byte strings to floats", async () => {
    const query = vi.fn(async () => ({
      rows: [
        {
          photo_count: "2",
          video_count: "1",
          logical_asset_count: "3",
          trash_asset_count: "1",
          original_bytes: "9007199254740993",
          preview_variant_bytes: "51",
          trash_bytes: "25",
          total_bytes: "9007199254741044",
          recent_uploads: [
            {
              id: "10000000-0000-4000-8000-000000000001",
              title: "Owner media",
              mimeType: "image/jpeg",
              createdAt: "2026-12-01T12:00:00.000Z",
            },
          ],
        },
      ],
    }));
    const service = new MediaService({ query } as never);

    await expect(service.storageDashboard(session)).resolves.toEqual({
      scope: "owned",
      counts: {
        photos: "2",
        videos: "1",
        logicalAssets: "3",
        trashAssets: "1",
      },
      storage: {
        originalBytes: "9007199254740993",
        previewVariantBytes: "51",
        trashBytes: "25",
        totalBytes: "9007199254741044",
      },
      recentUploads: [
        {
          id: "10000000-0000-4000-8000-000000000001",
          title: "Owner media",
          mimeType: "image/jpeg",
          createdAt: "2026-12-01T12:00:00.000Z",
        },
      ],
    });
    expect(query).toHaveBeenCalledWith(
      "SELECT * FROM app_internal.media_storage_dashboard($1)",
      [createHash("sha256").update(session).digest("hex")],
    );
  });

  it("rejects a missing dashboard row and malformed session before querying", async () => {
    const query = vi.fn(async () => ({ rows: [] }));
    const service = new MediaService({ query } as never);

    await expect(service.storageDashboard(session)).rejects.toMatchObject({
      kind: "denied",
    });
    await expect(service.storageDashboard("bad-session")).rejects.toMatchObject(
      {
        kind: "denied",
      },
    );
    expect(query).toHaveBeenCalledTimes(1);
  });
});
