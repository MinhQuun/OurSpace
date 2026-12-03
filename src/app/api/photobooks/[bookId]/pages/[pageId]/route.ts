import { NextRequest } from "next/server";
import { authRuntime } from "../../../../../../server/auth-runtime.server";
import { photobookHttpHandler } from "../../../../../../server/photobook-http.server";

export const runtime = "nodejs";

export async function PATCH(
  request: NextRequest,
  context: { params: Promise<{ bookId: string; pageId: string }> },
) {
  const { bookId, pageId } = await context.params;
  const auth = authRuntime();
  return photobookHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    photobooks: auth.photobook,
  }).pageTextPATCH(request, bookId, pageId);
}

export async function DELETE(
  request: NextRequest,
  context: { params: Promise<{ bookId: string; pageId: string }> },
) {
  const { bookId, pageId } = await context.params;
  const auth = authRuntime();
  return photobookHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    photobooks: auth.photobook,
  }).pageDELETE(request, bookId, pageId);
}
