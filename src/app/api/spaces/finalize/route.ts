import type { NextRequest } from "next/server";
import { actionContext } from "@/server/shared/action-context.server";
import { POST as handlePost } from "@/server/account-platform/spaces-api.server";

export const runtime = "nodejs";
const context = actionContext("finalize");

export function POST(request: NextRequest) {
  return handlePost(request, context);
}
