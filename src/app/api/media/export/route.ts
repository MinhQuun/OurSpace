import { mediaExportHandler } from "@/server/media-library/exports/media-export-http.server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";

export const runtime = "nodejs";

export async function GET(request: Request) {
  const auth = authRuntime();
  return mediaExportHandler({
    origin: auth.origin,
    maxBodyBytes: 256 * 1024,
    sessions: auth.sessions,
    budgets: auth.pairing,
    media: auth.media,
  })(request);
}

export async function POST(request: Request) {
  const auth = authRuntime();
  return mediaExportHandler({
    origin: auth.origin,
    maxBodyBytes: 256 * 1024,
    sessions: auth.sessions,
    budgets: auth.pairing,
    media: auth.media,
  })(request);
}
