import "server-only";
import { createHash } from "node:crypto";
import type { NextRequest } from "next/server";
import sharp from "sharp";
import type { TravelPlannerService } from "@/modules/travel-planner/service.server";
import { PrivateStorage } from "@/server/shared/private-storage.server";

const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
const limit = Number(process.env.TRIP_DOCUMENT_MAX_BYTES ?? 5 * 1024 * 1024);

export async function validDocument(bytes: Buffer, mime: string, name: string) {
  if (
    !bytes.length ||
    bytes.length > limit ||
    !name ||
    name.length > 160 ||
    /[\\/\x00-\x1f]/.test(name)
  )
    return false;
  const ext = name.split(".").pop()?.toLowerCase();
  if (mime === "application/pdf") {
    const raw = bytes.toString("latin1");
    return (
      ext === "pdf" &&
      /^%PDF-\d\.\d/.test(raw) &&
      /\/Type\s*\/Catalog\b/.test(raw) &&
      /startxref\s+\d+\s+%%EOF\s*$/.test(raw)
    );
  }
  try {
    if (mime === "text/plain")
      return (
        ext === "txt" &&
        !new TextDecoder("utf8", { fatal: true }).decode(bytes).includes("\0")
      );
    if (mime !== "image/jpeg" && mime !== "image/png") return false;
    const image = sharp(bytes, { limitInputPixels: 24000000, failOn: "error" });
    const { format } = await image.metadata();
    if (
      mime !== "image/" + format ||
      !(ext === format || (format === "jpeg" && ext === "jpg"))
    )
      return false;
    await image.resize(1, 1).toBuffer();
    return true;
  } catch {
    return false;
  }
}

export async function serveDocument(
  req: NextRequest,
  trips: TravelPlannerService,
  token: string,
  headers: Record<string, string>,
) {
  const invalid = (status = 400) =>
    Response.json({ error: "invalid_input" }, { headers, status });
  const storage = new PrivateStorage(
    process.env.SUPABASE_STORAGE_URL ?? "",
    async () => process.env.SUPABASE_STORAGE_SERVER_TOKEN ?? "",
    limit,
  );
  if (req.method === "GET") {
    const id = req.nextUrl.searchParams.get("id") ?? "";
    const op = req.nextUrl.searchParams.get("op");
    if (!uuid.test(id) || (op !== "download" && op !== "preview"))
      return invalid();
    const location = await trips.document(token, { op, id });
    const bytes = await storage.read(location, req.signal);
    await trips.document(token, { op, id });
    const extension =
      location.mime === "text/plain" ? "txt" : location.mime.split("/")[1];
    return new Response(new Uint8Array(bytes), {
      headers: {
        ...headers,
        "Content-Type": location.mime,
        "Content-Disposition":
          (op === "download" ? "attachment" : "inline") +
          '; filename="trip-document.' +
          extension +
          '"',
        "Content-Security-Policy":
          "sandbox; default-src 'none'; frame-ancestors 'self'",
        "Cross-Origin-Resource-Policy": "same-origin",
      },
    });
  }
  const tripId = req.headers.get("x-trip-id") ?? "";
  const command = req.headers.get("x-command-id") ?? "";
  const serviceId = req.headers.get("x-service-id") || null;
  if (
    !uuid.test(tripId) ||
    !uuid.test(command) ||
    (serviceId && !uuid.test(serviceId))
  )
    return invalid();
  let name: string;
  try {
    name = decodeURIComponent(req.headers.get("x-file-name") ?? "");
  } catch {
    return invalid();
  }
  const mime = req.headers.get("content-type")?.split(";")[0] ?? "";
  const reader = req.body?.getReader();
  if (!reader) return invalid();
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    while (true) {
      const part = await reader.read();
      if (part.done) break;
      size += part.value.byteLength;
      if (size > limit) {
        await reader.cancel();
        return invalid(413);
      }
      chunks.push(part.value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = Buffer.concat(chunks);
  if (!(await validDocument(bytes, mime, name))) return invalid();
  const meta = {
    tripId,
    serviceId,
    name,
    mime,
    size,
    sha256: createHash("sha256").update(bytes).digest("hex"),
  };
  const reserved = await trips.document(
    token,
    { op: "reserve", ...meta },
    command,
  );
  if (!reserved.ready) await storage.write(reserved, bytes, req.signal);
  const saved = await trips.document(token, { op: "finish", ...meta }, command);
  return Response.json({ id: saved.id }, { headers });
}
