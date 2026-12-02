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
    const query = vi.fn().mockResolvedValueOnce({ rows: [row] }).mockResolvedValueOnce({ rows: [row] });
    const read = vi.fn(async () => Buffer.from("zip!"));
    const service = new MediaExportArtifactService({ query } as never, { read } as never);
    await expect(service.read(session, jobId)).resolves.toMatchObject({ bytes: Buffer.from("zip!") });
    expect(query).toHaveBeenCalledTimes(2);
    expect(query.mock.calls[0]?.[1]?.[0]).not.toBe(session);
    expect(read).toHaveBeenCalledWith({
      bucket: row.bucket,
      object_key: row.object_key,
      byte_size: 4,
      sha256: row.sha256,
    }, undefined);
  });

  it("discards bytes if access is revoked during Storage I/O", async () => {
    const query = vi.fn().mockResolvedValueOnce({ rows: [row] }).mockResolvedValueOnce({ rows: [] });
    const read = vi.fn(async () => Buffer.from("zip!"));
    const service = new MediaExportArtifactService({ query } as never, { read } as never);
    await expect(service.read(session, jobId)).resolves.toBeNull();
  });

  it("rejects malformed session tokens without querying or reading storage", async () => {
    const query = vi.fn();
    const read = vi.fn();
    const service = new MediaExportArtifactService({ query } as never, { read } as never);
    await expect(service.read("invalid", jobId)).resolves.toBeNull();
    expect(query).not.toHaveBeenCalled();
    expect(read).not.toHaveBeenCalled();
  });
});
