import "server-only";
import { timingSafeEqual } from "node:crypto";
import type { MediaExportWorker } from "../modules/m02/media/export-worker.server";

export function mediaExportWorkerHandler(d: {
  token: string;
  worker: Pick<MediaExportWorker, "processNext">;
}) {
  if (!/^[A-Za-z0-9_-]{43,}$/.test(d.token))
    throw new Error("Invalid media export worker token configuration");
  return async (request: Request): Promise<Response> => {
    const json = (body: unknown, status = 200) => Response.json(body, {
      status,
      headers: {
        "Cache-Control": "no-store",
        "X-Content-Type-Options": "nosniff",
      },
    });
    if (request.method !== "POST")
      return new Response(null, { status: 405, headers: { Allow: "POST" } });
    if (new URL(request.url).search || request.headers.has("cookie") || request.body)
      return json({ error: "invalid_request" }, 400);
    const authorization = request.headers.get("authorization") ?? "";
    const supplied = authorization.startsWith("Bearer ") ? authorization.slice(7) : "";
    const expectedBytes = Buffer.from(d.token);
    const suppliedBytes = Buffer.from(supplied);
    if (suppliedBytes.length !== expectedBytes.length ||
      !timingSafeEqual(suppliedBytes.length === expectedBytes.length ? suppliedBytes : expectedBytes, expectedBytes))
      return json({ error: "unauthenticated" }, 401);
    try {
      return json({ result: await d.worker.processNext() });
    } catch {
      return json({ error: "unavailable" }, 503);
    }
  };
}
