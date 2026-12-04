import type { NextRequest } from "next/server";
import { actionContext } from "@/app/api/_shared/action-context";
import { GET as handleGet, POST as handlePost } from "../_handlers/route";

export const runtime = "nodejs";
const context = actionContext("revoke-other-sessions");

export function GET(request: NextRequest) {
  return handleGet(request, context);
}

export function POST(request: NextRequest) {
  return handlePost(request, context);
}
