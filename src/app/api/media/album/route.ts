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
async function body(request: NextRequest): Promise<unknown> {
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
      if (size > 4_000) {
        await reader.cancel();
        throw new Error();
      }
      chunks.push(part.value);
    }
    const value: unknown = JSON.parse(
      new TextDecoder("utf-8", { fatal: true }).decode(Buffer.concat(chunks)),
    );
    if (!value || typeof value !== "object" || Array.isArray(value))
      throw new Error();
    return value;
  } catch {
    throw new AuthProviderError("invalid_input");
  } finally {
    reader.releaseLock();
  }
}
export const GET = async (request: NextRequest) => {
  try {
    const auth = authRuntime();
    const origin = request.headers.get("origin");
    if (
      request.headers.get("sec-fetch-site") === "cross-site" ||
      (origin !== null && origin !== auth.origin)
    )
      return json({ error: "forbidden" }, 403);
    const match = /^[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/.exec(
      request.cookies.get("ourspace_session")?.value ?? "",
    );
    if (!match || !(await auth.sessions.actor(match[1])))
      return json({ error: "unauthenticated" }, 401);
    const budget = await auth.pairing.consumeRequest(
      match[1],
      "media_album_list",
    );
    if (!budget.allowed) {
      const response = json(
        { error: "rate_limited", retryAfter: budget.retry_after },
        429,
      );
      response.headers.set("Retry-After", String(budget.retry_after));
      return response;
    }
    const params = request.nextUrl.searchParams;
    if (params.has("library")) {
      if (
        params.get("library") !== "true" ||
        [...params.keys()].some(
          (key) =>
            !["library", "scope", "q", "sort", "after"].includes(key) ||
            params.getAll(key).length !== 1,
        )
      )
        return json({ error: "invalid_input" }, 400);
      return json(await auth.album.library(match[1], params));
    }
    if (params.has("id")) {
      if (
        params.getAll("id").length !== 1 ||
        [...params.keys()].some((key) => key !== "id")
      )
        return json({ error: "invalid_input" }, 400);
      const detail = await auth.album.detail(match[1], params.get("id")!);
      return detail ? json(detail) : json({ error: "not_found" }, 404);
    }
    if (
      [...params.keys()].some((key) => !["after", "editable"].includes(key)) ||
      params.getAll("after").length > 1 ||
      params.getAll("editable").length > 1 ||
      (params.has("editable") && params.get("editable") !== "true")
    )
      return json({ error: "invalid_input" }, 400);
    return json(
      await auth.album.choices(
        match[1],
        params.get("after") ?? undefined,
        params.has("editable"),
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
const mutate = async (
  request: NextRequest,
  mode: "create" | "metadata" | "cover" | "trash",
) => {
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
      mode === "create" ? "media_album_create" : "media_album_update",
    );
    if (!budget.allowed) {
      const response = json(
        { error: "rate_limited", retryAfter: budget.retry_after },
        429,
      );
      response.headers.set("Retry-After", String(budget.retry_after));
      return response;
    }
    const input = await body(request);
    const record = input as Record<string, unknown>;
    const { id } =
      mode === "trash"
        ? await auth.album.trash(match[1], record)
        : mode === "cover"
          ? await auth.album.cover(match[1], record)
          : mode === "metadata"
            ? await auth.album.update(match[1], record)
            : await auth.album.create(match[1], record as never);
    return json({ id });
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

export const POST = (request: NextRequest) => mutate(request, "create");
export const PATCH = (request: NextRequest) => mutate(request, "metadata");
export const PUT = (request: NextRequest) => mutate(request, "cover");
export const DELETE = (request: NextRequest) => mutate(request, "trash");
