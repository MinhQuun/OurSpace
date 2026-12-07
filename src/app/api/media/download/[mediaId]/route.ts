import { mediaOriginalDownloadHeaders } from "@/server/media-library/delivery/media-original-download-http.server";
import { mediaOriginalDownloadRuntime } from "@/server/media-library/delivery/media-original-download-runtime.server";

export const runtime = "nodejs";

export async function GET(
  request: Request,
  { params }: { params: Promise<{ mediaId: string }> },
) {
  try {
    return await mediaOriginalDownloadRuntime()(
      request,
      (await params).mediaId,
    );
  } catch {
    return Response.json(
      { error: "unavailable" },
      { status: 503, headers: mediaOriginalDownloadHeaders() },
    );
  }
}
