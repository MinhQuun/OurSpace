import { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { photobookHttpHandler } from "@/server/photobooks/photobook-http.server";

export const runtime = "nodejs";

export async function GET(
  request: NextRequest,
  context: { params: Promise<{ bookId: string }> },
) {
  const { bookId } = await context.params;
  const auth = authRuntime();
  return photobookHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    photobooks: auth.photobook,
  }).publishGrantGET(request, bookId);
}

export async function POST(
  request: NextRequest,
  context: { params: Promise<{ bookId: string }> },
) {
  const { bookId } = await context.params;
  const auth = authRuntime();
  return photobookHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    photobooks: auth.photobook,
  }).publishGrantPOST(request, bookId);
}
