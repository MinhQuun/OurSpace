import { describe, expect, it, vi } from "vitest";
import { NextRequest } from "next/server";
import { photobookHttpHandler } from "./photobook-http.server";

const session = "10000000-0000-4000-8000-000000000001:" + "A".repeat(43);
const origin = "http://127.0.0.1:3100";
const bookId = "20000000-0000-4000-8000-000000000001";

function createHandler(options?: {
  authenticated?: boolean;
  allowed?: boolean;
  collaborationWebSocketUrl?: string;
  omitCollaborationWebSocketUrl?: boolean;
}) {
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
  const photobooks = {
    create: vi.fn(async () => ({ id: bookId })),
    duplicate: vi.fn(async () => ({ id: bookId })),
    list: vi.fn(async () => [{ id: bookId }]),
    detail: vi.fn(async () => ({ id: bookId, pages: [{ id: "page-1" }] })),
    restorePublication: vi.fn(async () => ({ revisionId: bookId })),
    draftRevisionHistory: vi.fn(async () => ({
      revisions: [{ id: bookId, revision_number: "2", reason: "before_restore" }],
      nextBefore: null,
    })),
    draftRevisionPreview: vi.fn(async () => ({ id: bookId, title: "Saved Draft" })),
    restoreDraftRevision: vi.fn(async () => ({ revisionId: bookId })),
    setPublishGrant: vi.fn(async () => undefined),
    publishGrantState: vi.fn(async () => ({ version: "7", grants: [] })),
    permissionHistory: vi.fn(async () => ({ totalCount: 1, entries: [] })),
    orientationRecoveryList: vi.fn(async () => [
      {
        id: "30000000-0000-4000-8000-000000000001",
        previous_orientation: "portrait",
        applied_orientation: "landscape",
        created_at: "2026-12-15T00:00:00.000Z",
      },
    ]),
    changeOrientation: vi.fn(async (_session, _bookId, input) => ({
      orientation: input.orientation,
      version: "8",
      recoveryId: "30000000-0000-4000-8000-000000000001",
    })),
    restoreOrientation: vi.fn(async () => ({
      orientation: "portrait",
      version: "9",
      recoveryId: "30000000-0000-4000-8000-000000000001",
    })),
    transitionLifecycle: vi.fn(async (_session, id, input) => ({
      bookId: id,
      action: input.action,
    })),
    updatePageText: vi.fn(async (_session, _bookId, pageId) => ({ pageId })),
    updatePageLayout: vi.fn(async (_session, _bookId, pageId) => ({ pageId })),
    acquirePageElementEditLease: vi.fn(async () => ({
      acquired: true,
      expiresAt: "2026-12-09T03:00:00.000Z",
    })),
    renewPageElementEditLease: vi.fn(async () => ({ renewed: true })),
    releasePageElementEditLease: vi.fn(async () => ({ released: true })),
    setPageImageStyle: vi.fn(async (_session, _bookId, pageId) => ({ pageId })),
    copyPageCanvasElement: vi.fn(async (_session, _bookId, pageId) => ({
      pageId,
    })),
    setCopyPresence: vi.fn(async (_session, _bookId, pageId) => ({ pageId })),
    updatePageImageCrop: vi.fn(async (_session, _bookId, pageId) => ({
      pageId,
    })),
    updatePageTransform: vi.fn(async (_session, _bookId, pageId) => ({
      pageId,
    })),
    updatePageElementState: vi.fn(async (_session, _bookId, pageId) => ({
      pageId,
    })),
    deletePageCanvasElement: vi.fn(
      async (_session, _bookId, pageId, _elementId, input) => ({
        pageId,
        commandId: input.commandId,
      }),
    ),
    restorePageCanvasElement: vi.fn(async (_session, _bookId, pageId) => ({
      pageId,
    })),
    addPageSticker: vi.fn(async (_session, _bookId, pageId) => ({ pageId })),
    addPageTextElement: vi.fn(async (_session, _bookId, pageId) => ({
      pageId,
    })),
    addPageShape: vi.fn(async (_session, _bookId, pageId) => ({ pageId })),
    setPageShapeStyle: vi.fn(async (_session, _bookId, pageId) => ({ pageId })),
    setPageBackground: vi.fn(async (_session, _bookId, pageId) => ({ pageId })),
    editPageCanvasText: vi.fn(async (_session, _bookId, pageId) => ({
      pageId,
    })),
    editPageCanvasTypography: vi.fn(async (_session, _bookId, pageId) => ({
      pageId,
    })),
    placePageMedia: vi.fn(async (_session, _bookId, pageId) => ({ pageId })),
    removePageMedia: vi.fn(async (_session, _bookId, pageId) => ({ pageId })),
    setPageAccessMode: vi.fn(async (_session, _bookId, pageId) => ({ pageId })),
    createPage: vi.fn(async () => ({
      pageId: "40000000-0000-4000-8000-000000000001",
    })),
    reorderPages: vi.fn(async () => undefined),
    deletePage: vi.fn(async () => undefined),
    restorePage: vi.fn(async () => undefined),
    issueCollaborationTicket: vi.fn(async () => ({
      token: "A".repeat(43),
      expiresAt: "2026-12-04T04:00:00.000Z",
    })),
    issuePresenceTicket: vi.fn(async () => ({
      token: "B".repeat(43),
      expiresAt: "2026-12-04T04:10:00.000Z",
    })),
  };
  return {
    handler: photobookHttpHandler({
      origin,
      collaborationWebSocketUrl: options?.omitCollaborationWebSocketUrl
        ? undefined
        : (options?.collaborationWebSocketUrl ??
          "wss://collaboration.example/ws"),
      sessions: sessions as never,
      budgets: budgets as never,
      photobooks: photobooks as never,
    }),
    sessions,
    budgets,
    photobooks,
  };
}

