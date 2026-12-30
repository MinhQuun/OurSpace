import { beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
import { MediaExportArtifactService } from "./export-artifact.server";

const session = Buffer.alloc(32, 2).toString("base64url");
const jobId = "00000000-0000-4000-8000-000000000011";
const row = {
  bucket: "media-exports",
  object_key: "00000000-0000-4000-8000-000000000012",
  byte_size: "4",
  sha256: "a".repeat(64),
  expires_at: new Date(Date.now() + 60_000),
};

describe("MediaExportArtifactService", () => {
  beforeEach(() => vi.clearAllMocks());

  it("rechecks actor ACL and immutable artifact metadata after the private read", async () => {
    const query = vi
      .fn()
      .mockResolvedValueOnce({ rows: [row] })
      .mockResolvedValueOnce({ rows: [row] });
    query.mockResolvedValueOnce({ rows: [row] });
    const verify = vi.fn(async () => undefined);
    const openReadStream = vi.fn(
      async () =>
        new ReadableStream<Uint8Array>({
          start(controller) {
            controller.enqueue(Buffer.from("zip!"));
            controller.close();
          },
        }),
    );
    const service = new MediaExportArtifactService(
      { query } as never,
      { verify, openReadStream } as never,
    );
    const artifact = await service.read(session, jobId);
    expect(artifact).toMatchObject({ byteSize: 4 });
    const reader = artifact!.stream.getReader();
    const first = await reader.read();
    expect(Buffer.from(first.value!).toString()).toBe("zip!");
    await reader.cancel();
    expect(query).toHaveBeenCalledTimes(3);
    expect(query.mock.calls[0]?.[1]?.[0]).not.toBe(session);
    expect(verify).toHaveBeenCalledWith(
      {
        bucket: row.bucket,
        object_key: row.object_key,
        byte_size: 4,
        sha256: row.sha256,
      },
      undefined,
    );
  });

  it("discards bytes if access is revoked during Storage I/O", async () => {
    const query = vi
      .fn()
      .mockResolvedValueOnce({ rows: [row] })
      .mockResolvedValueOnce({ rows: [] });
    const verify = vi.fn(async () => undefined);
    const openReadStream = vi.fn(async () => new ReadableStream<Uint8Array>());
    const service = new MediaExportArtifactService(
      { query } as never,
      { verify, openReadStream } as never,
    );
    await expect(service.read(session, jobId)).resolves.toBeNull();
    expect(openReadStream).not.toHaveBeenCalled();
  });

  it.each(["revoked", "expired", "changed", "database"])(
    "cancels an opened stream on a final %s check",
    async (reason) => {
      const cancel = vi.fn();
      let opened = false;
      const service = new MediaExportArtifactService(
        {
          query: async () => {
            if (!opened) return { rows: [row] };
            if (reason === "database") throw new Error("offline");
            if (reason === "revoked") return { rows: [] };
            return {
              rows: [reason === "expired"
                ? { ...row, expires_at: new Date(0) }
                : { ...row, object_key: "other" }],
            };
          },
        } as never,
        {
          verify: async () => undefined,
          openReadStream: async () => {
            opened = true;
            return new ReadableStream({ cancel });
          },
        } as never,
      );
      const result = service.read(session, jobId);
      if (reason === "database") await expect(result).rejects.toThrow("offline");
      else await expect(result).resolves.toBeNull();
      expect(cancel).toHaveBeenCalledOnce();
    },
  );

  it("rejects malformed session tokens without querying or reading storage", async () => {
    const query = vi.fn();
    const read = vi.fn();
    const service = new MediaExportArtifactService(
      { query } as never,
      { read } as never,
    );
    await expect(service.read("invalid", jobId)).resolves.toBeNull();
    expect(query).not.toHaveBeenCalled();
    expect(read).not.toHaveBeenCalled();
  });
});
