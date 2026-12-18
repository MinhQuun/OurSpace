import "server-only";
import type { MediaService } from "@/modules/media-library/media/service.server";
import type { PairingService } from "@/modules/account-platform/pairing/service.server";
import type { SessionService } from "@/modules/account-platform/auth/session.server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const sessionCookie = /^ourspace_session=[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/;

export function mediaExportHeaders() {
  return new Headers({
    "Cache-Control": "private, no-store, max-age=0",
    Vary: "Cookie",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "Cross-Origin-Resource-Policy": "same-origin",
  });
}

export function mediaExportHandler(dependencies: {
  origin: string;
  maxBodyBytes: number;
  sessions: Pick<SessionService, "actor">;
  budgets: Pick<PairingService, "consumeRequest">;
  media: Pick<MediaService, "createExportRequest" | "listExportRequests">;
}) {
  if (
    new URL(dependencies.origin).origin !== dependencies.origin ||
    !Number.isSafeInteger(dependencies.maxBodyBytes) ||
    dependencies.maxBodyBytes < 256 ||
    dependencies.maxBodyBytes > 262144
  )
    throw new Error("Invalid media export configuration");

  return async (request: Request): Promise<Response> => {
    const headers = mediaExportHeaders();
    const json = (value: unknown, status = 200) =>
      Response.json(value, { status, headers });
    try {
      if (request.method !== "GET" && request.method !== "POST") {
        headers.set("Allow", "GET, POST");
        return json({ error: "method_not_allowed" }, 405);
      }
      const url = new URL(request.url);
      const origin = request.headers.get("origin");
      if (
        request.headers.get("sec-fetch-site") === "cross-site" ||
        (origin !== null && origin !== dependencies.origin) ||
        (request.method === "POST" && origin !== dependencies.origin)
      )
        return json({ error: "forbidden" }, 403);

      const cookies = (request.headers.get("cookie") ?? "")
        .split(";")
        .map((value) => value.trim())
        .filter((value) => value.startsWith("ourspace_session="));
      const session =
        cookies.length === 1 ? sessionCookie.exec(cookies[0])?.[1] : undefined;
      if (!session || !(await dependencies.sessions.actor(session)))
        return json({ error: "unauthenticated" }, 401);

      if (request.method === "GET") {
        if (url.search || url.hash)
          return json({ error: "invalid_input" }, 400);
        const budget = await dependencies.budgets.consumeRequest(
          session,
          "media_export_list",
        );
        if (!budget.allowed) {
          headers.set("Retry-After", String(budget.retry_after));
          return json({ error: "rate_limited" }, 429);
        }
        return json({
          jobs: await dependencies.media.listExportRequests(session),
        });
      }

      if (
        url.search ||
        request.headers.get("content-type")?.split(";")[0].trim() !==
          "application/json"
      )
        return json({ error: "invalid_input" }, 400);
      const contentLength = request.headers.get("content-length");
      if (
        contentLength !== null &&
        (!/^\d+$/.test(contentLength) ||
          Number(contentLength) > dependencies.maxBodyBytes)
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
          if (size > dependencies.maxBodyBytes) {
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
      if (!input || typeof input !== "object" || Array.isArray(input))
        return json({ error: "invalid_input" }, 400);
      const value = input as Record<string, unknown>;
      const keys = Object.keys(value).sort().join(",");
      if (
        ![
          "albumId,commandId,scope",
          "albumId,commandId,scope,variantChoices",
          "commandId,mediaIds,scope",
          "commandId,mediaIds,scope,variantChoices",
          "commandId,scope",
          "commandId,scope,variantChoices",
        ].includes(keys) ||
        typeof value.commandId !== "string" ||
        !uuid.test(value.commandId) ||
        (value.scope !== "album" &&
          value.scope !== "selection" &&
          value.scope !== "library") ||
        (value.scope === "library" &&
          !["commandId,scope", "commandId,scope,variantChoices"].includes(keys))
      )
        return json({ error: "invalid_input" }, 400);

      const albumScope = value.scope === "album";
      const libraryScope = value.scope === "library";
      if (
        (albumScope &&
          (typeof value.albumId !== "string" || !uuid.test(value.albumId))) ||
        (!albumScope &&
          !libraryScope &&
          (!Array.isArray(value.mediaIds) ||
            value.mediaIds.length < 1 ||
            value.mediaIds.length > 100 ||
            value.mediaIds.some(
              (id) => typeof id !== "string" || !uuid.test(id),
            ) ||
            new Set(value.mediaIds).size !== value.mediaIds.length))
      )
        return json({ error: "invalid_input" }, 400);

      const variantChoices = value.variantChoices ?? [];
      if (
        !Array.isArray(variantChoices) ||
        variantChoices.length > 1000 ||
        variantChoices.some(
          (choice) =>
            !choice ||
            typeof choice !== "object" ||
            Array.isArray(choice) ||
            Object.keys(choice).sort().join(",") !== "mediaId,variantId" ||
            typeof choice.mediaId !== "string" ||
            !uuid.test(choice.mediaId) ||
            typeof choice.variantId !== "string" ||
            !uuid.test(choice.variantId),
        ) ||
        new Set(
          variantChoices.map((choice) =>
            choice && typeof choice === "object" && "mediaId" in choice
              ? choice.mediaId
              : "",
          ),
        ).size !== variantChoices.length ||
        (value.scope === "selection" &&
          variantChoices.some(
            (choice) =>
              !Array.isArray(value.mediaIds) ||
              !value.mediaIds.includes((choice as { mediaId: string }).mediaId),
          ))
      )
        return json({ error: "invalid_input" }, 400);

      const budget = await dependencies.budgets.consumeRequest(
        session,
        "media_export_request",
      );
      if (!budget.allowed) {
        headers.set("Retry-After", String(budget.retry_after));
        return json({ error: "rate_limited" }, 429);
      }
      const scope = value.scope;
      const jobId = await dependencies.media.createExportRequest(session, {
        commandId: value.commandId,
        scope,
        albumId: albumScope ? (value.albumId as string) : null,
        mediaIds:
          albumScope || libraryScope ? [] : (value.mediaIds as string[]),
        variantChoices: variantChoices as Array<{
          mediaId: string;
          variantId: string;
        }>,
      });
      return json({ jobId, scope, status: "queued" }, 202);
    } catch (error) {
      const code =
        error && typeof error === "object" && "code" in error
          ? String(error.code)
          : "";
      const reason =
        error instanceof AuthProviderError
          ? error.kind
          : error instanceof DatabaseUnavailableError
            ? error.reason
            : code === "23505"
              ? "conflict"
              : code === "42501"
                ? "denied"
                : code === "22023"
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
  };
}
