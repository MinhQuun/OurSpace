import "server-only";
import type { MediaOriginalDownloadService } from "@/modules/media-library/media/delivery/original-download.server";
import type { SessionService } from "@/modules/account-platform/auth/session.server";
import type { PairingService } from "@/modules/account-platform/pairing/service.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";

const uuid = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}";
const mediaIdPattern = new RegExp(`^${uuid}$`, "i");
const sessionPattern = new RegExp(
  `^ourspace_session=${uuid}:([A-Za-z0-9_-]{43})$`,
);

export function mediaOriginalDownloadHeaders() {
  return new Headers({
    "Cache-Control": "private, no-store, max-age=0",
    Vary: "Cookie",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "Cross-Origin-Resource-Policy": "same-origin",
    "Content-Security-Policy": "default-src 'none'; sandbox",
  });
}

function disposition(filename: string) {
  const safe = Array.from(filename.normalize("NFC"))
    .filter((char) => !/[\\/\u0000-\u001f\u007f]/.test(char))
    .join("")
    .trim()
    .slice(0, 160) || "original";
  const fallback = safe.replace(/[^\x20-\x7e]|["\\]/g, "_") || "original";
  const encoded = encodeURIComponent(safe).replace(/[!'()*]/g, (char) =>
    `%${char.charCodeAt(0).toString(16).toUpperCase()}`,
  );
  return `attachment; filename="${fallback}"; filename*=UTF-8''${encoded}`;
}

export function mediaOriginalDownloadHandler(d: {
  origin: string;
  sessions: Pick<SessionService, "actor">;
  budgets: Pick<PairingService, "consumeRequest">;
  downloads: Pick<MediaOriginalDownloadService, "read">;
}) {
  if (new URL(d.origin).origin !== d.origin)
    throw new Error("Invalid download origin");
  return async (request: Request, mediaId: string): Promise<Response> => {
    const headers = mediaOriginalDownloadHeaders();
    const fail = (error: string, status: number) =>
      Response.json({ error }, { status, headers });
    try {
      if (request.method !== "GET") {
        headers.set("Allow", "GET");
        return fail("method_not_allowed", 405);
      }
      if (
        request.headers.get("sec-fetch-site") === "cross-site" ||
        request.headers.get("sec-fetch-site") === "same-site" ||
        (request.headers.has("origin") &&
          request.headers.get("origin") !== d.origin)
      )
        return fail("forbidden", 403);
      const cookies = (request.headers.get("cookie") ?? "")
        .split(";")
        .map((value) => value.trim())
        .filter((value) => value.startsWith("ourspace_session="));
      const match =
        cookies.length === 1 ? sessionPattern.exec(cookies[0]) : null;
      if (!match || !(await d.sessions.actor(match[1])))
        return fail("unauthenticated", 401);
      const budget = await d.budgets.consumeRequest(
        match[1],
        "media_original_download",
      );
      if (!budget.allowed) {
        headers.set("Retry-After", String(budget.retry_after));
        return fail("rate_limited", 429);
      }
      if (
        new URL(request.url).search ||
        !mediaIdPattern.test(mediaId)
      )
        return fail("invalid_input", 400);
      if (request.headers.has("range"))
        return fail("range_not_supported", 416);
      const download = await d.downloads.read(
        match[1],
        mediaId,
        request.signal,
      );
      if (!download || request.signal.aborted) return fail("not_found", 404);
      headers.set("Content-Type", "application/octet-stream");
      headers.set("Content-Disposition", disposition(download.filename));
      headers.set("Content-Length", String(download.bytes.length));
      return new Response(new Uint8Array(download.bytes), { headers });
    } catch (error) {
      if (
        error instanceof DatabaseUnavailableError &&
        error.reason === "denied"
      )
        return fail("unauthenticated", 401);
      return fail("unavailable", 503);
    }
  };
}
