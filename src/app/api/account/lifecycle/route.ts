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

export async function GET(request: NextRequest) {
  if (request.nextUrl.searchParams.size > 0)
    return json({ error: "invalid_input" }, 400);
  if (request.headers.get("sec-fetch-site") === "cross-site")
    return json({ error: "forbidden" }, 403);
  try {
    const auth = authRuntime();
    const match = /^([0-9a-f-]{36}):([A-Za-z0-9_-]{43})$/.exec(
      request.cookies.get("ourspace_session")?.value ?? "",
    );
    if (!match || !(await auth.sessions.actor(match[2])))
      return json({ error: "unauthenticated" }, 401);
    const limit = await auth.pairing.consumeRequest(
      match[2],
      "account_lifecycle_read",
    );
    if (!limit.allowed) {
      const response = json(
        { error: "rate_limited", retryAfter: limit.retry_after },
        429,
      );
      response.headers.set("Retry-After", String(limit.retry_after));
      return response;
    }
    return json(await auth.accountLifecycle.status(match[2]));
  } catch (error) {
    const reason =
      error instanceof AuthProviderError
        ? error.kind
        : error instanceof DatabaseUnavailableError
          ? error.reason
          : "unavailable";
    return json(
      { error: reason },
      reason === "denied"
        ? 403
        : reason === "invalid_input"
          ? 400
          : 503,
    );
  }
}
