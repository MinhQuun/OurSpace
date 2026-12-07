import { NextRequest, NextResponse } from "next/server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";

export const runtime = "nodejs";

const json = (value: unknown, status = 200) =>
  NextResponse.json(value, {
    status,
    headers: {
      "Cache-Control": "private, no-store, max-age=0",
      Vary: "Cookie",
      "X-Content-Type-Options": "nosniff",
      "Referrer-Policy": "no-referrer",
      "Cross-Origin-Resource-Policy": "same-origin",
    },
  });

export async function GET(request: NextRequest) {
  try {
    const auth = authRuntime();
    const origin = request.headers.get("origin");
    if (
      request.headers.get("sec-fetch-site") === "cross-site" ||
      (origin !== null && origin !== auth.origin)
    )
      return json({ error: "forbidden" }, 403);

    const params = request.nextUrl.searchParams;
    const allowed = ["after", "q", "tag", "type", "album", "mediaId"];
    if (
      [...params.keys()].some((key) => !allowed.includes(key)) ||
      allowed
        .filter((key) => key !== "mediaId")
        .some((key) => params.getAll(key).length > 1) ||
      params.getAll("mediaId").length > 1000 ||
      (params.has("mediaId") &&
        [...params.keys()].some((key) => key !== "mediaId"))
    )
      return json({ error: "invalid_input" }, 400);

    const cookies = (request.headers.get("cookie") ?? "")
      .split(";")
      .map((value) => value.trim())
      .filter((value) => value.startsWith("ourspace_session="));
    const match =
      cookies.length === 1
        ? /^ourspace_session=[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/.exec(
            cookies[0],
          )
        : null;
    if (!match || !(await auth.sessions.actor(match[1])))
      return json({ error: "unauthenticated" }, 401);

    const budget = await auth.pairing.consumeRequest(
      match[1],
      "media_picker_list",
    );
    if (!budget.allowed) {
      const response = json(
        { error: "rate_limited", retryAfter: budget.retry_after },
        429,
      );
      response.headers.set("Retry-After", String(budget.retry_after));
      return response;
    }

    return json(
      await auth.media.picker(match[1], {
        after: params.get("after") ?? undefined,
        query: params.get("q") ?? undefined,
        tag: params.get("tag") ?? undefined,
        type: params.get("type") ?? undefined,
        album: params.get("album") ?? undefined,
        mediaIds: params.has("mediaId") ? params.getAll("mediaId") : undefined,
      }),
    );
  } catch (error) {
    const reason =
      error instanceof AuthProviderError
        ? error.kind
        : error instanceof DatabaseUnavailableError
          ? error.reason
          : "unavailable";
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
}
