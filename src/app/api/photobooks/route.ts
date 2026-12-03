import type { NextRequest } from "next/server";
import { authRuntime } from "../../../server/auth-runtime.server";
import { photobookHttpHandler } from "../../../server/photobook-http.server";

export const runtime = "nodejs";

function handler() {
  const auth = authRuntime();
  return photobookHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    photobooks: auth.photobook,
  });
}

export const GET = (request: NextRequest) => handler().GET(request);
export const POST = (request: NextRequest) => handler().POST(request);
