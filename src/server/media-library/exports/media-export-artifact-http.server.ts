import "server-only";
import type { MediaExportArtifactService } from "@/modules/media-library/media/exports/export-artifact.server";
import type { PairingService } from "@/modules/account-platform/pairing/service.server";
import type { SessionService } from "@/modules/account-platform/auth/session.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";
import { StorageObjectUnavailableError } from "@/server/shared/private-storage.server";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const sessionPattern = /^ourspace_session=[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/;

export function mediaExportArtifactHandler(d: {
  origin: string;
  sessions: Pick<SessionService, "actor">;
  budgets: Pick<PairingService, "consumeRequest">;
  artifacts: Pick<MediaExportArtifactService, "read">;
}) {
  if (new URL(d.origin).origin !== d.origin)
    throw new Error("Invalid export origin");
  return async (request: Request, jobId: string): Promise<Response> => {
    const headers = new Headers({
      "Cache-Control": "private, no-store, max-age=0",
      Vary: "Cookie",
      "X-Content-Type-Options": "nosniff",
      "Referrer-Policy": "no-referrer",
      "Cross-Origin-Resource-Policy": "same-origin",
      "Content-Security-Policy": "default-src 'none'; sandbox",
    });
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
        .map((v) => v.trim())
        .filter((v) => v.startsWith("ourspace_session="));
      const match =
        cookies.length === 1 ? sessionPattern.exec(cookies[0]) : null;
      if (!match || !(await d.sessions.actor(match[1])))
        return fail("unauthenticated", 401);
      const url = new URL(request.url);
      const parts = url.searchParams.getAll("part");
      const partNumber = parts.length === 0 ? 0 : Number(parts[0]);
      if (
        !uuid.test(jobId) ||
        url.searchParams.size !== parts.length ||
        parts.length > 1 ||
        (parts.length === 1 &&
          (!/^[1-9][0-9]*$/.test(parts[0]) ||
            !Number.isSafeInteger(partNumber))) ||
        request.headers.has("range")
      )
        return fail("not_found", request.headers.has("range") ? 416 : 404);
      const budget = await d.budgets.consumeRequest(
        match[1],
        "media_export_list",
      );
      if (!budget.allowed) {
        headers.set("Retry-After", String(budget.retry_after));
        return fail("rate_limited", 429);
      }
      const artifact = await d.artifacts.read(
        match[1],
        jobId,
        partNumber,
        request.signal,
      );
      if (!artifact || request.signal.aborted) return fail("not_found", 404);
      headers.set("Content-Type", "application/zip");
      headers.set(
        "Content-Disposition",
        `attachment; filename="our-space-export-${jobId}${partNumber ? `-part-${partNumber}` : ""}.zip"`,
      );
      headers.set("Content-Length", String(artifact.byteSize));
      return new Response(artifact.stream, { headers });
    } catch (error) {
      if (
        request.signal.aborted ||
        error instanceof StorageObjectUnavailableError
      )
        return fail("not_found", 404);
      if (
        error instanceof DatabaseUnavailableError &&
        error.reason === "denied"
      )
        return fail("unauthenticated", 401);
      return fail("unavailable", 503);
    }
  };
}
