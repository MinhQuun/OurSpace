import { describe, expect, it, vi } from "vitest";
import { ElementEditLeaseClient } from "./element-edit-lease";

const bookId = "20000000-0000-4000-8000-000000000001";
const pageId = "40000000-0000-4000-8000-000000000001";
const elementId = "50000000-0000-4000-8000-000000000001";
const expiresAt = "2026-12-09T04:00:00.000Z";

function reply(status: number, body: unknown) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

describe("ElementEditLeaseClient", () => {
  it("uses independent random in-memory tokens and the authenticated element route", async () => {
    const request = vi
      .fn<typeof fetch>()
      .mockImplementation(async () =>
        reply(200, { acquired: true, expiresAt }),
      );
    const first = new ElementEditLeaseClient(
      bookId,
      pageId,
      elementId,
      request as typeof fetch,
    );
    const second = new ElementEditLeaseClient(
      bookId,
      pageId,
      elementId,
      request as typeof fetch,
    );
    await expect(first.acquire()).resolves.toEqual({
      kind: "acquired",
      expiresAt,
    });
    await expect(second.acquire()).resolves.toEqual({
      kind: "acquired",
      expiresAt,
    });
    await expect(first.acquire()).resolves.toEqual({
      kind: "acquired",
      expiresAt,
    });
    expect(request).toHaveBeenCalledTimes(2);
    const [url, options] = request.mock.calls[0];
    expect(url).toBe(
      `/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/lease`,
    );
    expect(options).toMatchObject({
      method: "POST",
      credentials: "same-origin",
      cache: "no-store",
    });
    const firstToken = JSON.parse(String(options?.body)).leaseToken as string;
    expect(firstToken).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(first.heldToken).toBe(firstToken);
    expect(second.heldToken).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(second.heldToken).not.toBe(firstToken);
    expect(Object.keys(JSON.parse(String(options?.body)))).toEqual([
      "leaseToken",
    ]);
  });

  it("keeps a busy holder private and reports revoked renewal without a usable token", async () => {
    const request = vi
      .fn()
      .mockResolvedValueOnce(reply(409, { acquired: false, expiresAt }))
      .mockResolvedValueOnce(reply(200, { acquired: true, expiresAt }))
      .mockResolvedValueOnce(reply(403, { error: "denied" }))
      .mockResolvedValueOnce(reply(403, { error: "denied" }));
    const lease = new ElementEditLeaseClient(
      bookId,
      pageId,
      elementId,
      request as typeof fetch,
    );
    expect(await lease.acquire()).toEqual({ kind: "busy", expiresAt });
    expect(lease.heldToken).toBeNull();
    expect(await lease.acquire()).toEqual({ kind: "acquired", expiresAt });
    expect(await lease.renew()).toBe(false);
    expect(lease.heldToken).toBeNull();
    expect(await lease.release()).toBe(false);
    expect(request).toHaveBeenCalledTimes(4);
  });

  it("releases only a held lease once and denies a later unauthorized acquisition", async () => {
    const request = vi
      .fn()
      .mockResolvedValueOnce(reply(200, { acquired: true, expiresAt }))
      .mockResolvedValueOnce(reply(200, { released: true }))
      .mockResolvedValueOnce(reply(403, { error: "denied" }));
    const lease = new ElementEditLeaseClient(
      bookId,
      pageId,
      elementId,
      request as typeof fetch,
    );
    expect(await lease.acquire()).toEqual({ kind: "acquired", expiresAt });
    expect(await lease.release()).toBe(true);
    expect(await lease.release()).toBe(false);
    expect(await lease.acquire()).toEqual({ kind: "denied" });
    expect(lease.heldToken).toBeNull();
    expect(
      request.mock.calls.map((call) => (call[1] as RequestInit).method),
    ).toEqual(["POST", "DELETE", "POST"]);
  });

  it("attempts cleanup after renewal loses local lease state", async () => {
    const request = vi
      .fn()
      .mockResolvedValueOnce(reply(200, { acquired: true, expiresAt }))
      .mockResolvedValueOnce(reply(503, { error: "temporarily_unavailable" }))
      .mockResolvedValueOnce(reply(200, { released: true }));
    const lease = new ElementEditLeaseClient(
      bookId,
      pageId,
      elementId,
      request as typeof fetch,
    );
    await expect(lease.acquire()).resolves.toEqual({
      kind: "acquired",
      expiresAt,
    });
    await expect(lease.renew()).rejects.toThrow(
      "Element lease renewal failed (503)",
    );
    expect(lease.heldToken).toBeNull();
    await expect(lease.release()).resolves.toBe(true);
    expect(
      request.mock.calls.map((call) => (call[1] as RequestInit).method),
    ).toEqual(["POST", "PATCH", "DELETE"]);
  });

  it("releases once and cleans up an acquisition cancelled before its response", async () => {
    let finishAcquire: (response: Response) => void = () => undefined;
    const request = vi
      .fn()
      .mockImplementationOnce(
        () =>
          new Promise<Response>((resolve) => {
            finishAcquire = resolve;
          }),
      )
      .mockResolvedValueOnce(reply(200, { released: true }));
    const lease = new ElementEditLeaseClient(
      bookId,
      pageId,
      elementId,
      request as typeof fetch,
    );
    const acquiring = lease.acquire();
    expect(await lease.release()).toBe(false);
    finishAcquire(reply(200, { acquired: true, expiresAt }));
    expect(await acquiring).toEqual({ kind: "cancelled" });
    expect(lease.heldToken).toBeNull();
    expect(
      request.mock.calls.map((call) => (call[1] as RequestInit).method),
    ).toEqual(["POST", "DELETE"]);
  });
});
