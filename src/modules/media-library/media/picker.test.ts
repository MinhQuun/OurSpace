import { describe, expect, it, vi } from "vitest";
import { createHash } from "node:crypto";

vi.mock("server-only", () => ({}));
import { MediaService } from "./service.server";

const session = Buffer.alloc(32, 7).toString("base64url");

describe("M02 access-safe media picker projection", () => {
  it("registers media with the migration's eight-argument function", async () => {
    const dbQuery = vi.fn(async () => ({
      rows: [{ id: "10000000-0000-4000-8000-000000000001" }],
    }));
    const service = new MediaService({ query: dbQuery } as never);
    const input = {
      commandId: "20000000-0000-4000-8000-000000000001",
      title: "A photo",
      mimeType: "image/jpeg",
      bucket: "media",
      objectKey: "30000000-0000-4000-8000-000000000001",
      byteSize: 3,
      sha256: "a".repeat(64),
    };

    await expect(service.register(session, input)).resolves.toEqual({
      id: "10000000-0000-4000-8000-000000000001",
    });
    expect(dbQuery).toHaveBeenCalledWith(
      "SELECT app_internal.register_media($1,$2,$3,$4,$5,$6,$7,$8) AS id",
      [
        createHash("sha256").update(session).digest("hex"),
        input.commandId,
        input.title,
        input.mimeType,
        input.bucket,
        input.objectKey,
        input.byteSize,
        input.sha256,
      ],
    );
  });

  it("returns only the filtered page and ready variant metadata", async () => {
    const dbQuery = vi.fn(async () => ({
      rows: [
        {
          media_id: "10000000-0000-4000-8000-000000000001",
          variant_id: "20000000-0000-4000-8000-000000000001",
          source_variant_id: null,
          mime_type: "image/jpeg",
          byte_size: "765",
          created_at: new Date("2026-12-01T12:00:00.000Z"),
          bucket: "must-not-be-returned",
          object_key: "must-not-be-returned",
          sha256: "must-not-be-returned",
        },
      ],
    }));
    const service = new MediaService({ query: dbQuery } as never);
    const page = {
      media: [
        {
          id: "10000000-0000-4000-8000-000000000001",
          title: "Shared image",
          mimeType: "image/png",
          createdAt: "2026-12-01T11:00:00.000Z",
          byteSize: 1200,
          timelineDate: null,
          timelineMissing: true,
        },
      ],
      nextCursor: "opaque-cursor",
    };
    vi.spyOn(service, "page").mockResolvedValue(page);

    await expect(
      service.picker(session, {
        after: "cursor",
        query: "shared",
        tag: "favorite",
        type: "photo",
        album: "30000000-0000-4000-8000-000000000001",
      }),
    ).resolves.toEqual({
      media: [
        {
          ...page.media[0],
          variants: [
            {
              id: "20000000-0000-4000-8000-000000000001",
              sourceVariantId: null,
              mimeType: "image/jpeg",
              byteSize: "765",
              createdAt: new Date("2026-12-01T12:00:00.000Z"),
            },
          ],
        },
      ],
      nextCursor: "opaque-cursor",
    });
    expect(service.page).toHaveBeenCalledWith(
      session,
      "cursor",
      false,
      "shared",
      "favorite",
      "photo",
      undefined,
      undefined,
      undefined,
      undefined,
      undefined,
      undefined,
      "30000000-0000-4000-8000-000000000001",
      undefined,
      undefined,
      "uploaded",
    );
    expect(dbQuery).toHaveBeenCalledWith(
      "SELECT * FROM app_internal.list_media_picker_variants($1,$2::uuid[])",
      [
        createHash("sha256").update(session).digest("hex"),
        ["10000000-0000-4000-8000-000000000001"],
      ],
    );
    expect(JSON.stringify(await service.picker(session, {}))).not.toMatch(
      /bucket|object_key|sha256|recipe|consumer/i,
    );
  });

  it("skips the variant lookup when the ACL-filtered page is empty", async () => {
    const dbQuery = vi.fn(async () => ({ rows: [] }));
    const service = new MediaService({ query: dbQuery } as never);
    vi.spyOn(service, "page").mockResolvedValue({ media: [], nextCursor: null });

    await expect(service.picker(session, {})).resolves.toEqual({
      media: [],
      nextCursor: null,
    });
    expect(dbQuery).not.toHaveBeenCalled();
  });
});
