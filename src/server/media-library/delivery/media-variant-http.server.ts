import "server-only";
import type { MediaVariantService } from "@/modules/media-library/media/delivery/variant.server";
import type { SessionService } from "@/modules/account-platform/auth/session.server";
import type { PairingService } from "@/modules/account-platform/pairing/service.server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";
import { InvalidMediaError } from "@/modules/media-library/media/images/validate-image";

const uuid = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}";
const sessionPattern = new RegExp(
  `^ourspace_session=${uuid}:([A-Za-z0-9_-]{43})$`,
);

export function mediaVariantHeaders() {
  return new Headers({
    "Cache-Control": "no-store",
    Vary: "Cookie",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
  });
}

export function mediaVariantHandler(d: {
  origin: string;
  maxBodyBytes: number;
  sessions: Pick<SessionService, "actor">;
  budgets: Pick<PairingService, "consumeRequest">;
  variants: Pick<
    MediaVariantService,
    "save" | "list" | "read" | "sourceDimensions"
  >;
}) {
  if (
    new URL(d.origin).origin !== d.origin ||
    !Number.isSafeInteger(d.maxBodyBytes) ||
    d.maxBodyBytes < 256 ||
    d.maxBodyBytes > 65536
  )
    throw new Error("Invalid variant configuration");
  return async (
    request: Request,
    pathVariantId?: string,
  ): Promise<Response> => {
    const headers = mediaVariantHeaders();
    const json = (value: unknown, status = 200) =>
      Response.json(value, { status, headers });
    try {
      if (request.method !== "POST" && request.method !== "GET") {
        headers.set("Allow", pathVariantId ? "GET" : "GET, POST");
        return json({ error: "method_not_allowed" }, 405);
      }
      const origin = request.headers.get("origin");
      if (
        request.headers.get("sec-fetch-site") === "cross-site" ||
        request.headers.get("sec-fetch-site") === "same-site" ||
        (origin !== null && origin !== d.origin) ||
        (request.method === "POST" && origin !== d.origin)
      )
        return json({ error: "forbidden" }, 403);
      const cookies = (request.headers.get("cookie") ?? "")
        .split(";")
        .map((value) => value.trim())
        .filter((value) => value.startsWith("ourspace_session="));
      const session =
        cookies.length === 1 ? sessionPattern.exec(cookies[0])?.[1] : undefined;
      if (!session || !(await d.sessions.actor(session)))
        return json({ error: "unauthenticated" }, 401);
      if (request.method === "GET") {
        const params = new URL(request.url).searchParams;
        if (request.headers.has("range"))
          return json({ error: "range_not_supported" }, 416);
        if (pathVariantId === "source") {
          const ids = params.getAll("mediaId");
          if (
            ids.length !== 1 ||
            [...params.keys()].some((key) => key !== "mediaId") ||
            !new RegExp(`^${uuid}$`, "i").test(ids[0])
          )
            return json({ error: "invalid_input" }, 400);
          const budget = await d.budgets.consumeRequest(
            session,
            "media_variant_source_dimensions",
          );
          if (!budget.allowed) {
            headers.set("Retry-After", String(budget.retry_after));
            return json({ error: "rate_limited" }, 429);
          }
          const dimensions = await d.variants.sourceDimensions(
            session,
            ids[0],
            request.signal,
          );
          if (!dimensions || request.signal.aborted)
            return json({ error: "not_found" }, 404);
          return json(dimensions);
        }
        if (pathVariantId !== undefined) {
          if (
            !new RegExp(`^${uuid}$`, "i").test(pathVariantId) ||
            params.size !== 0
          )
            return json({ error: "invalid_input" }, 400);
          const budget = await d.budgets.consumeRequest(
            session,
            "media_variant_read",
          );
          if (!budget.allowed) {
            headers.set("Retry-After", String(budget.retry_after));
            return json({ error: "rate_limited" }, 429);
          }
          const result = await d.variants.read(
            session,
            pathVariantId,
            request.signal,
          );
          if (!result || request.signal.aborted)
            return json({ error: "not_found" }, 404);
          headers.set("Content-Type", result.mimeType);
          headers.set("Content-Disposition", 'inline; filename="variant"');
          headers.set("Content-Length", String(result.bytes.byteLength));
          return new Response(Uint8Array.from(result.bytes), { headers });
        }
        const ids = params.getAll("mediaId");
        if (
          ids.length !== 1 ||
          [...params.keys()].some((key) => key !== "mediaId")
        )
          return json({ error: "invalid_input" }, 400);
        if (!new RegExp(`^${uuid}$`, "i").test(ids[0]))
          return json({ error: "invalid_input" }, 400);
        const budget = await d.budgets.consumeRequest(
          session,
          "media_variant_list",
        );
        if (!budget.allowed) {
          headers.set("Retry-After", String(budget.retry_after));
          return json({ error: "rate_limited" }, 429);
        }
        return json({ variants: await d.variants.list(session, ids[0]) });
      }
      const budget = await d.budgets.consumeRequest(
        session,
        "media_variant_save",
      );
      if (!budget.allowed) {
        headers.set("Retry-After", String(budget.retry_after));
        return json({ error: "rate_limited" }, 429);
      }
      if (
        new URL(request.url).search ||
        request.headers.get("content-type")?.split(";")[0].trim() !==
          "application/json"
      )
        return json({ error: "invalid_input" }, 400);
      const length = request.headers.get("content-length");
      if (
        length !== null &&
        (!/^\d+$/.test(length) || Number(length) > d.maxBodyBytes)
      )
        return json({ error: "too_large" }, 413);
      const reader = request.body?.getReader();
      if (!reader) return json({ error: "invalid_input" }, 400);
      const chunks: Uint8Array[] = [];
      let size = 0;
      try {
        for (;;) {
          const part = await reader.read();
          if (part.done) break;
          size += part.value.byteLength;
          if (size > d.maxBodyBytes) {
            await reader.cancel();
            return json({ error: "too_large" }, 413);
          }
          chunks.push(part.value);
        }
      } finally {
        reader.releaseLock();
      }
      let input: unknown;
      try {
        input = JSON.parse(
          new TextDecoder("utf-8", { fatal: true }).decode(
            Buffer.concat(chunks, size),
          ),
        );
      } catch {
        return json({ error: "invalid_input" }, 400);
      }
      return json(await d.variants.save(session, input, request.signal));
    } catch (error) {
      const reason =
        error instanceof InvalidMediaError
          ? "invalid_input"
          : error instanceof AuthProviderError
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
}
