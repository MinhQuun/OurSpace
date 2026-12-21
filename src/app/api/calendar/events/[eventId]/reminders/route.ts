import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { coupleCalendarHttpHandler } from "@/server/couple-calendar/couple-calendar-http.server";

export const runtime = "nodejs";

async function reminders(request: NextRequest, context: { params: Promise<{ eventId: string }> }) {
  const { eventId } = await context.params;
  const auth = authRuntime();
  return coupleCalendarHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    calendar: auth.calendar,
  }).REMINDERS(request, eventId);
}

export { reminders as GET, reminders as POST };
