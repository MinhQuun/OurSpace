import { canEdit, type Item } from "../model";

export const states = {
  draft: "Bản nháp",
  active: "Đang thực hiện",
  paused: "Tạm dừng",
  completed: "Đã hoàn thành",
  cancelled: "Đã hủy",
};
export const methods = {
  numeric: "Định lượng",
  checklist: "Danh sách công việc",
  outcome: "Kết quả",
  linked: "Liên kết",
};
export const taskStatuses = {
  todo: "Cần làm",
  in_progress: "Đang làm",
  done: "Hoàn thành",
  skipped: "Bỏ qua",
  cancelled: "Đã hủy",
};
export const milestoneStatuses = {
  not_started: "Chưa bắt đầu",
  in_progress: "Đang thực hiện",
  completed: "Hoàn thành",
  skipped: "Bỏ qua",
  cancelled: "Đã hủy",
};
export const confirmationModes = {
  owner: "Chủ mục tiêu xác nhận",
  both: "Cả hai cùng xác nhận",
};
export type Milestone = {
  id: string;
  goalId: string;
  title: string;
  criteria: string;
  ownerId: string | null;
  dueDate: string | null;
  status: keyof typeof milestoneStatuses;
  position: number;
  completedAt: string | null;
  updatedAt: string;
};
export type Task = {
  id: string;
  goalId: string;
  milestoneId: string | null;
  title: string;
  description: string;
  notes: string;
  status: keyof typeof taskStatuses;
  outOfScope: boolean;
  dueDate: string | null;
  priority: string;
  position: number;
  completedAt: string | null;
  completedBy: string | null;
  updatedAt: string;
  assignedToMe: boolean;
  assignees: { id: string; name: string }[];
};
export type Checklist = {
  total: number;
  eligible: number;
  done: number;
  inProgress: number;
  todo: number;
  skipped: number;
  cancelled: number;
  outOfScope: number;
  percent: number | null;
  label: string | null;
};
export type Confirmation = {
  actorId: string;
  role: "owner" | "partner";
  definition: number;
  confirmedAt: string;
  name: string;
};
export type Achievement = {
  id: string;
  title: string;
  note: string;
  achievedOn: string;
  goalDefinition: number | null;
  method: string | null;
  createdBy: string;
  createdAt: string;
  condition: Record<string, unknown>;
  evidence?: { module: string; id: string; title?: string }[];
};
export type Goal = {
  state: keyof typeof states;
  method: keyof typeof methods;
  definition: number;
  criteria: string;
  deadline_date: string | null;
  current_value: number | null;
  target: number | null;
  unit: string | null;
  outcome_met: boolean;
  metric: "places" | "visits" | "trip" | null;
  from_date: string | null;
  until_date: string | null;
  participant: "visible" | "owner";
  confirmation_mode: keyof typeof confirmationModes;
  completed_at?: string | null;
  completed_definition?: number | null;
  completion_actor?: string | null;
  linked: {
    source: string;
    id?: string;
    name?: string;
    value: number | null;
    checked: string;
    status?: string;
    unavailable?: boolean;
    label?: string;
  } | null;
  checklist?: Checklist;
  ready?: boolean;
  confirmations?: Confirmation[];
  milestones?: Milestone[];
  tasks?: Task[];
};
export function progress(value: number | null, target: number | null) {
  if (value == null || target == null || target <= 0) return null;
  return {
    label: value + "/" + target,
    percent: Math.min(100, Math.max(0, (value / target) * 100)),
    ready: value >= target,
  };
}
export function parseNumber(value: FormDataEntryValue | null) {
  if (!value) return null;
  if (typeof value !== "string" || !/^[-+]?\d+([.,]\d+)?$/.test(value))
    return NaN;
  const number = Number(value.replace(",", "."));
  return Math.abs(number) <= Number.MAX_SAFE_INTEGER ? number : NaN;
}
export function overdue(goal: Goal, today: string) {
  return (
    goal.state === "active" &&
    !!goal.deadline_date &&
    goal.deadline_date < today
  );
}
export function checklistSummary(goal: Goal) {
  const checklist = goal.checklist;
  if (!checklist || checklist.eligible === 0) return null;
  return checklist;
}
export function canConfirmGoal(item: Item, goal: Goal) {
  if (!canEdit(item) || goal.state !== "active" || !goal.ready) return false;
  if (goal.confirmation_mode === "owner") return item.role === "owner";
  return item.role === "owner" || item.role === "editor";
}
export function confirmedRole(goal: Goal, role: "owner" | "partner") {
  return !!goal.confirmations?.some(
    (entry) => entry.definition === goal.definition && entry.role === role,
  );
}
export function localDate(date = new Date()) {
  const month = String(date.getMonth() + 1).padStart(2, "0");
  const day = String(date.getDate()).padStart(2, "0");
  return date.getFullYear() + "-" + month + "-" + day;
}
