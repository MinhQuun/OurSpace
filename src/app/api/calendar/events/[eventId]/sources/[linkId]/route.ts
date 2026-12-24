import type { NextRequest } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { coupleCalendarHttpHandler } from "@/server/couple-calendar/couple-calendar-http.server";

export const runtime = "nodejs";

export async function GET(request: NextRequest, context: { params: Promise<{ eventId: string; linkId: string }> }) {
  const { eventId, linkId } = await context.params;
  const auth = authRuntime();
  return coupleCalendarHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    calendar: auth.calendar,
  }).GET_SOURCE_LINK(request, eventId, linkId);
}

export async function PATCH(request: NextRequest, context: { params: Promise<{ eventId: string; linkId: string }> }) {
  const { eventId, linkId } = await context.params;
  const auth = authRuntime();
  return coupleCalendarHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    calendar: auth.calendar,
  }).PATCH_SOURCE_LINK(request, eventId, linkId);
}

export async function DELETE(request: NextRequest, context: { params: Promise<{ eventId: string; linkId: string }> }) {
  const { eventId, linkId } = await context.params;
  const auth = authRuntime();
  return coupleCalendarHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    calendar: auth.calendar,
  }).DELETE_SOURCE_LINK(request, eventId, linkId);
}
