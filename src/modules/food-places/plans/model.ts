import type { Access } from "../directory";

export type PlanStatus =
  "idea" | "scheduled" | "postponed" | "completed" | "cancelled";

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
  canCancel: boolean;
};

export type PlanTransition = {
  action?: string;
  choice?: string;
  eventOutcome?: string;
  linkOutcome?: string;
  visitCreated?: boolean;
  reviewCreated?: boolean;
  at?: string;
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
  lastTransition?: PlanTransition | null;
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
  const end = proposal[7]
    ? " – " + formatLocalDateTime(String(proposal[7]))
    : "";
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

export const cancelChoices = {
  cancel_source_keep_event: "Hủy kế hoạch, giữ Lịch M05 (khuyên dùng)",
  cancel_source_cancel_event: "Hủy kế hoạch và yêu cầu hủy Lịch M05",
  keep_source_cancel_event: "Giữ kế hoạch, chỉ hủy Lịch M05",
} as const;

export type CancelChoice = keyof typeof cancelChoices;

export function lifecycleNotice(plan: PlanDetail) {
  const transition = plan.lastTransition;
  if (!transition?.action) return "";
  if (transition.action === "postpone") {
    return transition.eventOutcome === "unavailable"
      ? "Đã hoãn kế hoạch. Lịch M05 liên kết không khả dụng với tài khoản này và không bị thay đổi. Bạn có thể đặt lịch mới."
      : transition.eventOutcome === "kept"
        ? "Đã hoãn kế hoạch. Thông tin địa điểm, ghi chú và người tham gia được giữ nguyên; Lịch M05 hiện có vẫn được giữ cho đến khi dời lịch hoặc hủy. Bạn có thể đặt lịch mới."
        : "Đã hoãn kế hoạch. Thông tin địa điểm, ghi chú và người tham gia được giữ nguyên; bạn có thể đặt lịch mới.";
  }
  if (transition.action === "complete") {
    return "Đã đánh dấu kế hoạch hoàn thành. Không có Visit nào được tạo tự động; hãy dùng nút Thêm Visit riêng nếu cần.";
  }
  if (transition.action === "cancel-event") {
    return transition.eventOutcome === "already_cancelled"
      ? "Lịch M05 đã ở trạng thái hủy trước đó và liên kết đã được gỡ. Kế hoạch vẫn được giữ nguyên."
      : "Đã hủy Lịch M05 và gỡ liên kết. Kế hoạch vẫn được giữ nguyên.";
  }
  if (transition.action === "cancel") {
    if (transition.choice === "cancel_source_keep_event") {
      return transition.eventOutcome === "unavailable"
        ? "Đã hủy kế hoạch. Lịch M05 không khả dụng với tài khoản này; liên kết đã được đánh dấu không khả dụng và Event không bị thay đổi."
        : transition.eventOutcome === "kept"
          ? "Đã hủy kế hoạch. Lịch M05 vẫn còn trên Calendar như lịch độc lập và đã được gỡ liên kết khỏi kế hoạch."
          : "Đã hủy kế hoạch. Không có Lịch M05 nào bị thay đổi.";
    }
    if (transition.choice === "cancel_source_cancel_event") {
      if (
        transition.eventOutcome === "cancelled" ||
        transition.eventOutcome === "already_cancelled"
      ) {
        return transition.eventOutcome === "already_cancelled"
          ? "Đã hủy kế hoạch. Lịch M05 vốn đã bị hủy trước đó; liên kết đã được gỡ."
          : "Đã hủy kế hoạch và hủy Lịch M05 liên kết.";
      }
      if (transition.eventOutcome === "none") {
        return "Đã hủy kế hoạch. Không có Lịch M05 liên kết.";
      }
      return "Đã hủy kế hoạch nhưng chưa thể hủy Lịch M05 (không đủ quyền hoặc Lịch không khả dụng). Event vẫn được giữ và liên kết đã được gỡ; không báo cả hai đã thành công.";
    }
  }
  return "";
}
