import { describe, expect, it, vi } from "vitest";
vi.mock("server-only", () => ({}));
import { mediaExportHandler } from "./media-export-http.server";

const origin = "http://127.0.0.1:3100";
const actor = "10000000-0000-4000-8000-000000000001";
const session = "a".repeat(43);
const cookie = `ourspace_session=${actor}:${session}`;
const mediaId = "20000000-0000-4000-8000-000000000001";
const variantId = "21000000-0000-4000-8000-000000000001";
const commandId = "30000000-0000-4000-8000-000000000001";

function fixture(allowed = true) {
  const sessions = { actor: vi.fn(async () => actor) };
  const budgets = {
    consumeRequest: vi.fn(async () => ({ allowed, retry_after: 9 })),
  };
  const media = {
    createExportRequest: vi.fn(
      async () => "40000000-0000-4000-8000-000000000001",
    ),
    listExportRequests: vi.fn(async () => [
      {
        id: "40000000-0000-4000-8000-000000000001",
        scope: "selection" as const,
        status: "queued" as const,
        item_count: 1,
        exported_count: 0,
        skipped_count: 0,
        created_at: "2026-12-02T00:00:00.000Z",
        completed_at: null,
        expires_at: null,
        parts: [],
      },
    ]),
  };
  const handler = mediaExportHandler({
    origin,
    maxBodyBytes: 16_384,
    sessions,
    budgets,
    media,
  });
  return { handler, sessions, budgets, media };
}

const post = (body: unknown, headers: Record<string, string> = {}) =>
  new Request(`${origin}/api/media/export`, {
    method: "POST",
    headers: {
      Origin: origin,
      Cookie: cookie,
      "Content-Type": "application/json",
      ...headers,
    },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });

describe("M02 media export HTTP boundary", () => {
  it("requires an authenticated same-origin request before spending budget", async () => {
    const d = fixture();
    expect((await d.handler(post({}, { Cookie: "" }))).status).toBe(401);
    expect(d.budgets.consumeRequest).not.toHaveBeenCalled();
    expect(
      (
        await d.handler(
          post(
            { commandId, scope: "selection", mediaIds: [mediaId] },
            {
              Origin: "https://foreign.invalid",
            },
          ),
        )
      ).status,
    ).toBe(403);
    expect(d.media.createExportRequest).not.toHaveBeenCalled();
  });

  it("validates bounded album and explicit-selection scopes", async () => {
    const d = fixture();
    for (const value of [
      { commandId, scope: "selection", mediaIds: [mediaId, mediaId] },
      { commandId, scope: "selection", mediaIds: [mediaId], extra: true },
      { commandId, scope: "selection", mediaIds: [] },
      { commandId, scope: "album", albumId: "invalid" },
      { commandId, scope: "album", albumId: mediaId, mediaIds: [] },
      { commandId, scope: "library", mediaIds: [mediaId] },
      { commandId, scope: "selection", mediaIds: Array(101).fill(mediaId) },
    ]) {
      expect((await d.handler(post(value))).status).toBe(400);
    }
    expect(d.budgets.consumeRequest).not.toHaveBeenCalled();

    const response = await d.handler(
      post({ commandId, scope: "selection", mediaIds: [mediaId] }),
    );
    expect(response.status).toBe(202);
    expect(response.headers.get("cache-control")).toContain("no-store");
    expect(await response.json()).toEqual({
      jobId: "40000000-0000-4000-8000-000000000001",
      scope: "selection",
      status: "queued",
    });
    expect(d.media.createExportRequest).toHaveBeenCalledWith(session, {
      commandId,
      scope: "selection",
      albumId: null,
      mediaIds: [mediaId],
      variantChoices: [],
    });
    expect(d.budgets.consumeRequest).toHaveBeenCalledWith(
      session,
      "media_export_request",
    );
  });

  it("creates album requests without exposing its selected media list", async () => {
    const d = fixture();
    await d.handler(
      post({
        commandId,
        scope: "album",
        albumId: mediaId,
        variantChoices: [{ mediaId, variantId }],
      }),
    );
    expect(d.media.createExportRequest).toHaveBeenCalledWith(session, {
      commandId,
      scope: "album",
      albumId: mediaId,
      mediaIds: [],
      variantChoices: [{ mediaId, variantId }],
    });
  });

  it("creates a library request without accepting client media IDs", async () => {
    const d = fixture();
    const response = await d.handler(post({ commandId, scope: "library" }));
    expect(response.status).toBe(202);
    expect(await response.json()).toEqual({
      jobId: "40000000-0000-4000-8000-000000000001",
      scope: "library",
      status: "queued",
    });
    expect(d.media.createExportRequest).toHaveBeenCalledWith(session, {
      commandId,
      scope: "library",
      albumId: null,
      mediaIds: [],
      variantChoices: [],
    });
  });

  it("lists only safe actor-scoped job fields and rejects query parameters", async () => {
    const d = fixture();
    const response = await d.handler(
      new Request(`${origin}/api/media/export`, {
        headers: { Cookie: cookie },
      }),
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toContain("no-store");
    expect(await response.json()).toMatchObject({
      jobs: [{ status: "queued", scope: "selection", item_count: 1 }],
    });
    expect(d.budgets.consumeRequest).toHaveBeenCalledWith(
      session,
      "media_export_list",
    );
    expect(
      (
        await d.handler(
          new Request(`${origin}/api/media/export?scope=all`, {
            headers: { Cookie: cookie },
          }),
        )
      ).status,
    ).toBe(400);
  });

  it("bounds bodies and reports rate limits without creating jobs", async () => {
    const d = fixture(false);
    expect(
      (
        await d.handler(
          post({ commandId, scope: "selection", mediaIds: [mediaId] }),
        )
      ).status,
    ).toBe(429);
    expect(d.media.createExportRequest).not.toHaveBeenCalled();

    const valid = fixture();
    const oversized = await valid.handler(
      post({
        commandId,
        scope: "selection",
        mediaIds: [mediaId],
        pad: "x".repeat(17_000),
      }),
    );
    expect(oversized.status).toBe(413);
  });
});