function request(
  path: string,
  options: { method?: string; body?: unknown; headers?: HeadersInit } = {},
) {
  const headers = new Headers(options.headers);
  if (options.body !== undefined) {
    if (!headers.has("content-type"))
      headers.set("content-type", "application/json");
  }
  if (!headers.has("origin")) headers.set("origin", origin);
  headers.set("cookie", `ourspace_session=${session}`);
  return new NextRequest(`http://127.0.0.1:3100${path}`, {
    method: options.method ?? "GET",
    headers,
    body: options.body === undefined ? undefined : JSON.stringify(options.body),
  });
}

describe("photobook HTTP boundary", () => {
  it("rejects unauthenticated requests before reading the private library", async () => {
    const { handler, photobooks } = createHandler({ authenticated: false });
    const response = await handler.GET(
      new NextRequest("http://127.0.0.1:3100/api/photobooks"),
    );
    expect(response.status).toBe(401);
    expect(photobooks.list).not.toHaveBeenCalled();
  });

  it("rejects cross-site mutations and rate-limits authenticated callers", async () => {
    const crossSite = createHandler();
    const blocked = await crossSite.handler.POST(
      request("/api/photobooks", {
        method: "POST",
        body: { title: "Book" },
        headers: {
          origin: "https://outside.example",
          "sec-fetch-site": "cross-site",
        },
      }),
    );
    expect(blocked.status).toBe(403);
    expect(crossSite.photobooks.create).not.toHaveBeenCalled();

    const limited = createHandler({ allowed: false });
    const response = await limited.handler.GET(request("/api/photobooks"));
    expect(response.status).toBe(429);
    expect(response.headers.get("retry-after")).toBe("30");
    expect(limited.photobooks.list).not.toHaveBeenCalled();
  });

  it("returns a private library with no-store headers and an authorized detail response", async () => {
    const { handler, photobooks } = createHandler();
    const list = await handler.GET(request("/api/photobooks"));
    expect(list.status).toBe(200);
    expect(list.headers.get("cache-control")).toBe("no-store");
    expect(await list.json()).toEqual({ books: [{ id: bookId }] });

    const detail = await handler.detailGET(
      request(`/api/photobooks/${bookId}`),
      bookId,
    );
    expect(detail.status).toBe(200);
    expect(await detail.json()).toEqual({
      book: { id: bookId, pages: [{ id: "page-1" }] },
    });
    expect(photobooks.detail).toHaveBeenCalledWith("A".repeat(43), bookId);
  });

  it("validates request origin and returns not-found for an unreadable ID", async () => {
    const { handler, photobooks } = createHandler();
    const wrongOrigin = await handler.GET(
      request("/api/photobooks", {
        headers: { origin: "https://outside.example" },
      }),
    );
    expect(wrongOrigin.status).toBe(403);

    photobooks.detail.mockResolvedValueOnce(null as never);
    const hidden = await handler.detailGET(
      request(`/api/photobooks/${bookId}`),
      bookId,
    );
    expect(hidden.status).toBe(404);
    expect(await hidden.json()).toEqual({ error: "not_found" });

    photobooks.detail.mockResolvedValueOnce({
      id: bookId,
      source: "published",
    } as never);
    const published = await handler.detailGET(
      request(`/api/photobooks/?source=published`),
      bookId,
    );
    expect(published.status).toBe(200);
    expect(photobooks.detail).toHaveBeenLastCalledWith(
      "A".repeat(43),
      bookId,
      "published",
    );

    const invalidSource = await handler.detailGET(
      request(`/api/photobooks/?source=private`),
      bookId,
    );
    expect(invalidSource.status).toBe(400);
    expect(photobooks.detail).toHaveBeenCalledTimes(2);
  });

  it("creates through the authenticated service and rejects invalid JSON content types", async () => {
    const { handler, photobooks } = createHandler();
    const response = await handler.POST(
      request("/api/photobooks", {
        method: "POST",
        body: {
          commandId: bookId,
          title: "First book",
          orientation: "portrait",
        },
      }),
    );
    expect(response.status).toBe(201);
    expect(await response.json()).toEqual({ id: bookId });
    expect(photobooks.create).toHaveBeenCalledWith("A".repeat(43), {
      commandId: bookId,
      title: "First book",
      orientation: "portrait",
    });

    const invalid = await handler.POST(
      request("/api/photobooks", {
        method: "POST",
        body: { title: "Book" },
        headers: { "content-type": "text/plain" },
      }),
    );
    expect(invalid.status).toBe(400);
  });

  it("authenticates and rate-limits whole-Book duplication", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const commandId = "30000000-0000-4000-8000-000000000001";
    const response = await handler.duplicatePOST(
      request(`/api/photobooks/${bookId}/duplicate`, {
        method: "POST",
        body: { commandId, expectedVersion: "8" },
      }),
      bookId,
    );
    expect(response.status).toBe(201);
    expect(await response.json()).toEqual({ id: bookId });
    expect(photobooks.duplicate).toHaveBeenCalledWith("A".repeat(43), bookId, {
      commandId,
      expectedVersion: "8",
    });
    expect(budgets.consumeRequest).toHaveBeenLastCalledWith("A".repeat(43), "photobook_edit");

    const crossSite = await handler.duplicatePOST(
      request(`/api/photobooks/${bookId}/duplicate`, {
        method: "POST",
        body: { commandId, expectedVersion: "8" },
        headers: { origin: "https://outside.example", "sec-fetch-site": "cross-site" },
      }),
      bookId,
    );
    expect(crossSite.status).toBe(403);
    expect(photobooks.duplicate).toHaveBeenCalledTimes(1);
  });

  it("authenticates and rate-limits separate publish-permission mutations", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const response = await handler.publishGrantPOST(
      request(`/api/photobooks/${bookId}/publish-permission`, {
        method: "POST",
        body: {
          commandId: bookId,
          granteeId: "30000000-0000-4000-8000-000000000001",
          canPublish: true,
          version: 3,
          confirmed: true,
        },
      }),
      bookId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ updated: true });
    expect(photobooks.setPublishGrant).toHaveBeenCalledWith("A".repeat(43), {
      commandId: bookId,
      granteeId: "30000000-0000-4000-8000-000000000001",
      canPublish: true,
      version: 3,
      confirmed: true,
      bookId,
    });
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_publish",
    );

    const limited = createHandler({ allowed: false });
    const denied = await limited.handler.publishGrantPOST(
      request(`/api/photobooks/${bookId}/publish-permission`, {
        method: "POST",
        body: {
          commandId: bookId,
          granteeId: "30000000-0000-4000-8000-000000000001",
          canPublish: true,
          version: 3,
          confirmed: true,
        },
      }),
      bookId,
    );
    expect(denied.status).toBe(429);
    expect(limited.photobooks.setPublishGrant).not.toHaveBeenCalled();
  });

  it("authenticates, budgets, and returns non-cacheable publish-permission state", async () => {
    const { handler, budgets, photobooks } = createHandler();
    const response = await handler.publishGrantGET(
      request(`/api/photobooks/${bookId}/publish-permission`),
      bookId,
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toBe("no-store");
    expect(await response.json()).toEqual({ version: "7", grants: [] });
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_read",
    );
    expect(photobooks.publishGrantState).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
    );

    const unauthenticated = createHandler({ authenticated: false });
    expect(
      (
        await unauthenticated.handler.publishGrantGET(
          request(`/api/photobooks/${bookId}/publish-permission`),
          bookId,
        )
      ).status,
    ).toBe(401);
    expect(unauthenticated.photobooks.publishGrantState).not.toHaveBeenCalled();

    const forbidden = createHandler();
    const denied = await forbidden.handler.publishGrantGET(
      request(`/api/photobooks/${bookId}/publish-permission`, {
        headers: { origin: "https://attacker.example" },
      }),
      bookId,
    );
    expect(denied.status).toBe(403);
    expect(forbidden.photobooks.publishGrantState).not.toHaveBeenCalled();
  });
  it("authenticates and bounds paginated permission history reads", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const response = await handler.permissionHistoryGET(
      request(`/api/photobooks/${bookId}/permission-history?limit=10&offset=20`),
      bookId,
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toBe("no-store");
    expect(await response.json()).toEqual({ totalCount: 1, entries: [] });
    expect(photobooks.permissionHistory).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      10,
      20,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_read",
    );

    const badPage = await handler.permissionHistoryGET(
      request(`/api/photobooks/${bookId}/permission-history?limit=101`),
      bookId,
    );
    expect(badPage.status).toBe(400);
    expect(photobooks.permissionHistory).toHaveBeenCalledTimes(1);

    const unauthenticated = createHandler({ authenticated: false });
    expect(
      (
        await unauthenticated.handler.permissionHistoryGET(
          request(`/api/photobooks/${bookId}/permission-history`),
          bookId,
        )
      ).status,
    ).toBe(401);
    expect(unauthenticated.photobooks.permissionHistory).not.toHaveBeenCalled();
  });

  it("authenticates and budgets orientation preview, apply, and restore", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const preview = await handler.orientationGET(
      request(`/api/photobooks/${bookId}/orientation`),
      bookId,
    );
    expect(preview.status).toBe(200);
    expect(preview.headers.get("cache-control")).toBe("no-store");
    expect(await preview.json()).toEqual({
      recoveries: [
        {
          id: "30000000-0000-4000-8000-000000000001",
          previous_orientation: "portrait",
          applied_orientation: "landscape",
          created_at: "2026-12-15T00:00:00.000Z",
        },
      ],
    });
    expect(photobooks.orientationRecoveryList).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
    );
    expect(budgets.consumeRequest).toHaveBeenLastCalledWith(
      "A".repeat(43),
      "photobook_read",
    );

    const change = await handler.orientationPATCH(
      request(`/api/photobooks/${bookId}/orientation`, {
        method: "PATCH",
        body: {
          commandId: "10000000-0000-4000-8000-000000000001",
          expectedVersion: "7",
          orientation: "landscape",
          confirmed: true,
        },
      }),
      bookId,
    );
    expect(change.status).toBe(200);
    expect(await change.json()).toEqual({
      orientation: "landscape",
      version: "8",
      recoveryId: "30000000-0000-4000-8000-000000000001",
    });
    expect(photobooks.changeOrientation).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      {
        commandId: "10000000-0000-4000-8000-000000000001",
        expectedVersion: "7",
        orientation: "landscape",
        confirmed: true,
      },
    );

    const restore = await handler.orientationRestorePOST(
      request(`/api/photobooks/${bookId}/orientation`, {
        method: "POST",
        body: {
          commandId: "10000000-0000-4000-8000-000000000002",
          expectedVersion: "8",
          recoveryId: "30000000-0000-4000-8000-000000000001",
          confirmed: true,
        },
      }),
      bookId,
    );
    expect(restore.status).toBe(200);
    expect(await restore.json()).toEqual({
      orientation: "portrait",
      version: "9",
      recoveryId: "30000000-0000-4000-8000-000000000001",
    });
    expect(photobooks.restoreOrientation).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      {
        commandId: "10000000-0000-4000-8000-000000000002",
        expectedVersion: "8",
        recoveryId: "30000000-0000-4000-8000-000000000001",
        confirmed: true,
      },
    );

    const denied = createHandler({ authenticated: false });
    const deniedResponse = await denied.handler.orientationGET(
      request(`/api/photobooks/${bookId}/orientation`),
      bookId,
    );
    expect(deniedResponse.status).toBe(401);
    expect(denied.photobooks.orientationRecoveryList).not.toHaveBeenCalled();

    const throttled = createHandler({ allowed: false });
    const throttledResponse = await throttled.handler.orientationPATCH(
      request(`/api/photobooks/${bookId}/orientation`, {
        method: "PATCH",
        body: {
          commandId: "10000000-0000-4000-8000-000000000001",
          expectedVersion: "7",
          orientation: "landscape",
          confirmed: true,
        },
      }),
      bookId,
    );
    expect(throttledResponse.status).toBe(429);
    expect(throttled.photobooks.changeOrientation).not.toHaveBeenCalled();
  });
  it("issues a scoped collaboration ticket only after authenticated same-origin authorization", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000002";
    const response = await handler.collaborationTicketPOST(
      request(`/api/photobooks/${bookId}/pages/${pageId}/collaboration`, {
        method: "POST",
      }),
      bookId,
      pageId,
    );
    expect(response.status).toBe(201);
    expect(response.headers.get("cache-control")).toBe("no-store");
    const payload = await response.json();
    expect(payload).toEqual({
      token: "A".repeat(43),
      expiresAt: "2026-12-04T04:00:00.000Z",
      websocketUrl: "wss://collaboration.example/ws",
    });
    expect(photobooks.issueCollaborationTicket).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );

    const crossSite = createHandler();
    const denied = await crossSite.handler.collaborationTicketPOST(
      request(`/api/photobooks/${bookId}/pages/${pageId}/collaboration`, {
        method: "POST",
        headers: {
          origin: "https://outside.example",
          "sec-fetch-site": "cross-site",
        },
      }),
      bookId,
      pageId,
    );
    expect(denied.status).toBe(403);
    expect(
      crossSite.photobooks.issueCollaborationTicket,
    ).not.toHaveBeenCalled();

    const unavailable = createHandler({ omitCollaborationWebSocketUrl: true });
    const missingEndpoint = await unavailable.handler.collaborationTicketPOST(
      request(`/api/photobooks/${bookId}/pages/${pageId}/collaboration`, {
        method: "POST",
      }),
      bookId,
      pageId,
    );
    expect(missingEndpoint.status).toBe(503);
    expect(
      unavailable.photobooks.issueCollaborationTicket,
    ).not.toHaveBeenCalled();

    const unsafeEndpoint = createHandler({
      collaborationWebSocketUrl: "http://collaboration.example?token=secret",
    });
    const invalidEndpoint =
      await unsafeEndpoint.handler.collaborationTicketPOST(
        request(`/api/photobooks/${bookId}/pages/${pageId}/collaboration`, {
          method: "POST",
        }),
        bookId,
        pageId,
      );
    expect(invalidEndpoint.status).toBe(503);
    expect(
      unsafeEndpoint.photobooks.issueCollaborationTicket,
    ).not.toHaveBeenCalled();
  });

  it("issues a privacy-safe Book presence ticket only for authenticated same-origin callers", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const response = await handler.presenceTicketPOST(
      request(`/api/photobooks/${bookId}/presence`, { method: "POST" }),
      bookId,
    );
    expect(response.status).toBe(201);
    expect(response.headers.get("cache-control")).toBe("no-store");
    expect(await response.json()).toEqual({
      token: "B".repeat(43),
      expiresAt: "2026-12-04T04:10:00.000Z",
      websocketUrl: "wss://collaboration.example/ws",
    });
    expect(photobooks.issuePresenceTicket).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );

    const malformed = await handler.presenceTicketPOST(
      request(`/api/photobooks/${bookId}/presence?unexpected=1`, {
        method: "POST",
      }),
      bookId,
    );
    expect(malformed.status).toBe(400);
    expect(photobooks.issuePresenceTicket).toHaveBeenCalledTimes(1);

    const anonymous = createHandler({ authenticated: false });
    expect(
      (
        await anonymous.handler.presenceTicketPOST(
          request(`/api/photobooks/${bookId}/presence`, { method: "POST" }),
          bookId,
        )
      ).status,
    ).toBe(401);
    expect(anonymous.photobooks.issuePresenceTicket).not.toHaveBeenCalled();

    const crossSite = createHandler();
    expect(
      (
        await crossSite.handler.presenceTicketPOST(
          request(`/api/photobooks/${bookId}/presence`, {
            method: "POST",
            headers: {
              origin: "https://outside.example",
              "sec-fetch-site": "cross-site",
            },
          }),
          bookId,
        )
      ).status,
    ).toBe(403);
    expect(crossSite.photobooks.issuePresenceTicket).not.toHaveBeenCalled();

    const limited = createHandler({ allowed: false });
    expect(
      (
        await limited.handler.presenceTicketPOST(
          request(`/api/photobooks/${bookId}/presence`, { method: "POST" }),
          bookId,
        )
      ).status,
    ).toBe(429);
    expect(limited.photobooks.issuePresenceTicket).not.toHaveBeenCalled();

    const missingEndpoint = createHandler({
      omitCollaborationWebSocketUrl: true,
    });
    expect(
      (
        await missingEndpoint.handler.presenceTicketPOST(
          request(`/api/photobooks/${bookId}/presence`, { method: "POST" }),
          bookId,
        )
      ).status,
    ).toBe(503);
    expect(
      missingEndpoint.photobooks.issuePresenceTicket,
    ).not.toHaveBeenCalled();
  });

  it("authenticates and rate-limits Page media placement commands", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 2,
      elementId: "50000000-0000-4000-8000-000000000001",
      mediaId: "60000000-0000-4000-8000-000000000001",
      variantId: null,
      confirmed: true,
    };
    const response = await handler.pageMediaPOST(
      request(`/api/photobooks/${bookId}/pages/${pageId}/media`, {
        method: "POST",
        body: input,
      }),
      bookId,
      pageId,
    );
    expect(response.status).toBe(201);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.placePageMedia).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });
  it("authenticates and rate-limits Page media unlink commands", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const input = { commandId: bookId, expectedVersion: 3, confirmed: true };
    const response = await handler.pageMediaDELETE(
      request(`/api/photobooks/${bookId}/pages/${pageId}/media/${elementId}`, {
        method: "DELETE",
        body: input,
      }),
      bookId,
      pageId,
      elementId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.removePageMedia).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      elementId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });
  it("uses the edit budget and authenticates Page text mutation", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const response = await handler.pageTextPATCH(
      request(`/api/photobooks/${bookId}/pages/${pageId}`, {
        method: "PATCH",
        body: {
          commandId: bookId,
          expectedVersion: 2,
          elementId: "50000000-0000-4000-8000-000000000001",
          title: "Opening",
          text: "First trip",
          confirmed: true,
        },
      }),
      bookId,
      pageId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.updatePageText).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      {
        commandId: bookId,
        expectedVersion: 2,
        elementId: "50000000-0000-4000-8000-000000000001",
        title: "Opening",
        text: "First trip",
        confirmed: true,
      },
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });

  it("authenticates and rate-limits Page element layout mutations", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 2,
      layout: { x: 0.1, y: 0.2, width: 0.5, height: 0.3 },
      confirmed: true,
    };
    const response = await handler.pageLayoutPATCH(
      request(
        `/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/layout`,
        {
          method: "PATCH",
          body: input,
        },
      ),
      bookId,
      pageId,
      elementId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.updatePageLayout).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      {
        ...input,
        elementId,
      },
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });

  it("authorizes, budgets, and keeps Page element lease outcomes non-disclosing", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const leasePath = `/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/lease`;
    const body = { leaseToken: "B".repeat(42) + "A" };
    const acquired = await handler.pageElementLeasePOST(
      request(leasePath, { method: "POST", body }),
      bookId,
      pageId,
      elementId,
    );
    expect(acquired.status).toBe(200);
    expect(await acquired.json()).toEqual({
      acquired: true,
      expiresAt: "2026-12-09T03:00:00.000Z",
    });
    expect(photobooks.acquirePageElementEditLease).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      elementId,
      body,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );

    photobooks.acquirePageElementEditLease.mockResolvedValueOnce({
      acquired: false,
      expiresAt: "2026-12-09T03:00:00.000Z",
    });
    const busy = await handler.pageElementLeasePOST(
      request(leasePath, { method: "POST", body }),
      bookId,
      pageId,
      elementId,
    );
    expect(busy.status).toBe(409);
    const busyPayload = await busy.json();
    expect(busyPayload).toEqual({
      acquired: false,
      expiresAt: "2026-12-09T03:00:00.000Z",
    });
    expect(JSON.stringify(busyPayload)).not.toContain("holder");

    const renewed = await handler.pageElementLeasePATCH(
      request(leasePath, { method: "PATCH", body }),
      bookId,
      pageId,
      elementId,
    );
    expect(renewed.status).toBe(200);
    expect(await renewed.json()).toEqual({ renewed: true });
    const released = await handler.pageElementLeaseDELETE(
      request(leasePath, { method: "DELETE", body }),
      bookId,
      pageId,
      elementId,
    );
    expect(released.status).toBe(200);
    expect(await released.json()).toEqual({ released: true });

    const crossSite = await handler.pageElementLeasePOST(
      request(leasePath, {
        method: "POST",
        body,
        headers: { origin: "https://example.invalid" },
      }),
      bookId,
      pageId,
      elementId,
    );
    expect(crossSite.status).toBe(403);
    const invalidQuery = await handler.pageElementLeasePATCH(
      request(`${leasePath}?extra=1`, { method: "PATCH", body }),
      bookId,
      pageId,
      elementId,
    );
    expect(invalidQuery.status).toBe(400);
    const limited = createHandler({ allowed: false });
    const rateLimited = await limited.handler.pageElementLeaseDELETE(
      request(leasePath, { method: "DELETE", body }),
      bookId,
      pageId,
      elementId,
    );
    expect(rateLimited.status).toBe(429);
    expect(
      limited.photobooks.releasePageElementEditLease,
    ).not.toHaveBeenCalled();
  });

  it("authenticates and rate-limits Page image crop mutations", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 2,
      crop: { zoom: 1.8, x: 0.25, y: -0.5 },
      confirmed: true,
    };
    const response = await handler.pageImageCropPATCH(
      request(
        `/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/crop`,
        { method: "PATCH", body: input },
      ),
      bookId,
      pageId,
      elementId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.updatePageImageCrop).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      { ...input, elementId },
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });

  it("authenticates and rate-limits Page element rotation/layer mutations", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 4,
      rotation: 30,
      layerAction: "forward",
      confirmed: true,
    };
    const response = await handler.pageTransformPATCH(
      request(
        `/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/transform`,
        {
          method: "PATCH",
          body: input,
        },
      ),
      bookId,
      pageId,
      elementId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.updatePageTransform).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      {
        ...input,
        elementId,
      },
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });

  it("authenticates and rate-limits Page layer lock/visibility mutations", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 4,
      hidden: true,
      locked: true,
      confirmed: true,
    };
    const response = await handler.pageElementStatePATCH(
      request(
        `/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/state`,
        {
          method: "PATCH",
          body: input,
        },
      ),
      bookId,
      pageId,
      elementId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.updatePageElementState).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      {
        ...input,
        elementId,
      },
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });

  it("authenticates and rate-limits Page sticker creation", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 4,
      elementId,
      emoji: "❤️",
      confirmed: true,
    };
    const response = await handler.pageStickerPOST(
      request(`/api/photobooks/${bookId}/pages/${pageId}/stickers`, {
        method: "POST",
        body: input,
      }),
      bookId,
      pageId,
    );
    expect(response.status).toBe(201);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.addPageSticker).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });

  it("authenticates and rate-limits freeform Page text element creation", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 4,
      elementId: "50000000-0000-4000-8000-000000000001",
      text: "Our first trip",
      confirmed: true,
    };
    const response = await handler.pageTextElementPOST(
      request(`/api/photobooks/${bookId}/pages/${pageId}/text-elements`, {
        method: "POST",
        body: input,
      }),
      bookId,
      pageId,
    );
    expect(response.status).toBe(201);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.addPageTextElement).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });

  it("authenticates and rate-limits basic Page shape creation", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 4,
      elementId: "50000000-0000-4000-8000-000000000001",
      shape: "rectangle",
      fillColor: "#aabbcc",
      borderColor: "#112233",
      borderWidth: 2,
      opacity: 0.8,
      confirmed: true,
    };
    const response = await handler.pageShapePOST(
      request(`/api/photobooks/${bookId}/pages/${pageId}/shapes`, {
        method: "POST",
        body: input,
      }),
      bookId,
      pageId,
    );
    expect(response.status).toBe(201);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.addPageShape).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });

  it("authorizes image appearance through same-origin authenticated edit budgets", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 4,
      borderColor: "#aabbcc",
      borderWidth: 2,
      opacity: 0,
      confirmed: true,
      leaseToken: "A".repeat(43),
    };
    const path = `/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/image-style`;
    const { handler, photobooks, budgets } = createHandler();
    const response = await handler.pageImageStylePATCH(
      request(path, { method: "PATCH", body: input }),
      bookId,
      pageId,
      elementId,
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toContain("no-store");
    expect(photobooks.setPageImageStyle).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      elementId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
    for (const [options, headers, expected] of [
      [{ authenticated: false }, {}, 401],
      [{ allowed: false }, {}, 429],
      [{}, { origin: "https://external.example" }, 403],
    ] as const) {
      const denied = createHandler(options);
      expect(
        (
          await denied.handler.pageImageStylePATCH(
            request(path, { method: "PATCH", body: input, headers }),
            bookId,
            pageId,
            elementId,
          )
        ).status,
      ).toBe(expected);
      expect(denied.photobooks.setPageImageStyle).not.toHaveBeenCalled();
    }
    expect(
      (
        await handler.pageImageStylePATCH(
          request(path + "?extra=1", { method: "PATCH", body: input }),
          bookId,
          pageId,
          elementId,
        )
      ).status,
    ).toBe(400);
  });

  it("authorizes copy history with same-origin, edit budget and bounded input", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const path =
      "/api/photobooks/" +
      bookId +
      "/pages/" +
      pageId +
      "/elements/copy-presence";
    const input = {
      commandId: bookId,
      copyCommandId: pageId,
      expectedVersion: 3,
      expectedHistoryVersion: 2,
      isPresent: true,
      confirmed: true,
      leaseToken: "L".repeat(43),
    };
    expect(
      (
        await handler.pageCopyPresencePATCH(
          request(path, { method: "PATCH", body: input }),
          bookId,
          pageId,
        )
      ).status,
    ).toBe(200);
    expect(photobooks.setCopyPresence).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
    for (const [options, headers, expected] of [
      [{ authenticated: false }, {}, 401],
      [{ allowed: false }, {}, 429],
      [{}, { origin: "https://external.example" }, 403],
    ] as const) {
      const denied = createHandler(options);
      expect(
        (
          await denied.handler.pageCopyPresencePATCH(
            request(path, { method: "PATCH", body: input, headers }),
            bookId,
            pageId,
          )
        ).status,
      ).toBe(expected);
      expect(denied.photobooks.setCopyPresence).not.toHaveBeenCalled();
    }
    photobooks.setCopyPresence.mockClear();
    expect(
      (
        await handler.pageCopyPresencePATCH(
          request(path + "?extra=1", { method: "PATCH", body: input }),
          bookId,
          pageId,
        )
      ).status,
    ).toBe(400);
    expect(
      (
        await handler.pageCopyPresencePATCH(
          request(path, {
            method: "PATCH",
            body: { ...input, extra: "x".repeat(20_001) },
          }),
          bookId,
          pageId,
        )
      ).status,
    ).toBe(400);
    expect(photobooks.setCopyPresence).not.toHaveBeenCalled();
  });

  it("authorizes canvas copy with same-origin, edit budget and bounded input", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const path =
      "/api/photobooks/" + bookId + "/pages/" + pageId + "/elements/copy";
    const input = {
      commandId: bookId,
      sourceBookId: bookId,
      sourcePageId: pageId,
      sourceElementId: bookId,
      elementId: pageId,
      expectedVersion: 1,
      expectedSourceVersion: 2,
      confirmed: true,
    };
    expect(
      (
        await handler.pageElementCopyPOST(
          request(path, { method: "POST", body: input }),
          bookId,
          pageId,
        )
      ).status,
    ).toBe(200);
    expect(photobooks.copyPageCanvasElement).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
    for (const [options, headers, expected] of [
      [{ authenticated: false }, {}, 401],
      [{ allowed: false }, {}, 429],
      [{}, { origin: "https://external.example" }, 403],
    ] as const) {
      const denied = createHandler(options);
      expect(
        (
          await denied.handler.pageElementCopyPOST(
            request(path, { method: "POST", body: input, headers }),
            bookId,
            pageId,
          )
        ).status,
      ).toBe(expected);
      expect(denied.photobooks.copyPageCanvasElement).not.toHaveBeenCalled();
    }
    photobooks.copyPageCanvasElement.mockClear();
    expect(
      (
        await handler.pageElementCopyPOST(
          request(path + "?extra=1", { method: "POST", body: input }),
          bookId,
          pageId,
        )
      ).status,
    ).toBe(400);
    expect(
      (
        await handler.pageElementCopyPOST(
          request(path, {
            method: "POST",
            body: { ...input, extra: "x".repeat(20_001) },
          }),
          bookId,
          pageId,
        )
      ).status,
    ).toBe(400);
    expect(photobooks.copyPageCanvasElement).not.toHaveBeenCalled();
  });

  it("authenticates and rate-limits updates to a selected Page shape", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 4,
      fillColor: "#010203",
      borderColor: "#aabbcc",
      borderWidth: 2,
      opacity: 0.6,
      confirmed: true,
    };
    const response = await handler.pageShapeStylePATCH(
      request(
        `/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/style`,
        { method: "PATCH", body: input },
      ),
      bookId,
      pageId,
      elementId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.setPageShapeStyle).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      elementId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });

  it("authenticates and rate-limits solid Page background updates", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 4,
      color: "#fefaf2",
      confirmed: true,
    };
    const response = await handler.pageBackgroundPATCH(
      request(`/api/photobooks/${bookId}/pages/${pageId}/background`, {
        method: "PATCH",
        body: input,
      }),
      bookId,
      pageId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.setPageBackground).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });

  it("authenticates and rate-limits canvas layer deletion and restoration", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const deletion = {
      commandId: "60000000-0000-4000-8000-000000000001",
      expectedVersion: 4,
      confirmed: true,
    };
    const response = await handler.pageCanvasElementDELETE(
      request(
        `/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}`,
        { method: "DELETE", body: deletion },
      ),
      bookId,
      pageId,
      elementId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({
      pageId,
      commandId: deletion.commandId,
    });
    expect(photobooks.deletePageCanvasElement).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      elementId,
      deletion,
    );
    const restoration = {
      commandId: "70000000-0000-4000-8000-000000000001",
      expectedVersion: 5,
      deleteCommandId: deletion.commandId,
      confirmed: true,
    };
    const restored = await handler.pageCanvasElementRestorePOST(
      request(`/api/photobooks/${bookId}/pages/${pageId}/elements/restore`, {
        method: "POST",
        body: restoration,
      }),
      bookId,
      pageId,
    );
    expect(restored.status).toBe(200);
    expect(await restored.json()).toEqual({ pageId });
    expect(photobooks.restorePageCanvasElement).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      restoration,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledTimes(2);
  });

  it("authenticates and rate-limits freeform Page text edits", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 4,
      text: "Our first journey",
      confirmed: true,
    };
    const response = await handler.pageCanvasTextPATCH(
      request(
        `/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/text`,
        {
          method: "PATCH",
          body: input,
        },
      ),
      bookId,
      pageId,
      elementId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.editPageCanvasText).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      elementId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });

  it("authenticates and rate-limits canvas typography edits", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 4,
      fontFamily: "Georgia",
      fontSize: 24,
      color: "#AABBCC",
      textAlign: "center",
      confirmed: true,
    };
    const response = await handler.pageCanvasTypographyPATCH(
      request(
        `/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/typography`,
        {
          method: "PATCH",
          body: input,
        },
      ),
      bookId,
      pageId,
      elementId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.editPageCanvasTypography).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      elementId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );
  });

  it("uses the edit budget and authenticates Page access override mutations", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const pageId = "40000000-0000-4000-8000-000000000001";
    const input = {
      commandId: bookId,
      expectedVersion: 4,
      accessMode: "private",
      confirmed: true,
    };
    const response = await handler.pageAccessPATCH(
      request(`/api/photobooks/${bookId}/pages/${pageId}/access`, {
        method: "PATCH",
        body: input,
      }),
      bookId,
      pageId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ pageId });
    expect(photobooks.setPageAccessMode).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      pageId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );

    const limited = createHandler({ allowed: false });
    const denied = await limited.handler.pageAccessPATCH(
      request(`/api/photobooks/${bookId}/pages/${pageId}/access`, {
        method: "PATCH",
        body: input,
      }),
      bookId,
      pageId,
    );
    expect(denied.status).toBe(429);
    expect(limited.photobooks.setPageAccessMode).not.toHaveBeenCalled();
  });

  it("creates Pages through the authenticated same-origin edit budget", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const input = { commandId: bookId, expectedBookVersion: "4" };
    const response = await handler.pagesPOST(
      request(`/api/photobooks/${bookId}/pages`, {
        method: "POST",
        body: input,
      }),
      bookId,
    );
    expect(response.status).toBe(201);
    expect(await response.json()).toEqual({
      pageId: "40000000-0000-4000-8000-000000000001",
    });
    expect(photobooks.createPage).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );

    const templateInput = {
      commandId: "50000000-0000-4000-8000-000000000001",
      expectedBookVersion: "5",
      templateId: "one-hero-photo",
    };
    const templateResponse = await handler.pagesPOST(
      request(`/api/photobooks/${bookId}/pages`, {
        method: "POST",
        body: templateInput,
      }),
      bookId,
    );
    expect(templateResponse.status).toBe(201);
    expect(photobooks.createPage).toHaveBeenLastCalledWith(
      "A".repeat(43),
      bookId,
      templateInput,
    );

    const crossSite = await handler.pagesPOST(
      request(`/api/photobooks/${bookId}/pages`, {
        method: "POST",
        body: input,
        headers: { origin: "https://example.invalid" },
      }),
      bookId,
    );
    expect(crossSite.status).toBe(403);
    expect(photobooks.createPage).toHaveBeenCalledTimes(2);
  });

  it("reorders Pages only through the authenticated same-origin edit route", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const input = {
      commandId: bookId,
      expectedBookVersion: "4",
      pages: [{ id: bookId, version: 2 }],
    };
    const response = await handler.pagesReorderPOST(
      request(`/api/photobooks/${bookId}/pages/reorder`, {
        method: "POST",
        body: input,
      }),
      bookId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ reordered: true });
    expect(photobooks.reorderPages).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );

    const crossSite = await handler.pagesReorderPOST(
      request(`/api/photobooks/${bookId}/pages/reorder`, {
        method: "POST",
        body: input,
        headers: { origin: "https://example.invalid" },
      }),
      bookId,
    );
    expect(crossSite.status).toBe(403);
    expect(photobooks.reorderPages).toHaveBeenCalledTimes(1);
  });
  it("deletes and restores Pages only through authenticated same-origin edit routes", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const input = {
      commandId: bookId,
      expectedBookVersion: "4",
      expectedPageVersion: 2,
      confirmed: true,
    };
    const removed = await handler.pageDELETE(
      request(`/api/photobooks/${bookId}/pages/${bookId}`, {
        method: "DELETE",
        body: input,
      }),
      bookId,
      bookId,
    );
    expect(removed.status).toBe(200);
    expect(await removed.json()).toEqual({ deleted: true });
    expect(photobooks.deletePage).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      bookId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );

    const restored = await handler.pageRestorePOST(
      request(`/api/photobooks/${bookId}/pages/${bookId}/restore`, {
        method: "POST",
        body: input,
      }),
      bookId,
      bookId,
    );
    expect(restored.status).toBe(200);
    expect(await restored.json()).toEqual({ restored: true });
    expect(photobooks.restorePage).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      bookId,
      input,
    );
  });
  it("routes archive, Trash, and restore through authenticated same-origin edit authorization", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const input = {
      commandId: bookId,
      expectedVersion: "5",
      action: "trash",
      confirmed: true,
    };
    const response = await handler.lifecyclePOST(
      request(`/api/photobooks/${bookId}/lifecycle`, {
        method: "POST",
        body: input,
      }),
      bookId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ bookId, action: "trash" });
    expect(photobooks.transitionLifecycle).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );

    const crossSite = await handler.lifecyclePOST(
      request(`/api/photobooks/${bookId}/lifecycle`, {
        method: "POST",
        body: input,
        headers: { origin: "https://example.invalid" },
      }),
      bookId,
    );
    expect(crossSite.status).toBe(403);
    expect(photobooks.transitionLifecycle).toHaveBeenCalledTimes(1);

    const invalid = await handler.lifecyclePOST(
      request(`/api/photobooks/${bookId}/lifecycle?redirect=1`, {
        method: "POST",
        body: input,
      }),
      bookId,
    );
    expect(invalid.status).toBe(400);
    expect(photobooks.transitionLifecycle).toHaveBeenCalledTimes(1);

    const limited = createHandler({ allowed: false });
    const denied = await limited.handler.lifecyclePOST(
      request(`/api/photobooks/${bookId}/lifecycle`, {
        method: "POST",
        body: input,
      }),
      bookId,
    );
    expect(denied.status).toBe(429);
    expect(limited.photobooks.transitionLifecycle).not.toHaveBeenCalled();
  });
  it("authenticates Draft revision history, preview and restore", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const revisionId = "30000000-0000-4000-8000-000000000001";
    const base = `/api/photobooks/${bookId}/history/revisions`;
    const listed = await handler.draftRevisionHistoryGET(
      request(base + "?before=2"),
      bookId,
    );
    expect(listed.status).toBe(200);
    expect(await listed.json()).toMatchObject({
      revisions: [expect.objectContaining({ revision_number: "2" })],
      nextBefore: null,
    });
    expect(photobooks.draftRevisionHistory).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      "2",
    );

    const invalidQuery = await handler.draftRevisionHistoryGET(
      request(base + "?before=2&owner=me"),
      bookId,
    );
    expect(invalidQuery.status).toBe(400);

    const preview = await handler.draftRevisionGET(
      request(`${base}/${revisionId}`),
      bookId,
      revisionId,
    );
    expect(preview.status).toBe(200);
    expect(await preview.json()).toEqual({
      revision: { id: bookId, title: "Saved Draft" },
    });

    const input = { commandId: bookId, expectedVersion: 7, confirmed: true };
    const restored = await handler.draftRevisionRestorePOST(
      request(`${base}/${revisionId}`, { method: "POST", body: input }),
      bookId,
      revisionId,
    );
    expect(restored.status).toBe(200);
    expect(await restored.json()).toEqual({ revisionId: bookId });
    expect(photobooks.restoreDraftRevision).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      revisionId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );

    const crossSite = await handler.draftRevisionRestorePOST(
      request(`${base}/${revisionId}`, {
        method: "POST",
        body: input,
        headers: { origin: "https://example.invalid" },
      }),
      bookId,
      revisionId,
    );
    expect(crossSite.status).toBe(403);
    expect(photobooks.restoreDraftRevision).toHaveBeenCalledTimes(1);

    const limited = createHandler({ allowed: false });
    const rateLimited = await limited.handler.draftRevisionHistoryGET(
      request(base),
      bookId,
    );
    expect(rateLimited.status).toBe(429);
    expect(limited.photobooks.draftRevisionHistory).not.toHaveBeenCalled();

    const anonymous = createHandler({ authenticated: false });
    const unauthenticated = await anonymous.handler.draftRevisionGET(
      request(`${base}/${revisionId}`),
      bookId,
      revisionId,
    );
    expect(unauthenticated.status).toBe(401);
    expect(anonymous.photobooks.draftRevisionPreview).not.toHaveBeenCalled();
  });
  it("routes confirmed publication restore through same-origin edit authorization and budget", async () => {
    const { handler, photobooks, budgets } = createHandler();
    const publicationId = "30000000-0000-4000-8000-000000000001";
    const input = { commandId: bookId, expectedVersion: 5, confirmed: true };
    const path = "/api/photobooks/" + bookId + "/history/" + publicationId;
    const response = await handler.publicationRestorePOST(
      request(path, { method: "POST", body: input }),
      bookId,
      publicationId,
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ revisionId: bookId });
    expect(photobooks.restorePublication).toHaveBeenCalledWith(
      "A".repeat(43),
      bookId,
      publicationId,
      input,
    );
    expect(budgets.consumeRequest).toHaveBeenCalledWith(
      "A".repeat(43),
      "photobook_edit",
    );

    const crossSite = await handler.publicationRestorePOST(
      request(path, {
        method: "POST",
        body: input,
        headers: { origin: "https://example.invalid" },
      }),
      bookId,
      publicationId,
    );
    expect(crossSite.status).toBe(403);
    expect(photobooks.restorePublication).toHaveBeenCalledTimes(1);

    const invalid = await handler.publicationRestorePOST(
      request(path + "?next=1", { method: "POST", body: input }),
      bookId,
      publicationId,
    );
    expect(invalid.status).toBe(400);
    expect(photobooks.restorePublication).toHaveBeenCalledTimes(1);

    const limited = createHandler({ allowed: false });
    const denied = await limited.handler.publicationRestorePOST(
      request(path, { method: "POST", body: input }),
      bookId,
      publicationId,
    );
    expect(denied.status).toBe(429);
    expect(limited.photobooks.restorePublication).not.toHaveBeenCalled();
  });
});
