import { describe, expect, it, vi } from "vitest";
vi.mock("server-only", () => ({}));
import { mediaExportCancelHandler } from "./media-export-cancel-http.server";

const origin = "http://127.0.0.1:3100";
const actor = "10000000-0000-4000-8000-000000000001";
const session = "a".repeat(43);
const jobId = "40000000-0000-4000-8000-000000000001";
const cookie = `ourspace_session=${actor}:${session}`;

function fixture(cancelled = true, allowed = true) {
  const sessions = { actor: vi.fn(async () => actor) };
  const budgets = {
    consumeRequest: vi.fn(async () => ({ allowed, retry_after: 12 })),
  };
  const media = { cancelExportRequest: vi.fn(async () => cancelled) };
  const handler = mediaExportCancelHandler({
    origin,
    sessions,
    budgets,
    media,
  });
  return { handler, sessions, budgets, media };
}

function cancelRequest(
  id = jobId,
  headers: Record<string, string> = { Origin: origin, Cookie: cookie },
  method = "POST",
) {
  return new Request(`${origin}/api/media/export/${id}/cancel`, {
    method,
    headers,
  });
}

describe("M02 export cancellation HTTP boundary", () => {
  it("requires an authenticated same-origin actor before spending budget", async () => {
    const d = fixture();
    expect(
      (
        await d.handler(
          cancelRequest(jobId, { Origin: origin, Cookie: "" }),
          jobId,
        )
      ).status,
    ).toBe(401);
    expect(d.budgets.consumeRequest).not.toHaveBeenCalled();
    expect(
      (
        await d.handler(
          cancelRequest(jobId, {
            Origin: "https://foreign.invalid",
            Cookie: cookie,
          }),
          jobId,
        )
      ).status,
    ).toBe(403);
    expect(d.media.cancelExportRequest).not.toHaveBeenCalled();
    expect(
      (await d.handler(cancelRequest(jobId, { Cookie: cookie }), jobId)).status,
    ).toBe(403);
  });

  it("validates method and job id without exposing foreign job state", async () => {
    const d = fixture(false);
    expect(
      (
        await d.handler(
          cancelRequest(jobId, { Origin: origin, Cookie: cookie }, "GET"),
          jobId,
        )
      ).status,
    ).toBe(405);
    expect((await d.handler(cancelRequest("invalid"), "invalid")).status).toBe(
      404,
    );
    const response = await d.handler(cancelRequest(), jobId);
    expect(response.status).toBe(409);
    expect(await response.json()).toEqual({ error: "not_cancellable" });
  });

  it("returns confirmed cancellation and applies the bounded mutation budget", async () => {
    const d = fixture();
    const response = await d.handler(cancelRequest(), jobId);
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toContain("no-store");
    expect(await response.json()).toEqual({ jobId, status: "cancelled" });
    expect(d.budgets.consumeRequest).toHaveBeenCalledWith(
      session,
      "media_export_request",
    );
    expect(d.media.cancelExportRequest).toHaveBeenCalledWith(session, jobId);

    const limited = fixture(true, false);
    const limitedResponse = await limited.handler(cancelRequest(), jobId);
    expect(limitedResponse.status).toBe(429);
    expect(limitedResponse.headers.get("retry-after")).toBe("12");
    expect(limited.media.cancelExportRequest).not.toHaveBeenCalled();
  });
});
