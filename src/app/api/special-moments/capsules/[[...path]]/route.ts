import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { specialMomentsHttpHandler } from "@/server/special-moments/special-moments-http.server";

export const runtime = "nodejs";

async function handle(
  request: NextRequest,
  context: { params: Promise<{ path?: string[] }> },
) {
  const { path = [] } = await context.params;
  const auth = authRuntime();
  const handler = specialMomentsHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    service: auth.specialMoments,
  });
  if (request.method === "GET" && path.length === 3 && path[1] === "items")
    return handler.ASSET(request, path[0], path[2]);
  if (path.length > 1) return new Response(null, { status: 404 });
  return handler.CAPSULE(request, path[0]);
}

export { handle as GET, handle as POST };
