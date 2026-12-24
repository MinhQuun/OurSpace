import { displayRange } from "@/modules/couple-calendar/features/display/display";
import { NextResponse, type NextRequest } from "next/server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import type { PairingService } from "@/modules/account-platform/pairing/service.server";
import type { SessionService } from "@/modules/account-platform/auth/session.server";
import type { CoupleCalendarService } from "@/modules/couple-calendar/service.server";

const json = (
  value: unknown,
  status = 200,
  retryAfter?: number,
): NextResponse => {
  const headers = new Headers({
    "Cache-Control": "no-store",
    Vary: "Cookie",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
  });
  if (retryAfter !== undefined) headers.set("Retry-After", String(retryAfter));
  return NextResponse.json(value, { status, headers }) as NextResponse;
};

async function body(request: NextRequest) {
  if (
    request.headers.get("content-type")?.split(";")[0].trim() !==
    "application/json"
  )
    throw new AuthProviderError("invalid_input");
  const reader = request.body?.getReader();
  if (!reader) throw new AuthProviderError("invalid_input");
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    for (;;) {
      const part = await reader.read();
      if (part.done) break;
      size += part.value.byteLength;
      if (size > 24_000) {
        await reader.cancel();
        throw new Error("request too large");
      }
      chunks.push(part.value);
    }
    const value: unknown = JSON.parse(
      new TextDecoder("utf-8", { fatal: true }).decode(Buffer.concat(chunks)),
    );
    if (!value || typeof value !== "object" || Array.isArray(value))
      throw new Error("request must be an object");
    return value as Record<string, unknown>;
  } catch {
    throw new AuthProviderError("invalid_input");
  } finally {
    reader.releaseLock();
  }
}

