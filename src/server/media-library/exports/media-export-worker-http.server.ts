import "server-only";
import { timingSafeEqual } from "node:crypto";
import type { MediaExportWorker } from "@/modules/media-library/media/exports/export-worker.server";

async function hasRequestBody(request: Request) {
  if (!request.body) return false;
  if (request.headers.has("transfer-encoding")) return true;
  const contentLength = request.headers.get("content-length");
  if (contentLength !== null) {
    if (!/^[0-9]+$/.test(contentLength)) return true;
    if (Number(contentLength) > 0) return true;
  }
  try {
    const reader = request.body.getReader();
    try {
      while (true) {
        const { done, value } = await reader.read();
        if (done) return false;
        if (value?.byteLength) return true;
      }
    } finally {
      await reader.cancel().catch(() => undefined);
    }
  } catch {
    return true;
  }
}

export function mediaExportWorkerHandler(d: {
  token: string;
  worker: Pick<MediaExportWorker, "processNext">;
}) {
  if (!/^[A-Za-z0-9_-]{43,}$/.test(d.token))
    throw new Error("Invalid media export worker token configuration");
  return async (request: Request): Promise<Response> => {
    const json = (body: unknown, status = 200) =>
      Response.json(body, {
        status,
        headers: {
          "Cache-Control": "no-store",
          "X-Content-Type-Options": "nosniff",
        },
      });
    if (request.method !== "POST")
      return new Response(null, { status: 405, headers: { Allow: "POST" } });
    if (
      new URL(request.url).search ||
      request.headers.has("cookie") ||
      (await hasRequestBody(request))
    )
      return json({ error: "invalid_request" }, 400);
    const authorization = request.headers.get("authorization") ?? "";
    const supplied = authorization.startsWith("Bearer ")
      ? authorization.slice(7)
      : "";
    const expectedBytes = Buffer.from(d.token);
    const suppliedBytes = Buffer.from(supplied);
    if (
      suppliedBytes.length !== expectedBytes.length ||
      !timingSafeEqual(
        suppliedBytes.length === expectedBytes.length
          ? suppliedBytes
          : expectedBytes,
        expectedBytes,
      )
    )
      return json({ error: "unauthenticated" }, 401);
    try {
      return json({ result: await d.worker.processNext() });
    } catch {
      return json({ error: "unavailable" }, 503);
    }
  };
}
