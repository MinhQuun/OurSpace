import type { NextRequest } from "next/server";
import { actionContext } from "@/server/shared/action-context.server";
import {
  GET as handleGet,
  POST as handlePost,
} from "@/server/account-platform/notifications-api.server";

export const runtime = "nodejs";
const context = actionContext("preferences_update");

export function GET(request: NextRequest) {
  return handleGet(request, context);
}

export function POST(request: NextRequest) {
  return handlePost(request, context);
}
