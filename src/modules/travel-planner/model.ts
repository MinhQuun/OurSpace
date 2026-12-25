export const TRIP_KINDS = [
  "day_trip",
  "weekend",
  "domestic",
  "international",
  "multi_destination",
  "dream",
  "flexible",
  "custom",
] as const;

export type TripKind = (typeof TRIP_KINDS)[number];

export const TRIP_STATUSES = [
  "dreaming",
  "planning",
  "ready",
  "in_progress",
  "completed",
  "cancelled",
] as const;

export type TripStatus = (typeof TRIP_STATUSES)[number];

export const DATE_CERTAINTIES = ["unknown", "tentative", "confirmed"] as const;
export type DateCertainty = (typeof DATE_CERTAINTIES)[number];

export const TRIP_ROLES = ["owner", "editor", "commenter", "viewer"] as const;
export type TripRole = (typeof TRIP_ROLES)[number];

export const TRIP_KIND_LABELS: Record<TripKind, string> = {
  day_trip: "Đi trong ngày",
  weekend: "Cuối tuần",
  domestic: "Nội địa",
  international: "Quốc tế",
  multi_destination: "Nhiều điểm đến",
  dream: "Chuyến đi mơ ước",
  flexible: "Linh hoạt thời gian",
  custom: "Tùy chỉnh",
};

export const TRIP_STATUS_LABELS: Record<TripStatus, string> = {
  dreaming: "Đang mơ ước",
  planning: "Đang lên kế hoạch",
  ready: "Đã sẵn sàng",
  in_progress: "Đang diễn ra",
  completed: "Đã hoàn thành",
  cancelled: "Đã hủy",
};

export const DATE_CERTAINTY_LABELS: Record<DateCertainty, string> = {
  unknown: "Chưa chốt ngày",
  tentative: "Thời gian dự kiến",
  confirmed: "Đã chốt ngày",
};

export const TRIP_ROLE_LABELS: Record<TripRole, string> = {
  owner: "Chủ sở hữu",
  editor: "Người chỉnh sửa",
  commenter: "Người bình luận",
  viewer: "Người xem",
};

export const COMMON_TIMEZONES = [
  "Asia/Ho_Chi_Minh",
  "Asia/Tokyo",
  "Asia/Seoul",
  "Asia/Bangkok",
  "Asia/Singapore",
  "Europe/Paris",
  "Europe/London",
  "Europe/Zurich",
  "America/New_York",
  "America/Los_Angeles",
  "Australia/Sydney",
  "UTC",
] as const;

export const COMMON_CURRENCIES = [
  "VND",
  "USD",
  "EUR",
  "JPY",
  "KRW",
  "SGD",
  "THB",
  "GBP",
  "CHF",
  "AUD",
] as const;

export type TripDestination = {
  id: string;
  name: string;
  country: string;
  region: string;
  notes: string;
  position: number;
  place: { id: string; name: string } | { unavailable: true } | null;
};

export type TripDay = {
  id: string;
  dayIndex: number;
  calendarDate: string | null;
  title: string;
  notes: string;
  timeZone: string | null;
};

export type TripHistoryItem = {
  id: string;
  action: string;
  summary: string;
  details: Record<string, unknown>;
  recordedAt: string;
  actorRole: "self" | "owner" | "partner";
};

export type TripGrant = {
  id: string;
  role: Exclude<TripRole, "owner">;
  recipientId: string;
  recipientName: string;
  spaceId: string;
};

export type TripCard = {
  id: string;
  version: number;
  ownerId: string;
  role: TripRole;
  frozen: boolean;
  isShared: boolean;
  grant: TripGrant | null;
  partner: { name: string; space: string; recipient: string } | null;
  title: string;
  description: string;
  tripKind: TripKind;
  status: TripStatus;
  dateCertainty: DateCertainty;
  tentativePeriod: string;
  startDate: string | null;
  endDate: string | null;
  timeZone: string;
  mainCurrency: string | null;
  relatedGoalId: string | null;
  isArchived: boolean;
  statusChangedAt: string;
  createdAt: string;
  updatedAt: string;
  destinations: TripDestination[];
  dayCount: number;
};

export type TripDetail = TripCard & {
  missingAfterRestore?: boolean;
  days: TripDay[];
  history: TripHistoryItem[];
};

export type ReschedulePreview = {
  tripId: string;
  oldStartDate: string | null;
  oldEndDate: string | null;
  newStartDate: string | null;
  newEndDate: string | null;
  dayOffset: number;
  daysAffected: number;
  daysOutOfRange: number;
  activitiesCount: number;
  calendarLinksCount: number;
  transportCount: number;
  staysCount: number;
  confirmedBookings: Array<{
    id: string;
    title: string;
    status: string;
    provider: string;
  }>;
  checklistDueCount: number;
  warning: string;
};

export function isValidDateString(value: unknown): value is string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    return false;
  }
  const date = new Date(value + "T00:00:00.000Z");
  return (
    !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value
  );
}

export function isValidCurrency(value: unknown): value is string {
  return typeof value === "string" && /^[A-Z]{3}$/.test(value);
}

export function isValidTimeZone(value: unknown): value is string {
  if (typeof value !== "string" || !value.trim() || value.length > 100) {
    return false;
  }
  try {
    new Intl.DateTimeFormat("vi-VN", { timeZone: value });
    return true;
  } catch {
    return false;
  }
}

