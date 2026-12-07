import "server-only";
import type { MediaUploadService } from "@/modules/media-library/media/uploads/upload.server";
import { InvalidMediaError } from "@/modules/media-library/media/images/validate-image";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";
import type { SessionService } from "@/modules/account-platform/auth/session.server";
import type { PairingService } from "@/modules/account-platform/pairing/service.server";
export function mediaUploadHandler(d: {
  origin: string;
  maxBytes: number;
  uploads: MediaUploadService;
  sessions: Pick<SessionService, "actor">;
  budgets: Pick<PairingService, "consumeRequest">;
}) {
  if (
    new URL(d.origin).origin !== d.origin ||
    !Number.isSafeInteger(d.maxBytes) ||
    d.maxBytes < 1
  )
    throw new Error("Invalid upload config");
  return async (request: Request): Promise<Response> => {
    const headers = new Headers({
      "Cache-Control": "no-store",
      Vary: "Cookie",
      "X-Content-Type-Options": "nosniff",
      "Referrer-Policy": "no-referrer",
    });
    const json = (value: unknown, status = 200) =>
      Response.json(value, { status, headers });
    try {
      const method = request.method;
      if (!["POST", "GET", "PUT", "DELETE", "PATCH"].includes(method)) {
        headers.set("Allow", "GET, POST, PUT, DELETE, PATCH");
        return json({ error: "method_not_allowed" }, 405);
      }
      const origin = request.headers.get("origin");
      if (
        request.headers.get("sec-fetch-site") === "cross-site" ||
        (method !== "GET"
          ? origin !== d.origin
          : origin !== null && origin !== d.origin)
      )
        return json({ error: "forbidden" }, 403);
      const cookies = (request.headers.get("cookie") ?? "")
        .split(";")
        .map((s) => s.trim())
        .filter((s) => s.startsWith("ourspace_session="));
      const match =
        cookies.length === 1
          ? /^ourspace_session=[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/.exec(
              cookies[0],
            )
          : null;
      if (!match || !(await d.sessions.actor(match[1])))
        return json({ error: "unauthenticated" }, 401);
      const action =
        method === "PATCH"
          ? "media_upload_reuse"
          : method === "POST"
            ? "media_upload_begin"
            : method === "GET"
              ? "media_upload_status"
              : method === "DELETE"
                ? "media_upload_cancel"
                : "media_upload_bytes";
      const budget = await d.budgets.consumeRequest(match[1], action);
      if (!budget.allowed) {
        headers.set("Retry-After", String(budget.retry_after));
        return json({ error: "rate_limited" }, 429);
      }
      const url = new URL(request.url),
        ids = url.searchParams.getAll("uploadId");
      if (method === "GET" && ids.length === 0) {
        const cursors = url.searchParams.getAll("after");
        if (
          cursors.length > 1 ||
          [...url.searchParams.keys()].some((k) => k !== "after")
        )
          return json({ error: "invalid_input" }, 400);
        return json(await d.uploads.pending(match[1], cursors[0]));
      }
      if (method === "GET" && url.searchParams.has("duplicates")) {
        const modes = url.searchParams.getAll("duplicates"),
          cursors = url.searchParams.getAll("after");
        if (
          ids.length !== 1 ||
          modes.length !== 1 ||
          modes[0] !== "true" ||
          cursors.length > 1 ||
          [...url.searchParams.keys()].some(
            (k) => !["uploadId", "duplicates", "after"].includes(k),
          )
        )
          return json({ error: "invalid_input" }, 400);
        return json(await d.uploads.duplicates(match[1], ids[0], cursors[0]));
      }
      if (
        method === "POST"
          ? !!url.search
          : ids.length !== 1 ||
            [...url.searchParams.keys()].some((k) => k !== "uploadId")
      )
        return json({ error: "invalid_input" }, 400);
      if (method === "GET")
        return json(await d.uploads.status(match[1], ids[0]));
      if (method === "DELETE") {
        const reader = request.body?.getReader();
        if (reader) {
          try {
            for (;;) {
              const part = await reader.read();
              if (part.done) break;
              if (part.value.byteLength) {
                await reader.cancel();
                return json({ error: "invalid_input" }, 400);
              }
            }
          } finally {
            reader.releaseLock();
          }
        }
        return json(await d.uploads.cancel(match[1], ids[0]));
      }

      if (
        request.headers.get("content-type")?.split(";")[0].trim() !==
        (method !== "PUT" ? "application/json" : "application/octet-stream")
      )
        return json({ error: "invalid_input" }, 400);
      if (
        method === "PUT" &&
        (await d.uploads.status(match[1], ids[0])).state === "cancelled"
      )
        return json({ error: "denied" }, 403);
      if (
        method === "PUT" &&
        (await d.uploads.status(match[1], ids[0])).state === "reused"
      )
        return json({ error: "conflict" }, 409);
      const limit = method !== "PUT" ? 4096 : d.maxBytes;
      const length = request.headers.get("content-length");
      if (length !== null && (!/^\d+$/.test(length) || Number(length) > limit))
        return json({ error: "too_large" }, 413);
      const reader = request.body?.getReader();
      if (!reader) return json({ error: "invalid_input" }, 400);
      const chunks: Uint8Array[] = [];
      let size = 0;
      try {
        for (;;) {
          const part = await reader.read();
          if (part.done) break;
          size += part.value.length;
          if (size > limit) {
            await reader.cancel();
            return json({ error: "too_large" }, 413);
          }
          chunks.push(part.value);
        }
      } finally {
        reader.releaseLock();
      }
      const bytes = Buffer.concat(chunks, size);
      if (method === "PUT")
        return json(
          await d.uploads.upload(match[1], ids[0], bytes, request.signal),
        );
      let input: unknown;
      try {
        input = JSON.parse(
          new TextDecoder("utf-8", { fatal: true }).decode(bytes),
        );
      } catch {
        return json({ error: "invalid_input" }, 400);
      }
      if (method === "PATCH")
        return json(await d.uploads.resolve(match[1], ids[0], input));
      return json(
        await d.uploads.begin(
          match[1],
          input as Parameters<MediaUploadService["begin"]>[1],
        ),
      );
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
