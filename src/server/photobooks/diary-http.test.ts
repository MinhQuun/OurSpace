import { describe, expect, it, vi } from "vitest";
import { NextRequest } from "next/server";
import { diaryHttpHandler } from "./diary-http.server";

const session = "10000000-0000-4000-8000-000000000001:" + "A".repeat(43);
const origin = "http://127.0.0.1:3100";
const entryId = "20000000-0000-4000-8000-000000000001";
const commandId = "10000000-0000-4000-8000-000000000001";

function makeHandler(options?: { authenticated?: boolean; allowed?: boolean }) {
  const sessions = {
    actor: vi.fn(async () =>
      options?.authenticated === false ? null : "actor",
    ),
  };
  const budgets = {
    consumeRequest: vi.fn(async () => ({
      allowed: options?.allowed !== false,
      retry_after: 30,
    })),
  };
  const diary = {
    browse: vi.fn(async () => ({ entries: [] })),
    history: vi.fn(async () => ({ entries: [] })),
    changeAccess: vi.fn(async () => ({ id: entryId, commandId })),
    previewPhotobookSnapshot: vi.fn(async () => ({ text: "private preview" })),
    createPhotobookSnapshot: vi.fn(async () => ({ pageId: entryId })),
    create: vi.fn(async () => ({ id: entryId })),
    list: vi.fn(async () => [
      {
        id: entryId,
        event_date: "2026-06-18",
        title: null,
        body: "A private diary entry",
        status: "draft" as const,
        published_at: null,
        created_at: new Date("2026-06-18T12:00:00Z"),
        updated_at: new Date("2026-06-18T12:00:00Z"),
        version: 1,
      },
    ]),
    detail: vi.fn(async () => null),
    update: vi.fn(async () => ({ version: 2 })),
    publish: vi.fn(async () => ({ version: 2 })),
    mediaLinks: vi.fn(async () => []),
    attachMedia: vi.fn(async () => ({ usageId: commandId, version: 2 })),
    unlinkMedia: vi.fn(async () => ({ version: 3 })),
  };
  return {
    handler: diaryHttpHandler({
      origin,
      sessions: sessions as never,
      budgets: budgets as never,
      diary: diary as never,
    }),
    sessions,
    budgets,
    diary,
  };
}

function request(
  path: string,
  options: { method?: string; body?: unknown; headers?: HeadersInit } = {},
) {
  const headers = new Headers(options.headers);
  if (options.body !== undefined)
    headers.set("content-type", "application/json");
  if (!headers.has("origin")) headers.set("origin", origin);
  headers.set("cookie", `ourspace_session=${session}`);
  return new NextRequest(`http://127.0.0.1:3100${path}`, {
    method: options.method ?? "GET",
    headers,
    body: options.body === undefined ? undefined : JSON.stringify(options.body),
  });
}

