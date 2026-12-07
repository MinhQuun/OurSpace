import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { diaryHttpHandler } from "@/server/photobooks/diary-http.server";

export const runtime = "nodejs";

function handler() {
  const auth = authRuntime();
  return diaryHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    diary: auth.diary,
  });
}

export const GET = (request: NextRequest) => handler().GET(request);
export const POST = (request: NextRequest) => handler().POST(request);
