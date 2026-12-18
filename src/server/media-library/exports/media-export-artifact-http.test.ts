import { beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
import { mediaExportArtifactHandler } from "./media-export-artifact-http.server";

const session = "a".repeat(43);
const jobId = "00000000-0000-4000-8000-000000000001";
const cookie = `ourspace_session=00000000-0000-4000-8000-000000000002:${session}`;

describe("M02 export artifact delivery boundary", () => {
  beforeEach(() => vi.clearAllMocks());

  it("streams only a current, authenticated artifact with private headers", async () => {
    const actor = vi.fn(async () => "account");
    const consumeRequest = vi.fn(async () => ({
      allowed: true,
      retry_after: 0,
    }));
    const read = vi.fn(async () => ({
      stream: new ReadableStream<Uint8Array>({
        start(controller) {
          controller.enqueue(Buffer.from("zip bytes"));
          controller.close();
        },
      }),
      byteSize: 8,
      expiresAt: new Date(Date.now() + 60_000),
    }));
    const handler = mediaExportArtifactHandler({
      origin: "https://ours.example",
      sessions: { actor } as never,
      budgets: { consumeRequest } as never,
      artifacts: { read } as never,
    });
    const response = await handler(
      new Request(`https://ours.example/api/media/export/${jobId}`, {
        headers: { cookie, "sec-fetch-site": "same-origin" },
      }),
      jobId,
    );

    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toContain("no-store");
    expect(response.headers.get("content-type")).toBe("application/zip");
    expect(response.headers.get("content-disposition")).toContain(jobId);
    expect(Buffer.from(await response.arrayBuffer()).toString()).toBe(
      "zip bytes",
    );
    expect(read).toHaveBeenCalledWith(session, jobId, 0, expect.anything());
  });

  it("hides revoked artifacts and rejects cross-site or unauthenticated requests", async () => {
    const actor = vi.fn(async () => "account");
    const consumeRequest = vi.fn(async () => ({
      allowed: true,
      retry_after: 0,
    }));
    const read = vi.fn(async () => null);
    const handler = mediaExportArtifactHandler({
      origin: "https://ours.example",
      sessions: { actor } as never,
      budgets: { consumeRequest } as never,
      artifacts: { read } as never,
    });
    const revoked = await handler(
      new Request(`https://ours.example/api/media/export/${jobId}`, {
        headers: { cookie, "sec-fetch-site": "same-origin" },
      }),
      jobId,
    );
    expect(revoked.status).toBe(404);
    const crossSite = await handler(
      new Request(`https://ours.example/api/media/export/${jobId}`, {
        headers: { cookie, "sec-fetch-site": "cross-site" },
      }),
      jobId,
    );
    expect(crossSite.status).toBe(403);
    const unauthenticated = await handler(
      new Request(`https://ours.example/api/media/export/${jobId}`),
      jobId,
    );
    expect(unauthenticated.status).toBe(401);
    expect(read).toHaveBeenCalledOnce();
  });

  it("accepts only one positive library part selector", async () => {
    const actor = vi.fn(async () => "account");
    const consumeRequest = vi.fn(async () => ({
      allowed: true,
      retry_after: 0,
    }));
    const read = vi.fn(async () => ({
      stream: new ReadableStream<Uint8Array>({
        start(controller) {
          controller.close();
        },
      }),
      byteSize: 0,
      expiresAt: new Date(Date.now() + 60_000),
    }));
    const handler = mediaExportArtifactHandler({
      origin: "https://ours.example",
      sessions: { actor } as never,
      budgets: { consumeRequest } as never,
      artifacts: { read } as never,
    });
    const response = await handler(
      new Request(`https://ours.example/api/media/export/${jobId}?part=2`, {
        headers: { cookie, "sec-fetch-site": "same-origin" },
      }),
      jobId,
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("content-disposition")).toContain(
      "-part-2.zip",
    );
    expect(read).toHaveBeenCalledWith(session, jobId, 2, expect.anything());

    const malformed = await handler(
      new Request(
        `https://ours.example/api/media/export/${jobId}?part=2&part=3`,
        {
          headers: { cookie, "sec-fetch-site": "same-origin" },
        },
      ),
      jobId,
    );
    expect(malformed.status).toBe(404);
    expect(read).toHaveBeenCalledOnce();
  });
});
