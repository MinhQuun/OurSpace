import { expect, it } from "vitest";
import { displayAmount, percentage } from "./model";

it("giữ nguyên số tiền lớn hơn giới hạn số nguyên JS", () => {
  expect(displayAmount("9007199254740993.05")).toBe("9.007.199.254.740.993,05");
  expect(displayAmount("-500000")).toBe("-500.000");
});
it("hiển thị tiến độ thực cả khi vượt mục tiêu", () => {
  expect(percentage({ balance: "2500000", target: "5000000" })).toBe("50%");
  expect(percentage({ balance: "12.50", target: "10" })).toBe("125%");
  expect(percentage({ balance: "0", target: "1" })).toBe("0%");
});
