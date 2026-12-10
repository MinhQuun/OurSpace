import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { photobookHttpHandler } from "@/server/photobooks/photobook-http.server";

export const runtime = "nodejs";

export async function GET(
  request: NextRequest,
  context: RouteContext<"/api/photobooks/[bookId]/history/[publicationId]">,
) {
  const { bookId, publicationId } = await context.params;
  const auth = authRuntime();
  return photobookHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    photobooks: auth.photobook,
  }).publicationGET(request, bookId, publicationId);
}

export async function POST(
  request: NextRequest,
  context: RouteContext<"/api/photobooks/[bookId]/history/[publicationId]">,
) {
  const { bookId, publicationId } = await context.params;
  const auth = authRuntime();
  return photobookHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    photobooks: auth.photobook,
  }).publicationRestorePOST(request, bookId, publicationId);
}
