import type { TripDay } from "../model";

export const ACTIVITY_TYPES = [
  "place_visit",
  "food",
  "transport",
  "accommodation",
  "entertainment",
  "shopping",
  "free_time",
  "custom",
] as const;

export type ActivityType = (typeof ACTIVITY_TYPES)[number];

export const ACTIVITY_TYPE_LABELS: Record<ActivityType, string> = {
  place_visit: "Tham quan địa điểm",
  food: "Ăn uống",
  transport: "Di chuyển",
  accommodation: "Lưu trú",
  entertainment: "Vui chơi / Giải trí",
  shopping: "Mua sắm",
  free_time: "Thời gian tự do",
  custom: "Tùy chỉnh",
};

export const ACTIVITY_STATUSES = [
  "idea",
  "planned",
  "confirmed",
  "in_progress",
  "completed",
  "skipped",
  "cancelled",
] as const;

export type ActivityStatus = (typeof ACTIVITY_STATUSES)[number];

export const ACTIVITY_STATUS_LABELS: Record<ActivityStatus, string> = {
  idea: "Ý tưởng",
  planned: "Đã lên kế hoạch",
  confirmed: "Đã xác nhận",
  in_progress: "Đang thực hiện",
  completed: "Đã hoàn thành",
  skipped: "Bỏ qua",
  cancelled: "Đã hủy",
};

export type ActivityPlaceSummary =
  | {
      id: string;
      name: string;
      categories: string[];
      address: string;
      area: string;
      coordinates: string;
      mapUrl: string;
      archived: boolean;
    }
  | { unavailable: true }
  | null;

export type ActivityCalendarLink = {
  linkId: string;
  eventId: string;
  state: "linked" | "pending_sync" | "conflict";
  linkVersion: number;
  event:
    | {
        id: string;
        version: number;
        title: string;
        status: string;
        isAllDay: boolean;
        startDate: string | null;
        endDate: string | null;
        timeZone: string | null;
        startLocal: string | null;
        endLocal: string | null;
        review: {
          state: string;
          linkVersion: number;
          eventVersion: number;
          sourceVersion: number;
          canResolve: boolean;
          canPropose: boolean;
          proposal: unknown[] | null;
        } | null;
      }
    | { unavailable: true };
} | null;

export type ActivityItem = {
  id: string;
  version: number;
  tripId: string;
  dayId: string | null;
  position: number;
  title: string;
  activityType: ActivityType;
  status: ActivityStatus;
  timeZone: string | null;
  startLocal: string | null;
  startAt: string | null;
  startOffsetMinutes: number | null;
  endLocal: string | null;
  endAt: string | null;
  endOffsetMinutes: number | null;
  durationMinutes: number | null;
  notes: string;
  estimatedCost: number | null;
  estimatedCurrency: string | null;
  actualTimeNote: string;
  completionNote: string;
  participants: string[];
  createdAt: string;
  updatedAt: string;
  place: ActivityPlaceSummary;
  calendarLink: ActivityCalendarLink;
  needsSync: boolean;
  syncFailed: boolean;
  visits: { id: string; date: string; mine: boolean }[];
};

export type ItineraryData = {
  days: TripDay[];
  activities: ActivityItem[];
  overlaps: Array<{
    firstId: string;
    firstTitle: string;
    secondId: string;
    secondTitle: string;
  }>;
};

export type PlaceOption = {
  id: string;
  name: string;
  categories: string[];
  address: string;
  area: string;
  coordinates: string;
  isShared: boolean;
};

export function isReadablePlace(
  place: ActivityPlaceSummary,
): place is Exclude<ActivityPlaceSummary, { unavailable: true } | null> {
  return Boolean(place && !("unavailable" in place));
}
