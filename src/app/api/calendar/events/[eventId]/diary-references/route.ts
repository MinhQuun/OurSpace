import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { coupleCalendarHttpHandler } from "@/server/couple-calendar/couple-calendar-http.server";
import { type NextRequest } from "next/server";

export const dynamic = "force-dynamic";
export const runtime = "nodejs";

export async function GET(
  request: NextRequest,
  { params }: { params: Promise<{ eventId: string }> },
) {
  const { eventId } = await params;
  const auth = authRuntime();
  return coupleCalendarHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    calendar: auth.calendar,
  }).GET_DIARY_REFERENCES(request, eventId);
}
