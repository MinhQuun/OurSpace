import type { Achievement, Goal } from "./goals/model";
export const statuses = {
  wishlisted: "Muốn thực hiện",
  considering: "Đang cân nhắc",
  planned: "Đã lên kế hoạch",
  fulfilled: "Đã thực hiện",
  dropped: "Không theo đuổi",
};
export const kinds = {
  wish: "Ước muốn",
  collection: "Bộ sưu tập",
  goal: "Mục tiêu",
};
export const roles = {
  owner: "Chủ sở hữu",
  editor: "Được chỉnh sửa",
  viewer: "Chỉ xem",
  contributor: "Cộng tác viên",
};
export type Item = {
  id: string;
  version: number;
  ownerId?: string;
  actorId?: string;
  title: string;
  description: string;
  category: string;
  tags: string[];
  priority: string;
  timeframe: string;
  kind: keyof typeof kinds;
  goal?: Goal;
  pins?: import("./inspiration/board").Pin[];
  calendar?: Record<string, import("./goals/calendar").CalendarLink>;
  sourceIds?: string[];
  achievements?: Achievement[];
  status: keyof typeof statuses | null;
  fulfilledDate: string | null;
  fulfillmentNote: string;
  archived: boolean;
  deleted?: string;
  expires?: string;
  trashId?: string;
  canPurge?: boolean;
  missingAfterRestore?: boolean;
  members: string[] | null;
  role: keyof typeof roles;
  frozen: boolean;
  isShared: boolean;
  partner?: { space: string; recipient: string; name: string } | null;
  grant?: {
    id: string;
    role: keyof typeof roles;
    recipientId?: string;
    recipientName: string;
  } | null;
  history?: {
    time: string;
    action: string;
    by: string;
    details: Record<string, unknown>;
  }[];
};
export type Save = (
  fields: Record<string, unknown>,
  close?: boolean,
) => Promise<boolean>;
export type Filter = {
  query: string;
  scope: string;
  state: string;
  kind: string;
  section: string;
  owner: string;
  category: string;
  year: string;
  linkedModule: string;
  progress: string;
  sort: "updated" | "title" | "deadline";
};
export const initialFilter: Filter = {
  query: "",
  scope: "",
  state: "",
  kind: "",
  section: "active",
  owner: "",
  category: "",
  year: "",
  linkedModule: "",
  progress: "",
  sort: "updated",
};
export type SearchResult = {
  count: number;
  limit: number;
  offset: number;
  categories: string[];
  items: Item[];
};
export type Insights = {
  scope: "all" | "personal" | "shared";
  wishesTotal: number;
  wishesFulfilled: number;
  goalsDraft: number;
  goalsActive: number;
  goalsPaused: number;
  goalsCompleted: number;
  goalsCancelled: number;
  goalsOverdue: number;
  milestonesUpcoming: number;
  achievementsTotal: number;
  archivedTotal: number;
  missingMetricGoals: number;
  categories: { name: string; count: number }[];
};
export type ExportJob = {
  id: string;
  scope: "all" | "personal" | "shared" | "item";
  itemId: string | null;
  createdAt: string;
};
export const normalize = (s: string) =>
  s.trim().toLocaleLowerCase("vi").normalize("NFC");
export function matches(
  item: Item,
  { query, scope, state, kind, section }: Filter,
) {
  const location = item.deleted
    ? "trash"
    : item.archived
      ? "archive"
      : "active";
  const haystack = normalize(
    [
      item.title,
      item.description,
      item.category,
      ...item.tags,
      item.priority,
      item.timeframe,
    ].join(" "),
  );
  return (
    section === location &&
    (!kind || item.kind === kind) &&
    (!scope || item.isShared === (scope === "shared")) &&
    (!state || (item.goal?.state ?? item.status) === state) &&
    normalize(query)
      .split(/\s+/)
      .every((word) => haystack.includes(word))
  );
}
export function canEdit(item: Item) {
  return (
    !item.frozen &&
    !item.deleted &&
    !item.archived &&
    ["editor", "owner"].includes(item.role)
  );
}
