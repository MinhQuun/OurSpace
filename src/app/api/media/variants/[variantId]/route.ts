import { mediaVariantHeaders } from "@/server/media-library/delivery/media-variant-http.server";
import { mediaVariantRuntime } from "@/server/media-library/delivery/media-variant-runtime.server";

export const runtime = "nodejs";

export async function GET(
  request: Request,
  { params }: RouteContext<"/api/media/variants/[variantId]">,
) {
  try {
    return await mediaVariantRuntime()(request, (await params).variantId);
  } catch {
    return Response.json(
      { error: "unavailable" },
      { status: 503, headers: mediaVariantHeaders() },
    );
  }
}