export function coupleCalendarHttpHandler(deps: {
  origin: string;
  sessions: Pick<SessionService, "actor">;
  budgets: Pick<PairingService, "consumeRequest">;
  calendar: Pick<
    CoupleCalendarService,
    | "create"
    | "cancelEvent"
    | "trashEvent"
    | "editEvent"
    | "search"
    | "upcoming"
    | "calendarPreferences"
    | "list"
    | "occurrenceDetail"
    | "detail"
    | "history"
    | "respond"
    | "invite"
    | "anniversaries"
    | "createAnniversary"
    | "anniversaryDetail"
    | "setAnniversaryReminders"
    | "updateAnniversaryOriginalDate"
    | "setOccurrenceException"
    | "reminders"
    | "busyWindow"
    | "conflicts"
    | "linkSource"
    | "unlinkSource"
    | "sourceSchedule"
    | "syncSourceSchedule"
    | "mediaAttachments"
    | "diaryReferences"
  >;
}) {
  async function authorize(
    request: NextRequest,
    action: "read" | "create" | "respond",
  ) {
    const write = action !== "read";
    const origin = request.headers.get("origin");
    if (
      request.headers.get("sec-fetch-site") === "cross-site" ||
      (write
        ? origin !== deps.origin
        : origin !== null && origin !== deps.origin)
    )
      return { response: json({ error: "forbidden" }, 403) } as const;
    const match = /^[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/.exec(
      request.cookies.get("ourspace_session")?.value ?? "",
    );
    if (!match || !(await deps.sessions.actor(match[1])))
      return { response: json({ error: "unauthenticated" }, 401) } as const;
    const budget = await deps.budgets.consumeRequest(
      match[1],
      action === "create"
        ? "calendar_event_create"
        : action === "respond"
          ? "calendar_event_respond"
          : "calendar_event_read",
    );
    if (!budget.allowed)
      return {
        response: json({ error: "rate_limited" }, 429, budget.retry_after),
      } as const;
    return { session: match[1] } as const;
  }

  function failure(error: unknown) {
    const reason =
      error instanceof AuthProviderError ? error.kind : "unavailable";
    return json(
      { error: reason },
      reason === "invalid_input"
        ? 400
        : reason === "denied"
          ? 403
          : reason === "conflict"
            ? 409
            : 503,
    );
  }

  return {
    async CALENDAR_PREFERENCES(request: NextRequest): Promise<NextResponse> {
      try {
        const write=request.method==="PATCH";
        const access=await authorize(request,write?"create":"read");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({error:"invalid_input"},400);
        return json(await deps.calendar.calendarPreferences(access.session,write?await body(request):undefined));
      } catch(error) { return failure(error); }
    },
    async UPCOMING(request: NextRequest): Promise<NextResponse> {
      try {
        const access = await authorize(request, "read");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json(await deps.calendar.upcoming(access.session));
      } catch (error) {
        return failure(error);
      }
    },
    async SEARCH(request: NextRequest, download: boolean): Promise<NextResponse> {
      try {
        const access = await authorize(request, "read");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        const results = await deps.calendar.search(access.session, await body(request));
        if (download) {
          const response = json(results);
          response.headers.set("Content-Disposition", 'attachment; filename="calendar.json"');
          return response;
        }
        return json({
          events: results.events.map(({ id, title, location, start_date, start_local, time_zone, status, original_start_date }) =>
            ({ id, title, location, start_date, start_local, time_zone, status, original_start_date })),
          anniversaries: results.anniversaries,
        });
      } catch (error) {
        return failure(error);
      }
    },
    async GET_ANNIVERSARIES(request: NextRequest): Promise<NextResponse> {
      try {
        const access = await authorize(request, "read");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json({ anniversaries: await deps.calendar.anniversaries(access.session) });
      } catch (error) {
        return failure(error);
      }
    },
    async POST_ANNIVERSARY(request: NextRequest): Promise<NextResponse> {
      try {
        const access = await authorize(request, "create");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json(
          { anniversary: await deps.calendar.createAnniversary(access.session, await body(request)) },
          201,
        );
      } catch (error) {
        return failure(error);
      }
    },
    async GET_ANNIVERSARY(
      request: NextRequest,
      anniversaryId: string,
    ): Promise<NextResponse> {
      try {
        const access = await authorize(request, "read");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json({
          anniversary: await deps.calendar.anniversaryDetail(
            access.session,
            anniversaryId,
          ),
        });
      } catch (error) {
        return failure(error);
      }
    },
    async POST_ANNIVERSARY_REMINDERS(request: NextRequest, id: string): Promise<NextResponse> {
      try {
        const access = await authorize(request, "create");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json(await deps.calendar.setAnniversaryReminders(access.session, id, await body(request)));
      } catch (error) {
        return failure(error);
      }
    },
    async PATCH_ANNIVERSARY(
      request: NextRequest,
      anniversaryId: string,
    ): Promise<NextResponse> {
      try {
        const access = await authorize(request, "create");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json({
          anniversary: await deps.calendar.updateAnniversaryOriginalDate(
            access.session,
            anniversaryId,
            await body(request),
          ),
        });
      } catch (error) {
        return failure(error);
      }
    },
    async GET(request: NextRequest): Promise<NextResponse> {
      try {
        const access = await authorize(request, "read");
        if ("response" in access) return access.response!;
        const params = request.nextUrl.searchParams;
        const zone = params.get("displayZone");
        const from = params.get("from");
        const through = params.get("through");
        if (!from || !through || params.size !== (zone === null ? 2 : 3))
          return json({ error: "invalid_input" }, 400);
        if (zone === null) return json({ events: await deps.calendar.list(access.session, from, through) });
        const validDay = (day: string) => /^\d{4}-\d{2}-\d{2}$/.test(day) &&
          Number.isFinite(Date.parse(day)) && new Date(day).toISOString().slice(0, 10) === day;
        if (!validDay(from) || !validDay(through) || through < from || zone.length > 100 ||
            !/^[a-zA-Z_]+(?:\/[a-zA-Z_0-9+-]+)*$/.test(zone))
          return json({ error: "invalid_input" }, 400);
        try {
          new Intl.DateTimeFormat("vi-VN", { timeZone: zone });
        } catch {
          return json({ error: "invalid_input" }, 400);
        }
        // UTC-12 to UTC+14 can span two date boundaries. Clip before sending any data.
        const offset = (day: string, days: number) =>
          new Date(Date.parse(day) + days * 86_400_000).toISOString().slice(0, 10);
        const rows = await deps.calendar.list(access.session, offset(from, -2), offset(through, 2));
        return json({ events: displayRange(rows, from, through, zone) });
      } catch (error) {
        return failure(error);
      }
    },

    async POST_CANCEL(request: NextRequest, eventId: string): Promise<NextResponse> {
      try {
        const access = await authorize(request, "create");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json({ event: await deps.calendar.cancelEvent(access.session, eventId, await body(request)) });
      } catch (error) {
        return failure(error);
      }
    },
    async POST_TRASH(request: NextRequest, eventId: string): Promise<NextResponse> {
      try {
        const access = await authorize(request, "create");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json(await deps.calendar.trashEvent(access.session, eventId, await body(request)));
      } catch (error) {
        return failure(error);
      }
    },
    async POST(request: NextRequest): Promise<NextResponse> {
      try {
        const access = await authorize(request, "create");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json(
          {
            event: await deps.calendar.create(
              access.session,
              await body(request),
            ),
          },
          201,
        );
      } catch (error) {
        return failure(error);
      }
    },
    async PATCH_DETAIL(request: NextRequest, eventId: string): Promise<NextResponse> {
      try {
        const access = await authorize(request, "create");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json({ event: await deps.calendar.editEvent(access.session, eventId, await body(request)) });
      } catch (error) {
        return failure(error);
      }
    },
    async GET_DETAIL(
      request: NextRequest,
      eventId: string,
    ): Promise<NextResponse> {
      try {
        const access = await authorize(request, "read");
        if ("response" in access) return access.response!;
        const params = request.nextUrl.searchParams;
        if (params.size === 1 && params.has("occurrence")) {
          return json({
            event: await deps.calendar.occurrenceDetail(access.session, eventId, params.get("occurrence")!),
          });
        }
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json({
          event: await deps.calendar.detail(access.session, eventId),
        });
      } catch (error) {
        return failure(error);
      }
    },


    async GET_SOURCES(request: NextRequest, eventId: string): Promise<NextResponse> {
      try {
        const access = await authorize(request, "read");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        const event = await deps.calendar.detail(access.session, eventId);
        return json({ sourceLinks: event.source_links });
      } catch (error) {
        return failure(error);
      }
    },
    async GET_MEDIA_ATTACHMENTS(request: NextRequest, eventId: string): Promise<NextResponse> {
      try {
        const access = await authorize(request, "read");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json(await deps.calendar.mediaAttachments(access.session, eventId));
      } catch (error) {
        return failure(error);
      }
    },
    async GET_DIARY_REFERENCES(request: NextRequest, eventId: string): Promise<NextResponse> {
      try {
        const access = await authorize(request, "read");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json(await deps.calendar.diaryReferences(access.session, eventId));
      } catch (error) {
        return failure(error);
      }
    },
    async POST_SOURCE_LINK(request: NextRequest, eventId: string): Promise<NextResponse> {
      try {
        const access = await authorize(request, "create");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json({ link: await deps.calendar.linkSource(access.session, eventId, await body(request)) }, 201);
      } catch (error) {
        return failure(error);
      }
    },
    async DELETE_SOURCE_LINK(request: NextRequest, eventId: string, linkId: string): Promise<NextResponse> {
      try {
        const access = await authorize(request, "create");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json({ link: await deps.calendar.unlinkSource(access.session, eventId, linkId, await body(request)) });
      } catch (error) {
        return failure(error);
      }
    },
    async GET_SOURCE_LINK(request: NextRequest, eventId: string, linkId: string): Promise<NextResponse> {
      try {
        const access = await authorize(request, "read");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json(await deps.calendar.sourceSchedule(access.session, eventId, linkId));
      } catch (error) {
        return failure(error);
      }
    },
    async PATCH_SOURCE_LINK(request: NextRequest, eventId: string, linkId: string): Promise<NextResponse> {
      try {
        const access = await authorize(request, "create");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json(await deps.calendar.syncSourceSchedule(access.session, eventId, linkId, await body(request)));
      } catch (error) {
        return failure(error);
      }
    },
    async GET_HISTORY(request: NextRequest, eventId: string): Promise<NextResponse> {
      try {
        const access = await authorize(request, "read");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json(await deps.calendar.history(access.session, eventId));
      } catch (error) {
        return failure(error);
      }
    },
    async POST_INVITATION(
      request: NextRequest,
      eventId: string,
    ): Promise<NextResponse> {
      try {
        const access = await authorize(request, "respond");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json({
          event: await deps.calendar.invite(
            access.session,
            eventId,
            await body(request),
          ),
        });
      } catch (error) {
        return failure(error);
      }
    },
    async POST_CONFLICTS(request: NextRequest) {
      try {
        const access = await authorize(request, "create");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json(await deps.calendar.conflicts(access.session, await body(request)));
      } catch (error) {
        return failure(error);
      }
    },
    async BUSY(request: NextRequest, eventId: string) {
      try {
        const write = request.method === "POST";
        const access = await authorize(request, write ? "create" : "read");
        if ("response" in access) return access.response!;
        const params = request.nextUrl.searchParams;
        if ([...params.keys()].some((key) => key !== "date") || params.getAll("date").length !== 1)
          return json({ error: "invalid_input" }, 400);
        return json(await deps.calendar.busyWindow(access.session, eventId,
          params.get("date")!, write ? await body(request) : undefined));
      } catch (error) {
        return failure(error);
      }
    },
    async REMINDERS(request: NextRequest, eventId: string) {
      try {
        const write = request.method === "POST";
        const access = await authorize(request, write ? "create" : "read");
        if ("response" in access) return access.response!;
        const params = request.nextUrl.searchParams;
        if ([...params.keys()].some((key) => key !== "date") || params.getAll("date").length !== 1)
          return json({ error: "invalid_input" }, 400);
        const reminders = await deps.calendar.reminders(
          access.session, eventId, params.get("date")!, write ? await body(request) : undefined,
        );
        return json({ reminders });
      } catch (error) {
        return failure(error);
      }
    },
    async POST_OCCURRENCE_EXCEPTION(
      request: NextRequest,
      eventId: string,
    ): Promise<NextResponse> {
      try {
        const access = await authorize(request, "create");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        const input = await body(request);
        if (
          !["this_occurrence", "this_and_following", "entire_series"].includes(String(input.scope)) ||
          (input.cancelled === false && input.scope !== "this_occurrence")
        )
          return json({ error: "invalid_input" }, 400);
        return json({
          exception: await deps.calendar.setOccurrenceException(
            access.session,
            eventId,
            input,
          ),
        });
      } catch (error) {
        return failure(error);
      }
    },
    async PATCH_ATTENDANCE(
      request: NextRequest,
      eventId: string,
    ): Promise<NextResponse> {
      try {
        const access = await authorize(request, "respond");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        const input = await body(request);
        if (
          Object.keys(input).length !== 1 ||
          !Object.hasOwn(input, "response")
        )
          return json({ error: "invalid_input" }, 400);
        return json({
          attendance: await deps.calendar.respond(
            access.session,
            eventId,
            input.response,
          ),
        });
      } catch (error) {
        return failure(error);
      }
    },
  };
}
