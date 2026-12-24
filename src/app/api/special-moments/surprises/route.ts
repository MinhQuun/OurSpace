import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { specialMomentsHttpHandler } from "@/server/special-moments/special-moments-http.server";

export const runtime = "nodejs";

function handler() {
  const auth = authRuntime();
  return specialMomentsHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    service: auth.specialMoments,
  });
}

export const GET = (request: NextRequest) => handler().GET(request);
export const POST = (request: NextRequest) => handler().POST(request);
