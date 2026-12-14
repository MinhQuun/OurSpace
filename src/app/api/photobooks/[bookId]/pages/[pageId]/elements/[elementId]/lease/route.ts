import { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { photobookHttpHandler } from "@/server/photobooks/photobook-http.server";

export const runtime = "nodejs";

function handler() {
  const auth = authRuntime();
  return photobookHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    photobooks: auth.photobook,
  });
}

type Context = {
  params: Promise<{ bookId: string; pageId: string; elementId: string }>;
};

export async function POST(request: NextRequest, context: Context) {
  const { bookId, pageId, elementId } = await context.params;
  return handler().pageElementLeasePOST(request, bookId, pageId, elementId);
}

export async function PATCH(request: NextRequest, context: Context) {
  const { bookId, pageId, elementId } = await context.params;
  return handler().pageElementLeasePATCH(request, bookId, pageId, elementId);
}

export async function DELETE(request: NextRequest, context: Context) {
  const { bookId, pageId, elementId } = await context.params;
  return handler().pageElementLeaseDELETE(request, bookId, pageId, elementId);
}
