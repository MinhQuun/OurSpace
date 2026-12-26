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
  metric: "places" | "visits" | null;
  from_date: string | null;
  until_date: string | null;
  participant: "visible" | "owner";
  linked: { source: string; value: number; checked: string } | null;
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
export function localDate(date = new Date()) {
  const month = String(date.getMonth() + 1).padStart(2, "0");
  const day = String(date.getDate()).padStart(2, "0");
  return date.getFullYear() + "-" + month + "-" + day;
}
