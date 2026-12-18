import { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { photobookHttpHandler } from "@/server/photobooks/photobook-http.server";

export const runtime = "nodejs";

export async function POST(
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
  }).pageStickerPOST(request, bookId, pageId);
}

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
  }).pageStickerPATCH(request, bookId, pageId);
}
