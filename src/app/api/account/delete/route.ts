import { NextRequest, NextResponse } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";
import type { SecondFactor } from "@/modules/account-platform/auth/session.server";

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

async function readBody(request: NextRequest): Promise<Record<string, unknown>> {
  if (
    request.headers.get("content-type")?.split(";")[0].trim().toLowerCase() !==
    "application/json"
  )
    throw new AuthProviderError("invalid_input");
  const reader = request.body?.getReader();
  if (!reader) throw new AuthProviderError("invalid_input");
  let size = 0;
  const chunks: Uint8Array[] = [];
  try {
    for (;;) {
      const part = await reader.read();
      if (part.done) break;
      size += part.value.length;
      if (size > 4096) {
        await reader.cancel();
        throw new AuthProviderError("invalid_input");
      }
      chunks.push(part.value);
    }
    const value: unknown = JSON.parse(
      new TextDecoder("utf-8", { fatal: true }).decode(Buffer.concat(chunks)),
    );
    if (!value || typeof value !== "object" || Array.isArray(value))
      throw new Error();
    return value as Record<string, unknown>;
  } catch {
    throw new AuthProviderError("invalid_input");
  } finally {
    reader.releaseLock();
  }
}

function str(input: Record<string, unknown>, key: string) {
  if (typeof input[key] !== "string")
    throw new AuthProviderError("invalid_input");
  return input[key] as string;
}

export async function POST(request: NextRequest) {
  try {
    const auth = authRuntime();
    if (
      request.headers.get("origin") !== auth.origin ||
      request.headers.get("sec-fetch-site") === "cross-site"
    )
      return json({ error: "forbidden" }, 403);
    const match = /^([0-9a-f-]{36}):([A-Za-z0-9_-]{43})$/.exec(
      request.cookies.get("ourspace_session")?.value ?? "",
    );
    if (!match || !(await auth.sessions.actor(match[2])))
      return json({ error: "unauthenticated" }, 401);
    const limit = await auth.pairing.consumeRequest(
      match[2],
      "account_delete_request",
    );
    if (!limit.allowed) {
      const response = json(
        { error: "rate_limited", retryAfter: limit.retry_after },
        429,
      );
      response.headers.set("Retry-After", String(limit.retry_after));
      return response;
    }
    const input = await readBody(request);
    if (input.confirmed !== true) throw new AuthProviderError("invalid_input");
    let factor: SecondFactor | undefined;
    if (input.factor !== undefined) {
      if (
        !input.factor ||
        typeof input.factor !== "object" ||
        Array.isArray(input.factor)
      )
        throw new AuthProviderError("invalid_input");
      const value = input.factor as Record<string, unknown>;
      if (value.method !== "totp" && value.method !== "recovery")
        throw new AuthProviderError("invalid_input");
      factor = {
        method: value.method,
        code: str(value, "code"),
        ...(value.factorId === undefined
          ? {}
          : { factorId: str(value, "factorId") }),
      };
    }
    const result = await auth.accountLifecycle.requestDeletion(
      match[2],
      { email: str(input, "email"), password: str(input, "password") },
      str(input, "commandId"),
      true,
      factor,
    );
    const response = json(result);
    response.cookies.set("ourspace_session", "", {
      httpOnly: true,
      sameSite: "strict",
      secure: auth.secure,
      path: "/",
      maxAge: 0,
    });
    return response;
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
        : reason === "denied" || reason === "mfa_required"
          ? 403
          : reason === "conflict"
            ? 409
            : 503,
    );
  }
}
