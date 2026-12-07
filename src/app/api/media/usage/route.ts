import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { mediaUsageHttpHandler } from "@/server/media-library/delivery/media-usage-http.server";

export const runtime = "nodejs";

function handler() {
  const auth = authRuntime();
  return mediaUsageHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    media: auth.media,
  });
}

export const GET = (request: NextRequest) => handler().GET(request);
export const POST = (request: NextRequest) => handler().POST(request);