export function tripDateProblem(input: {
  dateCertainty: string;
  startDate?: string | null;
  endDate?: string | null;
}): string | null {
  const certainty = input.dateCertainty;
  if (!DATE_CERTAINTIES.includes(certainty as DateCertainty)) {
    return "Độ chính xác ngày không hợp lệ.";
  }
  const start = input.startDate ? input.startDate.trim() : "";
  const end = input.endDate ? input.endDate.trim() : "";
  if (start && !isValidDateString(start)) {
    return "Ngày bắt đầu không hợp lệ.";
  }
  if (end && !isValidDateString(end)) {
    return "Ngày kết thúc không hợp lệ.";
  }
  if (start && end && end < start) {
    return "Ngày kết thúc không được trước ngày bắt đầu.";
  }
  if (certainty === "confirmed" && (!start || !end)) {
    return "Cần chọn đủ ngày bắt đầu và ngày kết thúc khi đã chốt ngày.";
  }
  return null;
}

export function tripDraftProblem(
  input: Record<string, unknown>,
): string | null {
  const title = typeof input.title === "string" ? input.title.trim() : "";
  if (!title) {
    return "Vui lòng nhập tên chuyến đi.";
  }
  if (title.length > 200) {
    return "Tên chuyến đi tối đa 200 ký tự.";
  }
  const dateCertainty =
    typeof input.dateCertainty === "string" ? input.dateCertainty : "unknown";
  const isCreate = input.op === "trip.create";
  if (
    isCreate ||
    input.startDate !== undefined ||
    input.endDate !== undefined
  ) {
    const dateErr = tripDateProblem({
      dateCertainty,
      startDate:
        typeof input.startDate === "string" ? input.startDate : undefined,
      endDate: typeof input.endDate === "string" ? input.endDate : undefined,
    });
    if (dateErr) return dateErr;
  }
  if (
    input.timeZone !== undefined &&
    input.timeZone !== null &&
    input.timeZone !== "" &&
    !isValidTimeZone(input.timeZone)
  ) {
    return "Múi giờ không hợp lệ.";
  }
  if (
    input.mainCurrency !== undefined &&
    input.mainCurrency !== null &&
    input.mainCurrency !== "" &&
    !isValidCurrency(String(input.mainCurrency).toUpperCase())
  ) {
    return "Mã tiền tệ phải gồm 3 chữ cái in hoa (ví dụ VND, JPY, USD).";
  }
  return null;
}

export function formatTripDateLabel(
  trip: Pick<
    TripCard,
    "dateCertainty" | "tentativePeriod" | "startDate" | "endDate"
  >,
): string {
  if (trip.startDate && trip.endDate) {
    if (trip.startDate === trip.endDate) {
      return `${trip.startDate} (Trong ngày)`;
    }
    return `${trip.startDate} → ${trip.endDate}`;
  }
  if (trip.dateCertainty === "tentative" && trip.tentativePeriod.trim()) {
    return `Dự kiến: ${trip.tentativePeriod.trim()}`;
  }
  return "Chưa chốt ngày";
}

export function canEditTrip(trip: Pick<TripCard, "role" | "frozen">): boolean {
  if (trip.frozen) return false;
  return trip.role === "owner" || trip.role === "editor";
}

export function canManageTripOwner(
  trip: Pick<TripCard, "role" | "frozen">,
): boolean {
  return trip.role === "owner" && !trip.frozen;
}

export function formatCurrencyAmount(
  amount: string | number,
  currency: string,
): string {
  const numeric = typeof amount === "number" ? amount : Number(amount);
  if (!Number.isFinite(numeric)) {
    return `${amount} ${currency}`;
  }
  const formatted = new Intl.NumberFormat("vi-VN", {
    minimumFractionDigits: currency === "VND" || currency === "JPY" ? 0 : 2,
    maximumFractionDigits: 2,
  }).format(numeric);
  return `${formatted} ${currency}`;
}

export function buildDirectionsUrl(input: {
  address?: string | null;
  coordinates?: string | null;
}): string | null {
  const coords = input.coordinates?.trim() ?? "";
  if (/^-?\d+(\.\d+)?\s*,\s*-?\d+(\.\d+)?$/.test(coords)) {
    const [latStr, lngStr] = coords.split(",").map((s) => Number(s.trim()));
    if (
      Number.isFinite(latStr) &&
      Number.isFinite(lngStr) &&
      latStr >= -90 &&
      latStr <= 90 &&
      lngStr >= -180 &&
      lngStr <= 180
    ) {
      return `https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent(`${latStr},${lngStr}`)}`;
    }
  }
  const addr = input.address?.trim() ?? "";
  if (addr.length > 0) {
    return `https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent(addr)}`;
  }
  return null;
}

export function isSafeExternalUrl(value: unknown): boolean {
  if (typeof value !== "string" || !value.trim()) return false;
  try {
    const parsed = new URL(value.trim());
    return parsed.protocol === "https:";
  } catch {
    return false;
  }
}

export function formatLocalDateTime(
  localIso: string | null | undefined,
  timeZone: string | null | undefined,
): string {
  if (!localIso) return "Chưa chọn giờ";
  const clean = localIso.replace("T", " ").slice(0, 16);
  return timeZone ? `${clean} (${timeZone})` : clean;
}

export function formatDurationMinutes(
  startInstant: string | null | undefined,
  endInstant: string | null | undefined,
): string | null {
  if (!startInstant || !endInstant) return null;
  const startMs = Date.parse(startInstant);
  const endMs = Date.parse(endInstant);
  if (
    !Number.isFinite(startMs) ||
    !Number.isFinite(endMs) ||
    endMs <= startMs
  ) {
    return null;
  }
  const totalMinutes = Math.round((endMs - startMs) / 60_000);
  const hours = Math.floor(totalMinutes / 60);
  const minutes = totalMinutes % 60;
  if (hours === 0) return `${minutes} phút`;
  if (minutes === 0) return `${hours} giờ`;
  return `${hours} giờ ${minutes} phút`;
}
