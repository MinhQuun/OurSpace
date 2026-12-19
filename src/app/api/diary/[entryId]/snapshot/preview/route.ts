import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { diaryHttpHandler } from "@/server/photobooks/diary-http.server";

export const runtime = "nodejs";
type Context = { params: Promise<{ entryId: string }> };

export async function POST(request: NextRequest, context: Context) {
  const { entryId } = await context.params;
  const auth = authRuntime();
  return diaryHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    diary: auth.diary,
  }).snapshotPreviewPOST(request, entryId);
}
