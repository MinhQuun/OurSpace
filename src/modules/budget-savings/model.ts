export type Progress = {
  fundId: string;
  balance: string;
  target: string;
  currency: string;
  updatedAt: string;
  state: string;
};
export type Choice = { id: string; title: string; version: number };
export type MoneySpace = {
  id: string;
  title: string;
  kind: "private" | "shared";
  defaultCurrency: string;
  state: "active" | "archived";
  version: number;
  updatedAt: string;
  owner: boolean;
  shared: boolean;
  grantId: string | null;
  partner: { recipient: string; space: string; name: string } | null;
};
export type ContributorTotal = {
  mine: boolean;
  contributed: string;
  withdrawn: string;
  adjusted: string;
};
export type Fund = Choice &
  Progress & {
    spaceId: string | null;
    owner: boolean;
    shared: boolean;
    editable: boolean;
    grantId: string | null;
    partner: { recipient: string; space: string; name: string } | null;
    opening: string;
    deadline: string | null;
    contributorTotals: ContributorTotal[];
    movements: {
      id: string;
      kind: string;
      amount: string;
      reason: string;
      at: string;
      decision: string;
      mine: boolean;
      canConfirm: boolean;
      reversesMovementId: string | null;
      expense: string | null;
      decidedAt: string | null;
    }[];
    history: {
      commandId: string;
      action: string;
      at: string;
      mine: boolean;
      before: string | null;
      after: string | null;
      reason: string;
    }[];
  };
export const states: Record<string, string> = {
  draft: "Bản nháp",
  active: "Đang tích lũy",
  reached: "Đạt mục tiêu",
  paused: "Tạm dừng",
  completed: "Đã hoàn thành",
  cancelled: "Đã hủy",
  archived: "Đã lưu trữ",
  pending: "Chờ xác nhận",
  confirmed: "Đã xác nhận",
  rejected: "Đã từ chối",
  contribution: "Góp tiền",
  withdrawal: "Rút tiền",
  adjustment: "Điều chỉnh",
  target: "Đổi mục tiêu",
  "fund.create": "Tạo quỹ",
  "fund.state": "Đổi trạng thái",
  "fund.grant": "Chia sẻ",
  "fund.revoke": "Thu hồi quyền",
  "fund.confirm": "Xác nhận",
  "fund.reject": "Từ chối",
  "fund.cancel": "Hủy đề xuất",
  "fund.correct_movement": "Đề xuất đảo biến động",
  "expense.create": "Tạo khoản chi",
  "expense.edit": "Sửa khoản chi",
  "expense.submit": "Gửi xác nhận",
  "expense.grant": "Chia sẻ khoản chi",
  "expense.revoke": "Thu hồi chia sẻ",
  "expense.approve": "Chấp thuận nghĩa vụ",
  "expense.reject": "Từ chối nghĩa vụ",
  "expense.receipt.link": "Gắn chứng từ M02",
  "expense.receipt.unlink": "Gỡ chứng từ M02",
  "expense.source.link": "Liên kết nguồn",
  "expense.source.unlink": "Gỡ liên kết nguồn",
};
export function displayAmount(value: string) {
  const negative = value.startsWith("-");
  const unsigned = negative ? value.slice(1) : value;
  const [whole, fraction] = unsigned.split(".");
  return (
    (negative ? "-" : "") +
    whole.replace(/\B(?=(\d{3})+(?!\d))/g, ".") +
    (fraction ? "," + fraction : "")
  );
}
export function percentageValue(progress: Pick<Progress, "balance" | "target">) {
  const exact = (raw: string) => {
    const negative = raw.startsWith("-");
    const unsigned = negative ? raw.slice(1) : raw;
    const [whole, part = ""] = unsigned.split(".");
    const scaled = BigInt(whole + part.padEnd(2, "0").slice(0, 2));
    return negative ? -scaled : scaled;
  };
  const target = exact(progress.target);
  if (target <= 0n) return 0n;
  return (exact(progress.balance) * 10000n) / target;
}
export function percentage(progress: Pick<Progress, "balance" | "target">) {
  const hundredths = percentageValue(progress);
  const negative = hundredths < 0n;
  const abs = negative ? -hundredths : hundredths;
  return (
    (negative ? "-" : "") +
    displayAmount((abs / 100n).toString()) +
    (abs % 100n ? "," + String(abs % 100n).padStart(2, "0") : "") +
    "%"
  );
}
export function progressBarValue(progress: Pick<Progress, "balance" | "target">) {
  const hundredths = percentageValue(progress);
  if (hundredths <= 0n) return 0;
  if (hundredths >= 10000n) return 100;
  return Number(hundredths / 100n);
}
