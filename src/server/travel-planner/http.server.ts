import { type NextRequest, NextResponse } from "next/server";
import { serveDocument } from "./documents.server";
import { InvalidCalendarTimeError } from "@/domain/calendar-time";
import { tripDraftProblem } from "@/modules/travel-planner/model";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";

const UUID_RE =
  /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i;

export function tripResponseHeaders() {
  return {
    "Cache-Control": "private, no-store",
    Vary: "Cookie",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
  };
}

const respond = (value: unknown, status = 200) =>
  NextResponse.json(value, {
    status,
    headers: tripResponseHeaders(),
  });

const fail = (error: string, status: number) => respond({ error }, status);

async function parseBody(req: NextRequest) {
  if (
    req.headers.get("content-type")?.split(";")[0]?.trim() !==
    "application/json"
  ) {
    return undefined;
  }
  const reader = req.body?.getReader();
  if (!reader) return undefined;
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    for (;;) {
      const part = await reader.read();
      if (part.done) break;
      size += part.value.length;
      if (size > 64_000) {
        await reader.cancel();
        return undefined;
      }
      chunks.push(part.value);
    }
    const parsed: unknown = JSON.parse(
      new TextDecoder("utf-8", { fatal: true }).decode(Buffer.concat(chunks)),
    );
    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
      return parsed as Record<string, unknown>;
    }
  } catch {
    return undefined;
  } finally {
    reader.releaseLock();
  }
  return undefined;
}

export function tripsRequest(req: NextRequest) {
  return handleRequest(req, false);
}
export function documentsRequest(req: NextRequest) {
  return handleRequest(req, true);
}

async function handleRequest(req: NextRequest, document: boolean) {
  try {
    const auth = authRuntime();
    const isWrite = req.method === "POST";
    const origin = req.headers.get("origin");
    if (
      req.headers.get("sec-fetch-site") === "cross-site" ||
      ((isWrite || origin !== null) && origin !== auth.origin)
    ) {
      return fail("denied", 403);
    }
    const token = /^[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/.exec(
      req.cookies.get("ourspace_session")?.value ?? "",
    )?.[1];
    if (!token || !(await auth.sessions.actor(token))) {
      return fail("unauthenticated", 401);
    }
    const budget = await auth.pairing.consumeRequest(
      token,
      document
        ? isWrite
          ? "trip_documents_upload"
          : "binary_download"
        : isWrite
          ? "trips_write"
          : "trips_read",
    );
    if (!budget.allowed) {
      return fail("limit", 429);
    }

    if (document)
      return await serveDocument(req, auth.trips, token, tripResponseHeaders());
    if (!isWrite) {
      const params = Object.fromEntries(req.nextUrl.searchParams);
      if (params.view === "export_download" && params.job) {
        if (!UUID_RE.test(params.job)) return fail("invalid_input", 400);
        const data = await auth.trips.execute(token, {
          view: "export_read",
          job: params.job,
        });
        return new NextResponse(JSON.stringify(data, null, 2), {
          status: 200,
          headers: {
            ...tripResponseHeaders(),
            "Content-Type": "application/json; charset=utf-8",
            "Content-Disposition": `attachment; filename="trip-export-${params.job}.json"`,
          },
        });
      }
      return respond(await auth.trips.execute(token, params));
    }

    const body = await parseBody(req);
    if (!body) return fail("invalid_input", 400);
    const { commandId, ...payload } = body;
    if (typeof commandId !== "string" || !UUID_RE.test(commandId)) {
      return fail("invalid_input", 400);
    }
    if (
      (payload.op === "trip.create" || payload.op === "trip.save") &&
      tripDraftProblem(payload)
    ) {
      return fail("invalid_input", 400);
    }
    const result = await auth.trips.execute(token, payload, commandId);
    return respond({ id: result });
  } catch (error) {
    const reason =
      error instanceof InvalidCalendarTimeError
        ? "invalid_input"
        : error instanceof DatabaseUnavailableError
          ? error.reason
          : "unavailable";
    const status = {
      conflict: 409,
      invalid_input: 400,
      denied: 403,
      unavailable: 503,
    }[reason];
    return fail(reason, status);
  }
}
