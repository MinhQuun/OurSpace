import { NextRequest, NextResponse } from "next/server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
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

export async function POST(request: NextRequest) {
  try {
    const auth = authRuntime();
    const origin = request.headers.get("origin");
    if (
      request.headers.get("sec-fetch-site") === "cross-site" ||
      origin !== auth.origin
    )
      return json({ error: "forbidden" }, 403);

    const match = /^[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/.exec(
      request.cookies.get("ourspace_session")?.value ?? "",
    );
    if (!match || !(await auth.sessions.actor(match[1])))
      return json({ error: "unauthenticated" }, 401);

    const budget = await auth.pairing.consumeRequest(
      match[1],
      "media_album_update",
    );
    if (!budget.allowed) {
      const response = json(
        { error: "rate_limited", retryAfter: budget.retry_after },
        429,
      );
      response.headers.set("Retry-After", String(budget.retry_after));
      return response;
    }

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
          throw new AuthProviderError("invalid_input");
        }
        chunks.push(part.value);
      }
      const input: unknown = JSON.parse(
        new TextDecoder("utf-8", { fatal: true }).decode(Buffer.concat(chunks)),
      );
      if (!input || typeof input !== "object" || Array.isArray(input))
        throw new AuthProviderError("invalid_input");
      if (
        Object.keys(input).length === 1 &&
        Array.isArray((input as Record<string, unknown>).items)
      )
        return json(
          await auth.media.trashBatch(
            match[1],
            (input as { items: unknown }).items,
          ),
        );
      return json(await auth.media.trash(match[1], input));
    } finally {
      reader.releaseLock();
    }

  } catch (error) {
    const reason =
      error instanceof AuthProviderError
        ? error.kind
        : error instanceof DatabaseUnavailableError
          ? error.reason
          : error instanceof SyntaxError
            ? "invalid_input"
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
