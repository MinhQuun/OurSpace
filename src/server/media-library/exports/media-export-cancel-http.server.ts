import "server-only";
import type { MediaService } from "@/modules/media-library/media/service.server";
import type { PairingService } from "@/modules/account-platform/pairing/service.server";
import type { SessionService } from "@/modules/account-platform/auth/session.server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const sessionCookie = /^ourspace_session=[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/;

export function mediaExportCancelHandler(dependencies: {
  origin: string;
  sessions: Pick<SessionService, "actor">;
  budgets: Pick<PairingService, "consumeRequest">;
  media: Pick<MediaService, "cancelExportRequest">;
}) {
  if (new URL(dependencies.origin).origin !== dependencies.origin)
    throw new Error("Invalid media export configuration");

  return async (request: Request, jobId: string): Promise<Response> => {
    const headers = new Headers({
      "Cache-Control": "private, no-store, max-age=0",
      Vary: "Cookie",
      "X-Content-Type-Options": "nosniff",
      "Referrer-Policy": "no-referrer",
      "Cross-Origin-Resource-Policy": "same-origin",
    });
    const json = (value: unknown, status = 200) =>
      Response.json(value, { status, headers });
    try {
      if (request.method !== "POST") {
        headers.set("Allow", "POST");
        return json({ error: "method_not_allowed" }, 405);
      }
      const url = new URL(request.url);
      const origin = request.headers.get("origin");
      if (
        request.headers.get("sec-fetch-site") === "cross-site" ||
        (origin !== null && origin !== dependencies.origin) ||
        origin !== dependencies.origin
      ) return json({ error: "forbidden" }, 403);
      if (url.search || url.hash || !uuid.test(jobId))
        return json({ error: "not_found" }, 404);

      const cookies = (request.headers.get("cookie") ?? "")
        .split(";")
        .map((value) => value.trim())
        .filter((value) => value.startsWith("ourspace_session="));
      const session =
        cookies.length === 1 ? sessionCookie.exec(cookies[0])?.[1] : undefined;
      if (!session || !(await dependencies.sessions.actor(session)))
        return json({ error: "unauthenticated" }, 401);

      // Cancellation shares the bounded mutation budget with export creation.
      const budget = await dependencies.budgets.consumeRequest(
        session,
        "media_export_request",
      );
      if (!budget.allowed) {
        headers.set("Retry-After", String(budget.retry_after));
        return json({ error: "rate_limited" }, 429);
      }
      const cancelled = await dependencies.media.cancelExportRequest(session, jobId);
      if (!cancelled) return json({ error: "not_cancellable" }, 409);
      return json({ jobId, status: "cancelled" });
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
            : 503,
      );
    }
  };
}
