import { displayAmount, percentage, states, type Progress } from "./model";
export function ProgressSummary({ value }: { value: Progress }) {
  return (
    <div>
      <strong>
        {displayAmount(value.balance)} / {displayAmount(value.target)}{" "}
        {value.currency}
      </strong>
      <p>
        {percentage(value)} · {states[value.state]} · Số dư đã xác nhận
      </p>
      <small>
        Người dùng khai báo, chưa xác minh ngân hàng. Cập nhật{" "}
        {new Date(value.updatedAt).toLocaleString("vi-VN")}.
      </small>
    </div>
  );
}
