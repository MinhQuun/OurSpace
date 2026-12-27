import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { specialMomentsHttpHandler } from "@/server/special-moments/special-moments-http.server";

export function workspaceRoute(kind: string) {
  const handler = () => {
    const auth = authRuntime();
    return specialMomentsHttpHandler({
      origin: auth.origin,
      sessions: auth.sessions,
      budgets: auth.pairing,
      service: auth.specialMoments,
    });
  };
  return {
    GET: (request: NextRequest) => handler().WORKSPACE(request, kind),
    POST: (request: NextRequest) => handler().WORKSPACE(request, kind),
  };
}
