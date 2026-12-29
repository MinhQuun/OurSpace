import type { NextRequest } from "next/server";
import { actionContext } from "@/server/shared/action-context.server";
import { GET as handleGet } from "@/server/account-platform/auth-api.server";

export const runtime = "nodejs";
const context = actionContext("security-activity");

export function GET(request: NextRequest) {
  return handleGet(request, context);
}
