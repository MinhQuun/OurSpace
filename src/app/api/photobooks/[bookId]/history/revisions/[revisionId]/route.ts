import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { photobookHttpHandler } from "@/server/photobooks/photobook-http.server";

export const runtime = "nodejs";

export async function GET(
  request: NextRequest,
  context: RouteContext<
    "/api/photobooks/[bookId]/history/revisions/[revisionId]"
  >,
) {
  const { bookId, revisionId } = await context.params;
  const auth = authRuntime();
  return photobookHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    photobooks: auth.photobook,
  }).draftRevisionGET(request, bookId, revisionId);
}

export async function POST(
  request: NextRequest,
  context: RouteContext<
    "/api/photobooks/[bookId]/history/revisions/[revisionId]"
  >,
) {
  const { bookId, revisionId } = await context.params;
  const auth = authRuntime();
  return photobookHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    photobooks: auth.photobook,
  }).draftRevisionRestorePOST(request, bookId, revisionId);
}
