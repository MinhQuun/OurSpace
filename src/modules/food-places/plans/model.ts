import type { Access } from "../directory";

export type PlanStatus =
  | "idea"
  | "scheduled"
  | "postponed"
  | "completed"
  | "cancelled";

export type PlanPlace =
  | {
      id: string;
      name: string;
      branch?: string;
      categories?: string[];
      area?: string;
      address?: string;
    }
  | { unavailable: true };

export type PlanCollectionRef = {
  id: string;
  name: string;
  wishlist: boolean;
};

export type PlanParticipant = {
  account: string;
  name: string;
  role: "creator" | "partner";
  state: "confirmed" | "proposed";
};

export type PlanCalendarReview = {
  state: "linked" | "pending_sync" | "conflict";
  linkVersion: number;
  eventVersion: number;
  sourceVersion: number;
  lastConfirmedEventVersion: number | null;
  lastConfirmedSourceVersion: number | null;
  proposal: unknown[] | null;
  proposalStale: boolean;
  canResolve: boolean;
  canPropose: boolean;
};

export type PlanCalendarEvent = {
  id: string;
  version: number;
  title: string;
  category: string;
  status: string;
  isAllDay: boolean;
  startDate: string;
  endDate: string | null;
  timeZone: string | null;
  startLocal: string | null;
  endLocal: string | null;
  startAt: string | null;
  endAt: string | null;
  link: string;
  linkVersion: number;
  linkState: "linked" | "pending_sync" | "conflict";
  review: PlanCalendarReview | null;
};

export type PlanDetail = Access & {
  name: string;
  status: PlanStatus;
  notes: string;
  budget: number | null;
  statusChangedAt: string;
  updated: string;
  place: PlanPlace;
  collection: PlanCollectionRef | null;
  participants: PlanParticipant[];
  calendar: PlanCalendarEvent | { unavailable: true } | null;
};

export type PlanSummary = PlanDetail;

export type CollectionOption = {
  id: string;
  name: string;
  wishlist: boolean;
  archived: boolean;
};

export const planStatusLabels: Record<PlanStatus, string> = {
  idea: "Ý tưởng",
  scheduled: "Đã lên lịch",
  postponed: "Đã hoãn",
  completed: "Hoàn thành",
  cancelled: "Đã hủy",
};

export function planStatusLabel(status: PlanStatus) {
  return planStatusLabels[status] ?? status;
}

export function isUnavailableCalendar(
  calendar: PlanDetail["calendar"],
): calendar is { unavailable: true } {
  return !!calendar && "unavailable" in calendar;
}

export function isUnavailablePlace(
  place: PlanPlace,
): place is { unavailable: true } {
  return "unavailable" in place;
}

export function formatLocalDateTime(value?: string | null) {
  if (!value) return "";
  const match = /^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})/.exec(value);
  if (!match) return value;
  const [, year, month, day, hour, minute] = match;
  return `${day}/${month}/${year} · ${hour}:${minute}`;
}

export function formatPlanEventTime(calendar: PlanCalendarEvent) {
  if (calendar.isAllDay) {
    const start = formatLocalDateTime(calendar.startDate + "T00:00");
    return calendar.endDate
      ? `${start} – ${formatLocalDateTime(calendar.endDate + "T00:00")}`
      : start;
  }
  const start = formatLocalDateTime(calendar.startLocal);
  const end = calendar.endLocal
    ? " – " + formatLocalDateTime(calendar.endLocal)
    : "";
  return `${start}${end} (${calendar.timeZone ?? "UTC"})`;
}

export function formatProposal(proposal: unknown[] | null) {
  if (!proposal || proposal.length !== 10) return "";
  if (proposal[0] === true) {
    const start = formatLocalDateTime(String(proposal[1]) + "T00:00");
    const end = proposal[2] ? " – " + String(proposal[2]) : "";
    return start + end;
  }
  const start = formatLocalDateTime(String(proposal[4]));
  const end = proposal[7] ? " – " + formatLocalDateTime(String(proposal[7])) : "";
  return `${start}${end} (${String(proposal[3])})`;
}

export const planTimeZones = [
  "Asia/Ho_Chi_Minh",
  "UTC",
  "America/New_York",
  "Europe/London",
  "Asia/Tokyo",
  "Australia/Sydney",
];
