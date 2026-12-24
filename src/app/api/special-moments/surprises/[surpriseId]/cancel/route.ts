import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { specialMomentsHttpHandler } from "@/server/special-moments/special-moments-http.server";

export const runtime = "nodejs";

export async function POST(request: NextRequest, context: { params: Promise<{ surpriseId: string }> }) {
  const { surpriseId } = await context.params;
  const auth = authRuntime();
  return specialMomentsHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    service: auth.specialMoments,
  }).POST_CANCEL(request, surpriseId);
}
