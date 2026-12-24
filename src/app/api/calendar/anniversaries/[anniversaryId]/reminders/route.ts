import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { coupleCalendarHttpHandler } from "@/server/couple-calendar/couple-calendar-http.server";

export const runtime = "nodejs";

function handler() {
  const auth = authRuntime();
  return coupleCalendarHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    calendar: auth.calendar,
  });
}

export async function POST(
  request: NextRequest,
  context: { params: Promise<{ anniversaryId: string }> },
) {
  const { anniversaryId } = await context.params;
  return handler().POST_ANNIVERSARY_REMINDERS(request, anniversaryId);
}
