import { describe, expect, it, vi } from "vitest";
import { NextRequest } from "next/server";
import { coupleCalendarHttpHandler } from "./couple-calendar-http.server";

const session = "10000000-0000-4000-8000-000000000001:" + "A".repeat(43);
const origin = "http://127.0.0.1:3100";
const event = { id: "20000000-0000-4000-8000-000000000001" };

function setup(options?: { authenticated?: boolean; allowed?: boolean }) {
  const sessions = {
    actor: vi.fn(async () =>
      options?.authenticated === false ? null : "actor",
    ),
  };
  const budgets = {
    consumeRequest: vi.fn(async () => ({
      allowed: options?.allowed !== false,
      retry_after: 25,
    })),
  };
  const calendar = {
    create: vi.fn(async () => event),
    list: vi.fn(async () => [event]),
  };
  return {
    handler: coupleCalendarHttpHandler({
      origin,
      sessions: sessions as never,
      budgets: budgets as never,
      calendar: calendar as never,
    }),
    calendar,
    budgets,
  };
}

function request(path: string, method = "GET", body?: unknown) {
  const headers = new Headers({ origin, cookie: `ourspace_session=${session}` });
  if (body !== undefined) headers.set("content-type", "application/json");
  return new NextRequest(`http://127.0.0.1:3100${path}`, {
    method,
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
}

describe("M05 calendar HTTP boundary", () => {
  it("requires an authenticated session before reading private events", async () => {
    const { handler, calendar } = setup({ authenticated: false });
    const response = await handler.GET(
      new NextRequest(
        "http://127.0.0.1:3100/api/calendar/events?from=2026-01-01&through=2026-01-31",
      ),
    );
    expect(response.status).toBe(401);
    expect(calendar.list).not.toHaveBeenCalled();
  });

  it("rejects cross-site creates before touching the Event service", async () => {
    const { handler, calendar } = setup();
    const response = await handler.POST(
      new NextRequest("http://127.0.0.1:3100/api/calendar/events", {
        method: "POST",
        headers: {
          origin: "https://outside.example",
          "sec-fetch-site": "cross-site",
          cookie: `ourspace_session=${session}`,
        },
        body: "{}",
      }),
    );
    expect(response.status).toBe(403);
    expect(calendar.create).not.toHaveBeenCalled();
  });

  it("lists events only for an explicit bounded range and sets no-store", async () => {
    const { handler, calendar } = setup();
    const response = await handler.GET(
      request("/api/calendar/events?from=2026-01-01&through=2026-01-31"),
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toBe("no-store");
    expect(await response.json()).toEqual({ events: [event] });
    expect(calendar.list).toHaveBeenCalledWith(
      "A".repeat(43),
      "2026-01-01",
      "2026-01-31",
    );
  });

  it("rate limits reads and forwards a valid authenticated create", async () => {
    const limited = setup({ allowed: false });
    const limitedResponse = await limited.handler.GET(
      request("/api/calendar/events?from=2026-01-01&through=2026-01-31"),
    );
    expect(limitedResponse.status).toBe(429);
    expect(limitedResponse.headers.get("retry-after")).toBe("25");
    expect(limited.calendar.list).not.toHaveBeenCalled();

    const strict = setup();
    const payload = {
      commandId: "30000000-0000-4000-8000-000000000002",
      title: "Dinner",
      category: "couple_date",
      timing: { kind: "all_day", startDate: "2026-01-15" },
    };
    const response = await strict.handler.POST(
      request("/api/calendar/events", "POST", payload),
    );
    expect(response.status).toBe(201);
    expect(strict.calendar.create).toHaveBeenCalledWith("A".repeat(43), payload);
    expect(response.headers.get("cache-control")).toBe("no-store");
  });

  it("rejects malformed and duplicate range parameters", async () => {
    const { handler, calendar } = setup();
    const malformed = await handler.GET(
      request("/api/calendar/events?from=2026-01-01&through=2026-01-31&extra=1"),
    );
    expect(malformed.status).toBe(400);
    expect(calendar.list).not.toHaveBeenCalled();
  });
});
