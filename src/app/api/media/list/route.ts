import { NextRequest, NextResponse } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";
export const runtime = "nodejs";
const json = (value: unknown, status = 200) =>
  NextResponse.json(value, {
    status,
    headers: {
      "Cache-Control": "no-store",
      Vary: "Cookie",
      "X-Content-Type-Options": "nosniff",
      "Referrer-Policy": "no-referrer",
    },
  });
export const GET = async (request: NextRequest) => {
  try {
    const auth = authRuntime();
    const origin = request.headers.get("origin");
    if (
      request.headers.get("sec-fetch-site") === "cross-site" ||
      (origin !== null && origin !== auth.origin)
    )
      return json({ error: "forbidden" }, 403);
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
    const budget = await auth.pairing.consumeRequest(match[1], "media_list");
    if (!budget.allowed) {
      const response = json(
        { error: "rate_limited", retryAfter: budget.retry_after },
        429,
      );
      response.headers.set("Retry-After", String(budget.retry_after));
      return response;
    }
    const params = request.nextUrl.searchParams;
    if (
      [...params.keys()].some(
        (key) =>
          ![
            "after",
            "favorites",
            "q",
            "tag",
            "type",
            "uploader",
            "memoryFrom",
            "memoryTo",
            "uploadedFrom",
            "uploadedTo",
            "capturedFrom",
            "capturedTo",
            "timezone",
            "album",
            "sortBy",
            "shared",
          ].includes(key),
      ) ||
      params.getAll("after").length > 1 ||
      params.getAll("favorites").length > 1 ||
      params.getAll("q").length > 1 ||
      params.getAll("tag").length > 1 ||
      params.getAll("type").length > 1 ||
      params.getAll("uploader").length > 1 ||
      params.getAll("memoryFrom").length > 1 ||
      params.getAll("memoryTo").length > 1 ||
      params.getAll("uploadedFrom").length > 1 ||
      params.getAll("uploadedTo").length > 1 ||
      params.getAll("capturedFrom").length > 1 ||
      params.getAll("capturedTo").length > 1 ||
      params.getAll("timezone").length > 1 ||
      params.getAll("album").length > 1 ||
      params.getAll("shared").length > 1 ||
      (params.has("shared") && params.get("shared") !== "true") ||
      params.getAll("sortBy").length > 1 ||
      (params.has("favorites") && params.get("favorites") !== "true")
    )
      return json({ error: "invalid_input" }, 400);
    return json(
      await auth.media.page(
        match[1],
        params.get("after") ?? undefined,
        params.has("favorites"),
        params.get("q") ?? undefined,
        params.get("tag") ?? undefined,
        params.get("type") ?? undefined,
        params.get("uploader") ?? undefined,
        params.get("memoryFrom") ?? undefined,
        params.get("memoryTo") ?? undefined,
        params.get("uploadedFrom") ?? undefined,
        params.get("uploadedTo") ?? undefined,
        params.get("timezone") ?? undefined,
        params.get("album") ?? undefined,
        params.get("capturedFrom") ?? undefined,
        params.get("capturedTo") ?? undefined,
        params.get("sortBy") ?? undefined,
        params.has("shared"),
      ),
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
};
