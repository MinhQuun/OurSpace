import { describe, expect, it, vi } from "vitest";
vi.mock("server-only", () => ({}));
import { mediaVariantHandler } from "./media-variant-http.server";

const origin = "http://127.0.0.1:3100";
const session = "a".repeat(43);
const cookie = `ourspace_session=10000000-0000-4000-8000-000000000001:${session}`;
const payload = { commandId: "20000000-0000-4000-8000-000000000001" };

function fixture(allowed = true) {
  const sessions = { actor: vi.fn(async () => "10000000-0000-4000-8000-000000000001") };
  const budgets = { consumeRequest: vi.fn(async () => ({ allowed, retry_after: 17 })) };
  const variants = {
    save: vi.fn(async () => ({ variantId: "30000000-0000-4000-8000-000000000001", mimeType: "image/png" as const, width: 12, height: 10 })),
  };
  return { handler: mediaVariantHandler({ origin, maxBodyBytes: 16_384, sessions, budgets, variants }), sessions, budgets, variants };
}

describe("M02 variant HTTP boundary", () => {
  it("requires a same-origin authenticated POST before consuming budget", async () => {
    const d = fixture();
    const request = new Request(`${origin}/api/media/variants`, { method: "POST", headers: { Origin: origin, "Content-Type": "application/json" }, body: JSON.stringify(payload) });
    const response = await d.handler(request);
    expect(response.status).toBe(401);
    expect(d.budgets.consumeRequest).not.toHaveBeenCalled();
    const cross = await d.handler(new Request(`${origin}/api/media/variants`, { method: "POST", headers: { Origin: "https://foreign.invalid", Cookie: cookie, "Content-Type": "application/json" }, body: JSON.stringify(payload) }));
    expect(cross.status).toBe(403);
    expect(d.variants.save).not.toHaveBeenCalled();
  });

  it("bounds JSON input, rate-limits, and returns no storage coordinates", async () => {
    const limited = fixture(false);
    const limitedResponse = await limited.handler(new Request(`${origin}/api/media/variants`, { method: "POST", headers: { Origin: origin, Cookie: cookie, "Content-Type": "application/json" }, body: JSON.stringify(payload) }));
    expect(limitedResponse.status).toBe(429);
    expect(limitedResponse.headers.get("retry-after")).toBe("17");
    expect(limited.variants.save).not.toHaveBeenCalled();

    const d = fixture();
    const large = JSON.stringify({ pad: "x".repeat(17_000) });
    const tooLarge = await d.handler(new Request(`${origin}/api/media/variants`, { method: "POST", headers: { Origin: origin, Cookie: cookie, "Content-Type": "application/json" }, body: large }));
    expect(tooLarge.status).toBe(413);
    const response = await d.handler(new Request(`${origin}/api/media/variants`, { method: "POST", headers: { Origin: origin, Cookie: cookie, "Content-Type": "application/json" }, body: JSON.stringify(payload) }));
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toBe("no-store");
    const result = await response.json();
    expect(Object.keys(result).sort()).toEqual(["height", "mimeType", "variantId", "width"]);
    expect(d.variants.save).toHaveBeenCalledWith(session, payload, expect.any(AbortSignal));
  });
});
