import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { photobookHttpHandler } from "@/server/photobooks/photobook-http.server";

type Context = {
  params: Promise<{ bookId: string; pageId: string; elementId: string }>;
};

export async function PATCH(request: NextRequest, { params }: Context) {
  const { bookId, pageId, elementId } = await params;
  const auth = authRuntime();
  return photobookHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    photobooks: auth.photobook,
  }).pageImageStylePATCH(request, bookId, pageId, elementId);
}
