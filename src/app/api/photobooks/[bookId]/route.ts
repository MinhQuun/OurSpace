import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { photobookHttpHandler } from "@/server/photobooks/photobook-http.server";

export const runtime = "nodejs";
type Context = { params: Promise<{ bookId: string }> };

export async function GET(request: NextRequest, context: Context) {
  const { bookId } = await context.params;
  const auth = authRuntime();
  return photobookHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    photobooks: auth.photobook,
  }).detailGET(request, bookId);
}
