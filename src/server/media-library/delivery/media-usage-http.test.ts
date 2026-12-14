import { describe, expect, it, vi } from "vitest";
import { NextRequest } from "next/server";
import { mediaUsageHttpHandler } from "./media-usage-http.server";

const session = "10000000-0000-4000-8000-000000000001:" + "A".repeat(43);
const origin = "http://127.0.0.1:3100";
const usage = { id: "40000000-0000-4000-8000-000000000001" };

function setup(options?: { authenticated?: boolean; allowed?: boolean }) {
  const sessions = {
    actor: vi.fn(async () =>
      options?.authenticated === false ? null : "actor",
    ),
  };
  const budgets = {
    consumeRequest: vi.fn(async () => ({
      allowed: options?.allowed !== false,
      retry_after: 20,
    })),
  };
  const media = {
    usageLinks: vi.fn(async () => [usage]),
    linkUsage: vi.fn(async () => usage),
    revokeUsage: vi.fn(async () => usage),
  };
  return {
    handler: mediaUsageHttpHandler({
      origin,
      sessions: sessions as never,
      budgets: budgets as never,
      media: media as never,
    }),
    media,
    budgets,
  };
}

function request(path: string, method = "GET", value?: unknown) {
  const headers = new Headers({
    origin,
    cookie: `ourspace_session=${session}`,
  });
  if (value !== undefined) headers.set("content-type", "application/json");
  return new NextRequest(`http://127.0.0.1:3100${path}`, {
    method,
    headers,
    body: value === undefined ? undefined : JSON.stringify(value),
  });
}

describe("M02 media usage HTTP boundary", () => {
  it("requires an authenticated session before exposing usage", async () => {
    const { handler, media } = setup({ authenticated: false });
    const response = await handler.GET(
      new NextRequest(
        "http://127.0.0.1:3100/api/media/usage?mediaId=10000000-0000-4000-8000-000000000001",
      ),
    );
    expect(response.status).toBe(401);
    expect(media.usageLinks).not.toHaveBeenCalled();
  });

  it("returns current authorized usage without cache and rejects loose query parameters", async () => {
    const { handler, media } = setup();
    const response = await handler.GET(
      request("/api/media/usage?mediaId=10000000-0000-4000-8000-000000000001"),
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toMatch(/no-store/);
    expect(await response.json()).toEqual({ usage: [usage] });
    expect(media.usageLinks).toHaveBeenCalledWith(
      "A".repeat(43),
      "10000000-0000-4000-8000-000000000001",
    );
    const malformed = await handler.GET(
      request(
        "/api/media/usage?mediaId=10000000-0000-4000-8000-000000000001&extra=1",
      ),
    );
    expect(malformed.status).toBe(400);
  });

  it("enforces same-origin writes and request budgets before commands", async () => {
    const crossSite = setup();
    const denied = await crossSite.handler.POST(
      new NextRequest("http://127.0.0.1:3100/api/media/usage", {
        method: "POST",
        headers: {
          origin: "https://outside.example",
          "sec-fetch-site": "cross-site",
          cookie: `ourspace_session=${session}`,
          "content-type": "application/json",
        },
        body: JSON.stringify({ action: "revoke" }),
      }),
    );
    expect(denied.status).toBe(403);
    expect(crossSite.media.revokeUsage).not.toHaveBeenCalled();

    const limited = setup({ allowed: false });
    const limitedResponse = await limited.handler.POST(
      request("/api/media/usage", "POST", { action: "revoke" }),
    );
    expect(limitedResponse.status).toBe(429);
    expect(limitedResponse.headers.get("retry-after")).toBe("20");
    expect(limited.media.revokeUsage).not.toHaveBeenCalled();
  });

  it("routes strict link and revoke commands through M02", async () => {
    const { handler, media } = setup();
    const link = {
      action: "link",
      commandId: "50000000-0000-4000-8000-000000000001",
      mediaId: "10000000-0000-4000-8000-000000000001",
      variantId: null,
      consumerModule: "M01",
      consumerResourceId: "30000000-0000-4000-8000-000000000001",
      placementId: "60000000-0000-4000-8000-000000000001",
      usageType: "photobook_page",
      confirmed: true,
    };
    const linked = await handler.POST(
      request("/api/media/usage", "POST", link),
    );
    expect(linked.status).toBe(201);
    expect(media.linkUsage).toHaveBeenCalledWith("A".repeat(43), {
      commandId: link.commandId,
      mediaId: link.mediaId,
      variantId: null,
      consumerModule: "M01",
      consumerResourceId: link.consumerResourceId,
      placementId: link.placementId,
      usageType: "photobook_page",
      confirmed: true,
    });

    const revoked = await handler.POST(
      request("/api/media/usage", "POST", {
        action: "revoke",
        commandId: "70000000-0000-4000-8000-000000000001",
        usageId: usage.id,
        confirmed: true,
      }),
    );
    expect(revoked.status).toBe(200);
    expect(media.revokeUsage).toHaveBeenCalledWith("A".repeat(43), {
      commandId: "70000000-0000-4000-8000-000000000001",
      usageId: usage.id,
      confirmed: true,
    });
    const extraField = await handler.POST(
      request("/api/media/usage", "POST", { ...link, bucket: "private" }),
    );
    expect(extraField.status).toBe(400);
  });
});
