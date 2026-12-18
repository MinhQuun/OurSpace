import { describe, expect, it, vi } from "vitest";
vi.mock("server-only", () => ({}));
import { mediaVariantHandler } from "./media-variant-http.server";

const origin = "http://127.0.0.1:3100";
const session = "a".repeat(43);
const cookie = `ourspace_session=10000000-0000-4000-8000-000000000001:${session}`;
const payload = { commandId: "20000000-0000-4000-8000-000000000001" };

function fixture(allowed = true) {
  const sessions = {
    actor: vi.fn(async () => "10000000-0000-4000-8000-000000000001"),
  };
  const budgets = {
    consumeRequest: vi.fn(async () => ({ allowed, retry_after: 17 })),
  };
  const variants = {
    save: vi.fn(async () => ({
      variantId: "30000000-0000-4000-8000-000000000001",
      mimeType: "image/png" as const,
      width: 12,
      height: 10,
    })),
    list: vi.fn(async () => [
      {
        id: "30000000-0000-4000-8000-000000000001",
        sourceVariantId: null,
        recipe: {},
        mimeType: "image/png" as const,
        byteSize: 42,
        createdAt: new Date(0),
      },
    ]),
    read: vi.fn(
      async (): Promise<{ bytes: Buffer; mimeType: "image/png" } | null> => ({
        bytes: Buffer.from("private image"),
        mimeType: "image/png",
      }),
    ),
    sourceDimensions: vi.fn(async () => ({ width: 12, height: 10 })),
  };
  return {
    handler: mediaVariantHandler({
      origin,
      maxBodyBytes: 16_384,
      sessions,
      budgets,
      variants,
    }),
    sessions,
    budgets,
    variants,
  };
}

describe("M02 variant HTTP boundary", () => {
  it("requires a same-origin authenticated POST before consuming budget", async () => {
    const d = fixture();
    const request = new Request(`${origin}/api/media/variants`, {
      method: "POST",
      headers: { Origin: origin, "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    const response = await d.handler(request);
    expect(response.status).toBe(401);
    expect(d.budgets.consumeRequest).not.toHaveBeenCalled();
    const cross = await d.handler(
      new Request(`${origin}/api/media/variants`, {
        method: "POST",
        headers: {
          Origin: "https://foreign.invalid",
          Cookie: cookie,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(payload),
      }),
    );
    expect(cross.status).toBe(403);
    expect(d.variants.save).not.toHaveBeenCalled();
  });

  it("bounds JSON input, rate-limits, and returns no storage coordinates", async () => {
    const limited = fixture(false);
    const limitedResponse = await limited.handler(
      new Request(`${origin}/api/media/variants`, {
        method: "POST",
        headers: {
          Origin: origin,
          Cookie: cookie,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(payload),
      }),
    );
    expect(limitedResponse.status).toBe(429);
    expect(limitedResponse.headers.get("retry-after")).toBe("17");
    expect(limited.variants.save).not.toHaveBeenCalled();

    const d = fixture();
    const large = JSON.stringify({ pad: "x".repeat(17_000) });
    const tooLarge = await d.handler(
      new Request(`${origin}/api/media/variants`, {
        method: "POST",
        headers: {
          Origin: origin,
          Cookie: cookie,
          "Content-Type": "application/json",
        },
        body: large,
      }),
    );
    expect(tooLarge.status).toBe(413);
    const response = await d.handler(
      new Request(`${origin}/api/media/variants`, {
        method: "POST",
        headers: {
          Origin: origin,
          Cookie: cookie,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(payload),
      }),
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toBe("no-store");
    const result = await response.json();
    expect(Object.keys(result).sort()).toEqual([
      "height",
      "mimeType",
      "variantId",
      "width",
    ]);
    expect(d.variants.save).toHaveBeenCalledWith(
      session,
      payload,
      expect.any(AbortSignal),
    );
  });

  it("lists only safe metadata and streams authorized bytes with private headers", async () => {
    const d = fixture();
    const media = "40000000-0000-4000-8000-000000000001";
    const listed = await d.handler(
      new Request(`${origin}/api/media/variants?mediaId=${media}`, {
        headers: { Cookie: cookie },
      }),
    );
    expect(listed.status).toBe(200);
    expect(listed.headers.get("cache-control")).toBe("no-store");
    const body = await listed.json();
    expect(body.variants).toHaveLength(1);
    expect(JSON.stringify(body)).not.toMatch(/bucket|object_key|sha256/i);
    expect(d.budgets.consumeRequest).toHaveBeenCalledWith(
      session,
      "media_variant_list",
    );

    const variant = "30000000-0000-4000-8000-000000000001";
    const response = await d.handler(
      new Request(`${origin}/api/media/variants/${variant}`, {
        headers: { Cookie: cookie },
      }),
      variant,
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("content-type")).toBe("image/png");
    expect(response.headers.get("x-content-type-options")).toBe("nosniff");
    expect(response.headers.get("cache-control")).toBe("no-store");
    expect(Buffer.from(await response.arrayBuffer()).toString()).toBe(
      "private image",
    );
    expect(d.budgets.consumeRequest).toHaveBeenLastCalledWith(
      session,
      "media_variant_read",
    );
  });

  it("does not reveal absent or denied variants and rejects ranges", async () => {
    const d = fixture();
    d.variants.read.mockResolvedValueOnce(null);
    const variant = "30000000-0000-4000-8000-000000000001";
    const missing = await d.handler(
      new Request(`${origin}/api/media/variants/${variant}`, {
        headers: { Cookie: cookie },
      }),
      variant,
    );
    expect(missing.status).toBe(404);
    const ranged = await d.handler(
      new Request(`${origin}/api/media/variants/${variant}`, {
        headers: { Cookie: cookie, Range: "bytes=0-1" },
      }),
      variant,
    );
    expect(ranged.status).toBe(416);
  });

  it("returns original dimensions only through the authenticated edit-scoped action", async () => {
    const d = fixture();
    const media = "40000000-0000-4000-8000-000000000001";
    const response = await d.handler(
      new Request(`${origin}/api/media/variants/source?mediaId=${media}`, {
        headers: { Cookie: cookie },
      }),
      "source",
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ width: 12, height: 10 });
    expect(d.budgets.consumeRequest).toHaveBeenLastCalledWith(
      session,
      "media_variant_source_dimensions",
    );
    expect(d.variants.sourceDimensions).toHaveBeenCalledWith(
      session,
      media,
      expect.any(AbortSignal),
    );
  });
});
