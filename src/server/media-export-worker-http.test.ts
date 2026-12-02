import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
import { mediaExportWorkerHandler } from "./media-export-worker-http.server";

const token = Buffer.alloc(32, 7).toString("base64url");

describe("M02 media export worker invoker", () => {
  it("requires the configured service token and invokes one bounded job", async () => {
    const processNext = vi.fn(async () => "completed" as const);
    const handler = mediaExportWorkerHandler({ token, worker: { processNext } as never });
    const denied = await handler(new Request("https://ours.example/api/internal/media-export/worker", { method: "POST" }));
    expect(denied.status).toBe(401);
    const success = await handler(new Request("https://ours.example/api/internal/media-export/worker", {
      method: "POST",
      headers: { authorization: `Bearer ${token}` },
    }));
    expect(success.status).toBe(200);
    expect(await success.json()).toEqual({ result: "completed" });
    expect(processNext).toHaveBeenCalledOnce();
  });

  it("rejects browser credentials and request data", async () => {
    const processNext = vi.fn(async () => "idle" as const);
    const handler = mediaExportWorkerHandler({ token, worker: { processNext } as never });
    const response = await handler(new Request("https://ours.example/api/internal/media-export/worker", {
      method: "POST",
      headers: { authorization: `Bearer ${token}`, cookie: "session=present" },
    }));
    expect(response.status).toBe(400);
    expect(processNext).not.toHaveBeenCalled();
  });
});
