import { mediaVariantHeaders } from "@/server/media-library/delivery/media-variant-http.server";
import { mediaVariantRuntime } from "@/server/media-library/delivery/media-variant-runtime.server";

export const runtime = "nodejs";

export async function POST(request: Request) {
  try {
    return await mediaVariantRuntime()(request);
  } catch {
    return Response.json(
      { error: "unavailable" },
      { status: 503, headers: mediaVariantHeaders() },
    );
  }
}

export async function GET(request: Request) {
  try {
    return await mediaVariantRuntime()(request);
  } catch {
    return Response.json(
      { error: "unavailable" },
      { status: 503, headers: mediaVariantHeaders() },
    );
  }
}