describe("Diary HTTP boundary", () => {
  it("authenticates and budgets discovery and lifecycle before returning no-store responses", async () => {
    const path = "/api/diary/explore";
    const post = (body: unknown = {}, headers?: HeadersInit) =>
      request(path, { method: "POST", body, headers });
    const patch = (headers?: HeadersInit) =>
      request(path, { method: "PATCH", body: { entryId, commandId }, headers });
    const { handler, diary } = makeHandler();
    expect(
      (await makeHandler({ authenticated: false }).handler.browsePOST(post()))
        .status,
    ).toBe(401);
    expect(
      (await makeHandler({ allowed: false }).handler.accessPATCH(patch()))
        .status,
    ).toBe(429);
    expect(
      (await handler.accessPATCH(patch({ origin: "https://other.invalid" })))
        .status,
    ).toBe(403);
    expect(diary.changeAccess).not.toHaveBeenCalled();
    expect((await handler.browsePOST(post({ entryId }))).status).toBe(404);
    const response = await handler.browsePOST(post({ history: true, entryId }));
    expect(response.headers.get("cache-control")).toBe("no-store");
    expect(diary.history).toHaveBeenCalledOnce();
    expect((await handler.accessPATCH(patch())).status).toBe(200);
    expect(diary.changeAccess).toHaveBeenCalledOnce();
  });

  it("protects preview content and rejects unauthorized snapshot writes", async () => {
    const path = `/api/diary/${entryId}/snapshot`;
    const payload = { bookId: entryId, pageId: null, mediaUsageIds: [] };
    const post = (headers?: HeadersInit) =>
      request(path, { method: "POST", body: payload, headers });
    const { handler, diary } = makeHandler();
    expect(
      (
        await handler.snapshotPreviewPOST(
          post({ origin: "https://other.invalid" }),
          entryId,
        )
      ).status,
    ).toBe(403);
    expect(
      (
        await handler.snapshotPOST(
          post({ "sec-fetch-site": "cross-site" }),
          entryId,
        )
      ).status,
    ).toBe(403);
    expect(
      (
        await makeHandler({ authenticated: false }).handler.snapshotPreviewPOST(
          post(),
          entryId,
        )
      ).status,
    ).toBe(401);
    expect(
      (
        await makeHandler({ allowed: false }).handler.snapshotPreviewPOST(
          post(),
          entryId,
        )
      ).status,
    ).toBe(429);
    expect(diary.previewPhotobookSnapshot).not.toHaveBeenCalled();
    const response = await handler.snapshotPreviewPOST(post(), entryId);
    expect(response.headers.get("cache-control")).toBe("no-store");
    expect(await response.json()).toEqual({ text: "private preview" });
    expect(diary.createPhotobookSnapshot).not.toHaveBeenCalled();
  });

  it("authenticates before reading a private timeline and applies request budgets", async () => {
    const unauthenticated = makeHandler({ authenticated: false });
    expect(
      (
        await unauthenticated.handler.GET(
          new NextRequest("http://127.0.0.1:3100/api/diary"),
        )
      ).status,
    ).toBe(401);
    expect(unauthenticated.diary.list).not.toHaveBeenCalled();

    const limited = makeHandler({ allowed: false });
    const response = await limited.handler.GET(request("/api/diary"));
    expect(response.status).toBe(429);
    expect(response.headers.get("retry-after")).toBe("30");
  });

  it("rejects cross-site writes and returns no-store responses for authorized reads", async () => {
    const { handler, diary } = makeHandler();
    const forbidden = await handler.POST(
      request("/api/diary", {
        method: "POST",
        body: { eventDate: "2026-06-18", body: "Private" },
        headers: {
          origin: "https://outside.example",
          "sec-fetch-site": "cross-site",
        },
      }),
    );
    expect(forbidden.status).toBe(403);
    expect(diary.create).not.toHaveBeenCalled();

    const read = await handler.GET(request("/api/diary"));
    expect(read.status).toBe(200);
    expect(read.headers.get("cache-control")).toBe("no-store");
    expect(diary.list).toHaveBeenCalledWith("A".repeat(43), undefined);
  });

  it("routes publish through the explicit owner-scoped service command", async () => {
    const { handler, diary } = makeHandler();
    const response = await handler.publishPOST(
      request(`/api/diary/${entryId}/publish`, {
        method: "POST",
        body: {
          commandId: "10000000-0000-4000-8000-000000000001",
          expectedVersion: 1,
        },
      }),
      entryId,
    );
    expect(response.status).toBe(200);
    expect(diary.publish).toHaveBeenCalledWith("A".repeat(43), entryId, {
      commandId: "10000000-0000-4000-8000-000000000001",
      expectedVersion: 1,
    });
  });

  it("authenticates and budgets Diary media reads and writes", async () => {
    const { handler, diary, budgets } = makeHandler();
    const unauthenticated = makeHandler({ authenticated: false });
    const deniedRead = await unauthenticated.handler.mediaGET(
      new NextRequest("http://127.0.0.1:3100/api/diary/" + entryId + "/media"),
      entryId,
    );
    expect(deniedRead.status).toBe(401);
    expect(unauthenticated.diary.mediaLinks).not.toHaveBeenCalled();

    const read = await handler.mediaGET(
      request("/api/diary/" + entryId + "/media"),
      entryId,
    );
    expect(read.status).toBe(200);
    expect(diary.mediaLinks).toHaveBeenCalledWith("A".repeat(43), entryId);
    expect(budgets.consumeRequest).toHaveBeenLastCalledWith(
      "A".repeat(43),
      "diary_entry_read",
    );

    const write = await handler.mediaPOST(
      request("/api/diary/" + entryId + "/media", {
        method: "POST",
        body: {
          commandId,
          expectedVersion: 1,
          mediaId: entryId,
          variantId: null,
        },
      }),
      entryId,
    );
    expect(write.status).toBe(201);
    expect(diary.attachMedia).toHaveBeenCalledWith("A".repeat(43), entryId, {
      commandId,
      expectedVersion: 1,
      mediaId: entryId,
      variantId: null,
    });
    expect(budgets.consumeRequest).toHaveBeenLastCalledWith(
      "A".repeat(43),
      "diary_entry_edit",
    );
  });
});
