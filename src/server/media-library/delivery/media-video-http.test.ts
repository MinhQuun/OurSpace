import { describe, expect, it, vi } from "vitest";
import { UnsupportedVideoPlaybackError } from "@/modules/media-library/media/videos/validate-video";
import { mediaVideoHandler } from "./media-preview-http.server";

vi.mock("server-only", () => ({}));

const origin = "https://ourspace.example";
const id = "10000000-0000-4000-8000-000000000001";
const secret = "a".repeat(42) + "Q";
const cookie = `ourspace_session=${id}:${secret}`;

function fixture() {
  const actor = vi.fn(async () => id);
  const consumeRequest = vi.fn(async () => ({ allowed: true, retry_after: 0 }));
  const read = vi.fn<
    (
      session: string,
      mediaId: string,
      signal?: AbortSignal,
    ) => Promise<{ bytes: Buffer; mimeType: "video/webm" } | null>
  >(async () => ({
    bytes: Buffer.from("synthetic video bytes"),
    mimeType: "video/webm",
  }));
  const handler = mediaVideoHandler({
    origin,
    sessions: { actor },
    budgets: { consumeRequest },
    videos: { read },
  });
  return { actor, consumeRequest, read, handler };
}

function request(headers: HeadersInit = { Cookie: cookie }) {
  return new Request(`${origin}/api/media/video/${id}`, { headers });
}

describe("private media video HTTP", () => {
  it("serves authorized, integrity-checked video bytes without Storage details", async () => {
    const f = fixture();
    const response = await f.handler(request(), id);
    expect(response.status).toBe(200);
    expect(response.headers.get("Content-Type")).toBe("video/webm");
    expect(response.headers.get("Content-Disposition")).toBe(
      'inline; filename="playback.webm"',
    );
    expect(response.headers.get("Cache-Control")).toBe("no-store");
    expect(response.headers.get("Cross-Origin-Resource-Policy")).toBe(
      "same-origin",
    );
    expect(response.headers.get("Accept-Ranges")).toBe("none");
    expect(await response.text()).toBe("synthetic video bytes");
    expect(f.consumeRequest).toHaveBeenCalledWith(secret, "media_preview");
    expect(f.read).toHaveBeenCalledWith(secret, id, expect.any(AbortSignal));
    expect(JSON.stringify([...response.headers])).not.toMatch(
      /bucket|object_key|supabase|token/i,
    );
  });

  it("denies missing sessions and inaccessible media without video reads", async () => {
    const f = fixture();
    expect((await f.handler(request({}), id)).status).toBe(401);
    f.read.mockResolvedValueOnce(null);
    const missing = await f.handler(request(), id);
    expect(missing.status).toBe(404);
    expect(await missing.json()).toEqual({ error: "not_found" });
    f.read.mockRejectedValueOnce(new UnsupportedVideoPlaybackError());
    const unsupported = await f.handler(request(), id);
    expect(unsupported.status).toBe(415);
    expect(await unsupported.json()).toEqual({ error: "playback_unsupported" });
    expect(f.read).toHaveBeenCalledTimes(2);
  });

  it("rejects cross-origin, malformed, and range requests", async () => {
    const f = fixture();
    expect(
      (
        await f.handler(
          request({ Cookie: cookie, Origin: "https://else.example" }),
          id,
        )
      ).status,
    ).toBe(403);
    expect((await f.handler(request(), "bad")).status).toBe(400);
    expect(
      (await f.handler(request({ Cookie: cookie, Range: "bytes=0-10" }), id))
        .status,
    ).toBe(416);
    expect(f.read).not.toHaveBeenCalled();
  });
});
