import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { diaryHttpHandler } from "@/server/photobooks/diary-http.server";
import type { NextRequest } from "next/server";

export const runtime = "nodejs";

type RouteContext = { params: Promise<{ entryId: string }> };

function handler() {
  const auth = authRuntime();
  return diaryHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    diary: auth.diary,
  });
}

export async function GET(request: NextRequest, context: RouteContext) {
  return handler().mediaGET(request, (await context.params).entryId);
}

export async function POST(request: NextRequest, context: RouteContext) {
  return handler().mediaPOST(request, (await context.params).entryId);
}

export async function DELETE(request: NextRequest, context: RouteContext) {
  return handler().mediaDELETE(request, (await context.params).entryId);
}
