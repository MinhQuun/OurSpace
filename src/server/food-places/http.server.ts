import { type NextRequest, NextResponse } from "next/server";
import { InvalidCalendarTimeError } from "@/domain/calendar-time";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";
import { placeProblem } from "@/modules/food-places/directory";
const respond = (value: unknown, status = 200) =>
  NextResponse.json(value, {
    status,
    headers: {
      "Cache-Control": "private, no-store",
      Vary: "Cookie",
      "X-Content-Type-Options": "nosniff",
      "Referrer-Policy": "no-referrer",
    },
  });
const fail = (error: string, status: number) => respond({ error }, status);

async function parse(req: NextRequest) {
  if (req.headers.get("content-type")?.split(";")[0] !== "application/json")
    return;
  const reader = req.body?.getReader();
  if (!reader) return;
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    for (;;) {
      const part = await reader.read();
      if (part.done) break;
      size += part.value.length;
      if (size > 24000) {
        await reader.cancel();
        return;
      }
      chunks.push(part.value);
    }
    const obj: unknown = JSON.parse(
      new TextDecoder("utf-8", { fatal: true }).decode(Buffer.concat(chunks)),
    );
    if (obj && typeof obj === "object" && !Array.isArray(obj))
      return obj as Record<string, unknown>;
  } catch {
    return;
  } finally {
    reader.releaseLock();
  }
}

export async function placesRequest(req: NextRequest) {
  try {
    const auth = authRuntime(),
      write = req.method === "POST",
      origin = req.headers.get("origin");
    if (
      req.headers.get("sec-fetch-site") === "cross-site" ||
      ((write || origin !== null) && origin !== auth.origin)
    )
      return fail("denied", 403);
    const token = /^[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/.exec(
      req.cookies.get("ourspace_session")?.value ?? "",
    )?.[1];
    if (!token || !(await auth.sessions.actor(token)))
      return fail("unauthenticated", 401);
    if (
      !(
        await auth.pairing.consumeRequest(
          token,
          write ? "places_write" : "places_read",
        )
      ).allowed
    )
      return fail("limit", 429);
    if (!write)
      return respond(
        await auth.places.execute(
          token,
          Object.fromEntries(req.nextUrl.searchParams),
        ),
      );
    const body = await parse(req);
    if (!body) return fail("invalid_input", 400);
    const { commandId, ...q } = body;
    if (
      typeof commandId !== "string" ||
      !/^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(commandId) ||
      (q.op === "place" && placeProblem(q))
    )
      return fail("invalid_input", 400);
    return respond({ id: await auth.places.execute(token, q, commandId) });
  } catch (error) {
    const reason =
      error instanceof InvalidCalendarTimeError
        ? "invalid_input"
        : error instanceof DatabaseUnavailableError
          ? error.reason
          : "unavailable";
    return fail(
      reason,
      { conflict: 409, invalid_input: 400, denied: 403, unavailable: 503 }[
        reason
      ],
    );
  }
}
