import { describe, expect, it, vi } from "vitest";
import { NextRequest } from "next/server";
import { CoupleCalendarService } from "@/modules/couple-calendar/service.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";
import { coupleCalendarHttpHandler } from "./couple-calendar-http.server";

vi.mock("server-only", () => ({}));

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
    detail: vi.fn(async () => ({ ...event, attendees: [] })),
    mediaAttachments: vi.fn(async () => ({ attachments: [] })),
    diaryReferences: vi.fn(async () => ({ links: [], entries: [] })),
    respond: vi.fn(async () => ({ response: "maybe" })),
    sourceSchedule: vi.fn(async () => ({ review: { state: "linked" } })),
    syncSourceSchedule: vi.fn(async () => ({
      state: "conflict",
      outcome: "conflict",
      version: 2,
      eventVersion: 1,
    })),
    linkSource: vi.fn(async () => ({ linkId: event.id, version: 1 })),
    unlinkSource: vi.fn(async () => ({ version: 2 })),
    anniversaries: vi.fn(async () => []),
    createAnniversary: vi.fn(async () => event),
    anniversaryDetail: vi.fn(async () => event),
    setAnniversaryReminders: vi.fn(async () => ({ saved: true })),
    updateAnniversaryOriginalDate: vi.fn(async () => ({ version: 2 })),
    setOccurrenceException: vi.fn(async () => ({ saved: true })),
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
  const headers = new Headers({
    origin,
    cookie: `ourspace_session=${session}`,
  });
  if (body !== undefined) headers.set("content-type", "application/json");
  return new NextRequest(`http://127.0.0.1:3100${path}`, {
    method,
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
}

describe("M05 calendar HTTP boundary", () => {
  it.each([
    ["conflict", 409], ["denied", 403], ["invalid_input", 400], ["unavailable", 503],
  ] as const)("maps preferences failure %s", async (reason, status) => {
    const { handler, calendar } = setup();
    const service = new CoupleCalendarService({
      query: vi.fn().mockRejectedValue(new DatabaseUnavailableError(reason)),
    } as never);
    Object.assign(calendar, { calendarPreferences: service.calendarPreferences.bind(service) });
    const response = await handler.CALENDAR_PREFERENCES(request("/api/calendar/preferences", "PATCH", {
      commandId: event.id, version: 1, weekStart: "monday", defaultView: "month",
      showPersonal: true, showShared: true, showCounter: true, defaultReminderOffsets: [],
    }));
    expect(response.status).toBe(status);
    expect(await response.json()).toMatchObject({ error: reason });
  });

  it("serves Event media only through the authenticated no-store boundary", async () => {
    const { handler, calendar } = setup();
    const response = await handler.GET_MEDIA_ATTACHMENTS(
      request(`/api/calendar/events/${event.id}/media`),
      event.id,
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toBe("no-store");
    expect(calendar.mediaAttachments).toHaveBeenCalledWith("A".repeat(43), event.id);

    const denied = setup({ authenticated: false });
    expect((await denied.handler.GET_MEDIA_ATTACHMENTS(request(`/api/calendar/events/${event.id}/media`), event.id)).status).toBe(401);
    expect(denied.calendar.mediaAttachments).not.toHaveBeenCalled();
  });

  it("serves Diary references only through the authenticated no-store boundary", async () => {
    const { handler, calendar } = setup();
    const response = await handler.GET_DIARY_REFERENCES(
      request(`/api/calendar/events/${event.id}/diary-references`),
      event.id,
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toBe("no-store");
    expect(calendar.diaryReferences).toHaveBeenCalledWith("A".repeat(43), event.id);

    const denied = setup({ authenticated: false });
    expect((await denied.handler.GET_DIARY_REFERENCES(request(`/api/calendar/events/${event.id}/diary-references`), event.id)).status).toBe(401);
    expect(denied.calendar.diaryReferences).not.toHaveBeenCalled();
  });

  it("serves Anniversary date sources through authenticated no-store requests", async () => {
    const { handler, calendar } = setup();
    const listed = await handler.GET_ANNIVERSARIES(
      request("/api/calendar/anniversaries"),
    );
    expect(listed.status).toBe(200);
    expect(listed.headers.get("cache-control")).toBe("no-store");
    expect(calendar.anniversaries).toHaveBeenCalledWith("A".repeat(43));
    const created = await handler.POST_ANNIVERSARY(
      request("/api/calendar/anniversaries", "POST", {
        commandId: "30000000-0000-4000-8000-000000000001",
        name: "Together",
        type: "relationship",
        originalDate: "2024-02-29",
        referenceTimezone: "UTC",
        yearly: true,
        feb29Policy: "feb_28",
        counterMode: "elapsed",
      }),
    );
    expect(created.status).toBe(201);
    expect(calendar.createAnniversary).toHaveBeenCalledWith(
      "A".repeat(43),
      expect.objectContaining({ originalDate: "2024-02-29" }),
    );
    const detailed = await handler.GET_ANNIVERSARY(
      request(`/api/calendar/anniversaries/${event.id}`),
      event.id,
    );
    expect(detailed.status).toBe(200);
    const edited = await handler.PATCH_ANNIVERSARY(
      request(`/api/calendar/anniversaries/${event.id}`, "PATCH", {
        commandId: "30000000-0000-4000-8000-000000000002",
        expectedVersion: 1,
        originalDate: "2024-03-01",
      }),
      event.id,
    );
    expect(edited.status).toBe(200);
    expect(calendar.updateAnniversaryOriginalDate).toHaveBeenCalledWith(
      "A".repeat(43),
      event.id,
      expect.objectContaining({ originalDate: "2024-03-01" }),
    );
  });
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
    expect(strict.calendar.create).toHaveBeenCalledWith(
      "A".repeat(43),
      payload,
    );
    expect(response.headers.get("cache-control")).toBe("no-store");
  });

  it("reads private detail through the session and submits only the actor response", async () => {
    const { handler, calendar, budgets } = setup();
    const detail = await handler.GET_DETAIL(
      request(`/api/calendar/events/${event.id}`),
      event.id,
    );
    expect(detail.status).toBe(200);
    expect(detail.headers.get("cache-control")).toBe("no-store");
    expect(calendar.detail).toHaveBeenCalledWith("A".repeat(43), event.id);
    const response = await handler.PATCH_ATTENDANCE(
      request(`/api/calendar/events/${event.id}/attendance`, "PATCH", {
        response: "maybe",
      }),
      event.id,
    );
    expect(response.status).toBe(200);
    expect(calendar.respond).toHaveBeenCalledWith(
      "A".repeat(43),
      event.id,
      "maybe",
    );
    expect(budgets.consumeRequest).toHaveBeenLastCalledWith(
      "A".repeat(43),
      "calendar_event_respond",
    );
  });

  it("writes one explicit occurrence exception through the active session", async () => {
    const { handler, calendar, budgets } = setup();
    const payload = {
      commandId: "30000000-0000-4000-8000-000000000009",
      scope: "this_occurrence",
      originalDate: "2026-06-13",
      overrideStartDate: "2026-06-14",
      cancelled: false,
    };
    const response = await handler.POST_OCCURRENCE_EXCEPTION(
      request(`/api/calendar/events/${event.id}/occurrences`, "POST", payload),
      event.id,
    );
    expect(response.status).toBe(200);
    expect(calendar.setOccurrenceException).toHaveBeenCalledWith("A".repeat(43), event.id, payload);
    expect(budgets.consumeRequest).toHaveBeenLastCalledWith("A".repeat(43), "calendar_event_create");
    const unsupportedScope = await handler.POST_OCCURRENCE_EXCEPTION(
      request(`/api/calendar/events/${event.id}/occurrences`, "POST", { ...payload, scope: "entire_series" }),
      event.id,
    );
    expect(unsupportedScope.status).toBe(400);
    const wholeSeriesCancellation = await handler.POST_OCCURRENCE_EXCEPTION(
      request(`/api/calendar/events/${event.id}/occurrences`, "POST", {
        ...payload,
        scope: "entire_series",
        cancelled: true,
        overrideStartDate: undefined,
      }),
      event.id,
    );
    expect(wholeSeriesCancellation.status).toBe(200);
  });

  it("rejects attempts to choose another respondent", async () => {
    const { handler, calendar } = setup();
    const response = await handler.PATCH_ATTENDANCE(
      request(`/api/calendar/events/${event.id}/attendance`, "PATCH", {
        response: "going",
        participantId: "someone-else",
      }),
      event.id,
    );
    expect(response.status).toBe(400);
    expect(calendar.respond).not.toHaveBeenCalled();
  });

  it("rejects cross-site attendance writes and rate-limits them", async () => {
    const { handler, calendar } = setup();
    const response = await handler.PATCH_ATTENDANCE(
      new NextRequest(`${origin}/api/calendar/events/${event.id}/attendance`, {
        method: "PATCH",
        headers: {
          origin: "https://outside.example",
          cookie: `ourspace_session=${session}`,
        },
      }),
      event.id,
    );
    expect(response.status).toBe(403);
    expect(calendar.respond).not.toHaveBeenCalled();
    const limited = setup({ allowed: false });
    const throttled = await limited.handler.PATCH_ATTENDANCE(
      request(`/api/calendar/events/${event.id}/attendance`, "PATCH", {
        response: "going",
      }),
      event.id,
    );
    expect(throttled.status).toBe(429);
    expect(throttled.headers.get("retry-after")).toBe("25");
    expect(limited.calendar.respond).not.toHaveBeenCalled();
  });

  it("serves source schedule reviews and conflict resolution through authenticated no-store routes", async () => {
    const { handler, calendar, budgets } = setup();
    const linkId = "40000000-0000-4000-8000-000000000009";
    const reviewed = await handler.GET_SOURCE_LINK(
      request(`/api/calendar/events/${event.id}/sources/${linkId}`),
      event.id,
      linkId,
    );
    expect(reviewed.status).toBe(200);
    expect(reviewed.headers.get("cache-control")).toBe("no-store");
    expect(calendar.sourceSchedule).toHaveBeenCalledWith("A".repeat(43), event.id, linkId);

    const payload = {
      commandId: "30000000-0000-4000-8000-000000000002",
      action: "apply",
      eventVersion: 1,
      linkVersion: 2,
      sourceVersion: 1,
    };
    const synced = await handler.PATCH_SOURCE_LINK(
      request(`/api/calendar/events/${event.id}/sources/${linkId}`, "PATCH", payload),
      event.id,
      linkId,
    );
    expect(synced.status).toBe(200);
    expect(synced.headers.get("cache-control")).toBe("no-store");
    expect(calendar.syncSourceSchedule).toHaveBeenCalledWith(
      "A".repeat(43),
      event.id,
      linkId,
      payload,
    );
    expect(budgets.consumeRequest).toHaveBeenLastCalledWith("A".repeat(43), "calendar_event_create");

    const denied = setup({ authenticated: false });
    expect((await denied.handler.GET_SOURCE_LINK(
      request(`/api/calendar/events/${event.id}/sources/${linkId}`),
      event.id,
      linkId,
    )).status).toBe(401);
    expect((await denied.handler.PATCH_SOURCE_LINK(
      request(`/api/calendar/events/${event.id}/sources/${linkId}`, "PATCH", payload),
      event.id,
      linkId,
    )).status).toBe(401);
    expect(denied.calendar.sourceSchedule).not.toHaveBeenCalled();
    expect(denied.calendar.syncSourceSchedule).not.toHaveBeenCalled();

    const limited = setup({ allowed: false });
    const throttled = await limited.handler.PATCH_SOURCE_LINK(
      request(`/api/calendar/events/${event.id}/sources/${linkId}`, "PATCH", payload),
      event.id,
      linkId,
    );
    expect(throttled.status).toBe(429);
    expect(limited.calendar.syncSourceSchedule).not.toHaveBeenCalled();

    const crossSite = await handler.PATCH_SOURCE_LINK(
      new NextRequest(`${origin}/api/calendar/events/${event.id}/sources/${linkId}`, {
        method: "PATCH",
        headers: {
          origin: "https://outside.example",
          cookie: `ourspace_session=${session}`,
          "content-type": "application/json",
        },
        body: JSON.stringify(payload),
      }),
      event.id,
      linkId,
    );
    expect(crossSite.status).toBe(403);
  });

  it("rejects malformed and duplicate range parameters", async () => {
    const { handler, calendar } = setup();
    const malformed = await handler.GET(
      request(
        "/api/calendar/events?from=2026-01-01&through=2026-01-31&extra=1",
      ),
    );
    expect(malformed.status).toBe(400);
    expect(calendar.list).not.toHaveBeenCalled();
  });
});
