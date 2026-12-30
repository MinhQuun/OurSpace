import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
import { MediaService } from "../service.server";

const session = Buffer.alloc(32, 8).toString("base64url");
const albumId = "30000000-0000-4000-8000-000000000001";

describe("M02 album metadata export", () => {
  it("walks every authorized page and emits only the safe media projection", async () => {
    const service = new MediaService({ query: vi.fn() } as never);
    const page = vi
      .spyOn(service, "page")
      .mockResolvedValueOnce({
        media: [
          {
            id: "10000000-0000-4000-8000-000000000001",
            title: "First image",
            mimeType: "image/jpeg",
            createdAt: "2026-12-01T12:00:00.000Z",
            byteSize: 768,
            timelineDate: "2026-12-01",
            timelineMissing: false,
            sha256: "private hash",
            objectKey: "private object key",
          },
        ],
        nextCursor: "second-page-cursor",
      } as never)
      .mockResolvedValueOnce({
        media: [
          {
            id: "10000000-0000-4000-8000-000000000002",
            title: "Second video",
            mimeType: "video/mp4",
            createdAt: "2026-12-02T12:00:00.000Z",
            byteSize: 2048,
            accessRole: "viewer",
            canDownload: false,
            capturedAt: null,
            timelineDate: null,
            timelineMissing: true,
          },
        ],
        nextCursor: null,
      });

    await expect(service.albumMetadata(session, albumId)).resolves.toEqual([
      {
        id: "10000000-0000-4000-8000-000000000001",
        title: "First image",
        mimeType: "image/jpeg",
        createdAt: "2026-12-01T12:00:00.000Z",
        byteSize: 768,
      },
      {
        id: "10000000-0000-4000-8000-000000000002",
        title: "Second video",
        mimeType: "video/mp4",
        createdAt: "2026-12-02T12:00:00.000Z",
        byteSize: 2048,
      },
    ]);
    expect(page).toHaveBeenCalledTimes(2);
    expect(page.mock.calls[0]).toEqual([
      session,
      undefined,
      false,
      undefined,
      undefined,
      undefined,
      undefined,
      undefined,
      undefined,
      undefined,
      undefined,
      undefined,
      albumId,
      undefined,
      undefined,
      "uploaded",
    ]);
    expect(page.mock.calls[1][1]).toBe("second-page-cursor");
  });

  it("rejects malformed albums and repeated pagination cursors", async () => {
    const service = new MediaService({ query: vi.fn() } as never);
    const page = vi.spyOn(service, "page").mockResolvedValue({
      media: [],
      nextCursor: "repeat-me",
    });

    await expect(
      service.albumMetadata(session, "invalid"),
    ).rejects.toMatchObject({
      kind: "invalid_input",
    });
    await expect(service.albumMetadata(session, albumId)).rejects.toMatchObject(
      {
        kind: "unavailable",
      },
    );
    expect(page).toHaveBeenCalledTimes(2);
  });
});
