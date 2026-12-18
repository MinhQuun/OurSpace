import { NextResponse, type NextRequest } from "next/server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import type { PairingService } from "@/modules/account-platform/pairing/service.server";
import type { SessionService } from "@/modules/account-platform/auth/session.server";
import type { MediaService } from "@/modules/media-library/media/service.server";

const json = (value: unknown, status = 200, retryAfter?: number) => {
  const headers = new Headers({
    "Cache-Control": "private, no-store, max-age=0",
    Vary: "Cookie",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "Cross-Origin-Resource-Policy": "same-origin",
  });
  if (retryAfter !== undefined) headers.set("Retry-After", String(retryAfter));
  return NextResponse.json(value, { status, headers });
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

export function mediaUsageHttpHandler(deps: {
  origin: string;
  sessions: Pick<SessionService, "actor">;
  budgets: Pick<PairingService, "consumeRequest">;
  media: Pick<MediaService, "usageLinks" | "linkUsage" | "revokeUsage">;
}) {
  async function authorize(request: NextRequest, action: "read" | "write") {
    const origin = request.headers.get("origin");
    if (
      request.headers.get("sec-fetch-site") === "cross-site" ||
      (action === "write"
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
      action === "read" ? "media_usage_read" : "media_usage_write",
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
    async GET(request: NextRequest) {
      try {
        const access = await authorize(request, "read");
        if ("response" in access) return access.response!;
        const params = request.nextUrl.searchParams;
        if (
          params.size !== 1 ||
          !params.has("mediaId") ||
          params.getAll("mediaId").length !== 1
        )
          return json({ error: "invalid_input" }, 400);
        return json({
          usage: await deps.media.usageLinks(
            access.session,
            params.get("mediaId")!,
          ),
        });
      } catch (error) {
        return failure(error);
      }
    },
    async POST(request: NextRequest) {
      try {
        const access = await authorize(request, "write");
        if ("response" in access) return access.response!;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        const input = await body(request);
        if (input.action === "link") {
          const keys = [
            "action",
            "commandId",
            "mediaId",
            "variantId",
            "consumerModule",
            "consumerResourceId",
            "placementId",
            "usageType",
            "confirmed",
          ];
          if (
            Object.keys(input).length !== keys.length ||
            Object.keys(input).some((key) => !keys.includes(key))
          )
            return json({ error: "invalid_input" }, 400);
          const link = { ...input };
          delete link.action;
          return json(
            {
              usage: await deps.media.linkUsage(access.session, link as never),
            },
            201,
          );
        }
        if (input.action === "revoke") {
          const keys = ["action", "commandId", "usageId", "confirmed"];
          if (
            Object.keys(input).length !== keys.length ||
            Object.keys(input).some((key) => !keys.includes(key))
          )
            return json({ error: "invalid_input" }, 400);
          const revoke = { ...input };
          delete revoke.action;
          return json({
            usage: await deps.media.revokeUsage(
              access.session,
              revoke as never,
            ),
          });
        }
        return json({ error: "invalid_input" }, 400);
      } catch (error) {
        return failure(error);
      }
    },
  };
}
