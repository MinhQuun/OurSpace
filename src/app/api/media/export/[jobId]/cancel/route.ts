import { mediaExportCancelHandler } from "@/server/media-library/exports/media-export-cancel-http.server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";

export const runtime = "nodejs";

export async function POST(
  request: Request,
  context: { params: Promise<{ jobId: string }> },
) {
  const { jobId } = await context.params;
  const auth = authRuntime();
  return mediaExportCancelHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    media: auth.media,
  })(request, jobId);
}
