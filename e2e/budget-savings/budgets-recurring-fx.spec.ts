import { expect, type Page } from "@playwright/test";
import { test, origin } from "../travel-planner/fixture";

const endpoint = origin + "/api/budget-savings";
const post = async (page: Page, name: string) => {
  const res = page.waitForResponse(
    (r) => r.url() === endpoint && r.request().method() === "POST",
  );
  await page.getByRole("button", { name, exact: true }).click();
  expect((await res).status()).toBe(200);
  await expect(page.locator("main > fieldset").first()).toBeEnabled();
};

test("GS-08 & Budgets & Recurring · cảnh báo không chặn chi và không cộng chéo ngoại tệ", async ({
  page,
  pair,
}) => {
  test.setTimeout(90000);
  await page.goto("/budget-savings");
  const planning = page.getByRole("button", {
    name: "Ngân sách, Định kỳ & FX",
  });
  await planning.click();
  await page.locator("summary", { hasText: "Tạo ngân sách mới" }).click();
  await page.getByLabel("Tên ngân sách").fill("Tháng 12");
  await page.getByLabel("Hạn mức").fill("500000");
  await page.getByLabel("Tháng ngân sách").fill("2026-12");
  await post(page, "Tạo ngân sách");
  await expect(page.getByText("Tháng 12")).toBeVisible();
  await page.getByRole("button", { name: "Chi tiêu & Chia tiền" }).click();
  await page.locator("summary", { hasText: "Thêm khoản chi mới" }).click();
  await page.getByLabel("Tiêu đề khoản chi").fill("Xăng xe");
  await page.getByLabel("Số tiền gốc").fill("1000000");
  await page.getByLabel("Ngày phát sinh").fill("2026-12-31");
  await post(page, "Xác nhận khoản chi");
  await page.getByLabel("Tiêu đề khoản chi").fill("Ramen Tokyo");
  await page.getByLabel("Số tiền gốc").fill("10000");
  await page
    .getByRole("combobox", { name: "Tiền tệ", exact: true })
    .first()
    .selectOption("JPY");
  await post(page, "Xác nhận khoản chi");

  await page.getByRole("button", { name: "Ngân sách, Định kỳ & FX" }).click();
  await expect(page.getByText(/10\.000 JPY/)).toBeVisible();
  await expect(page.getByText(/Vượt 100% hạn mức/)).toBeVisible();
  await page.getByText("Khoản chi đã xác nhận (1)").click();
  await expect(page.getByText(/Xăng xe · Chi ròng 1\.000\.000 VND/)).toBeVisible();
  await page.getByRole("button",{name:"Sửa ngân sách"}).click();
  await page.getByLabel("Hạn mức").fill("1000000");
  await post(page,"Lưu ngân sách");
  await expect(page.getByText(/Đã dùng 1\.000\.000 \/ 1\.000\.000 VND/)).toBeVisible();
  await post(page,"Chốt kỳ ngân sách");
  await post(page,"Lưu trữ ngân sách");
  await page.getByLabel("Trạng thái ngân sách").selectOption("active");
  await expect(page.getByRole("heading",{name:"Tháng 12"})).toHaveCount(0);
  await page.getByLabel("Trạng thái ngân sách").selectOption("archived");
  await expect(page.getByText(/Khi chốt kỳ 1\.000\.000 VND/)).toBeVisible();
  await expect(page.getByText(/Thiếu tỷ giá cho/)).toBeVisible();
  const summary = await pair.other.request.get(
    endpoint + "?view=multi_currency_summary&targetCurrency=VND",
  );
  expect((await summary.json()).originals).toEqual([]);
  await page.locator("summary", { hasText: "Tỷ giá thủ công" }).click();
  await page.getByLabel("Tỷ giá xác nhận").fill("170");
  await page.getByLabel("Nguồn tham chiếu").fill("Tự nhập");
  await page.getByLabel("Ngày hiệu lực").fill("2026-01-01");
  await post(page, "Lưu snapshot FX");
  await expect(page.getByText(/2\.700\.000 VND/)).toBeVisible();

  await page.locator("summary", { hasText: /Chi phí định kỳ/ }).click();
  await page.getByLabel("Tên chi định kỳ").fill("Cloud backup");
  await page.getByLabel("Số tiền", { exact: true }).fill("100000");
  await post(page, "Tạo quy tắc định kỳ");
  await post(page, "Sinh kỳ dự kiến");
  await expect(page.getByText(/pending/)).toBeVisible();
  await post(page, "Sinh kỳ dự kiến");
  await expect(
    page.getByRole("button", { name: "Xác nhận đã chi" }),
  ).toHaveCount(1);
  await page.reload();
  await planning.click();
  await expect(page.getByText(/2\.700\.000 VND/)).toBeVisible();
});

test("Đối soát JPY sang VND cần người nhận xác nhận cả tỷ giá và phí", async ({
  page,
  pair,
}) => {
  const { other } = pair;
  const open = (p: Page, name: string) =>
    p.getByRole("button", { name, exact: true }).click();
  await page.goto("/budget-savings");
  await open(page, "Chi tiêu & Chia tiền");
  await page.locator("summary", { hasText: "Thêm khoản chi mới" }).click();
  await page.getByLabel("Tiêu đề khoản chi").fill("Tàu điện");
  await page.getByLabel("Số tiền gốc").fill("10000");
  await page
    .getByRole("combobox", { name: "Tiền tệ", exact: true })
    .first()
    .selectOption("JPY");
  await page.getByRole("checkbox", { name: /Chia với Nam/ }).check();
  await post(page, "Tạo & chờ xác nhận");
  await post(page, "Chia sẻ khoản này với Nam");
  await other.goto("/budget-savings");
  await open(other, "Chi tiêu & Chia tiền");
  await post(other, "Chấp thuận phần của tôi");
  await open(other, "Đối soát & Hoàn tiền");
  await other
    .locator("summary", { hasText: "Ghi nhận thanh toán đối soát" })
    .click();
  await other.getByLabel("Số tiền đã chuyển").fill("2000");
  await other
    .getByRole("combobox", { name: "Tiền tệ", exact: true })
    .selectOption("JPY");
  await other.getByLabel("Người nhận nhận ngoại tệ khác").check();
  await other.getByLabel("Thực nhận", { exact: true }).fill("339900");
  await other.getByLabel("Tỷ giá đã thống nhất").fill("170");
  await other.getByLabel("Ngày tỷ giá").fill("2026-12-26");
  await other.getByLabel("Nguồn tỷ giá").fill("Hai bên");
  await other.getByLabel("Phí theo tiền nhận").fill("100");
  await other.getByLabel("Phần dư theo tiền nhận").fill("0");
  await other.getByLabel(/Tôi đồng ý với thông tin trên/).check();
  await post(other, "Gửi ghi nhận hoàn trả");
  await expect(other.getByText(/Bạn cần hoàn .* 5\.000 JPY/)).toBeVisible();
  await page.reload();
  await open(page, "Đối soát & Hoàn tiền");
  await expect(page.getByText(/Thực nhận 339900 VND/)).toBeVisible();
  await post(page, "Đồng ý tỷ giá, phí và xác nhận đã nhận");
  await expect(page.getByText(/Nam cần hoàn bạn 3\.000 JPY/)).toBeVisible();
});

test("M07 · cấp và thu hồi quyền xem ngân sách qua M10", async ({
  page,
  pair,
}) => {
  const { other } = pair;
  const open = async (p: Page) => {
    await p.goto("/budget-savings");
    await p.getByRole("button", { name: "Ngân sách, Định kỳ & FX" }).click();
    await expect(
      p.getByRole("heading", { name: /Ngân sách \(/ }),
    ).toBeVisible();
  };
  await open(page);
  await page.locator("summary", { hasText: "Tạo ngân sách mới" }).click();
  await page.getByLabel("Tên ngân sách").fill("Chi chung");
  await page.getByLabel("Hạn mức").fill("750000");
  await page.getByLabel("Tháng ngân sách").fill("2026-12");
  await post(page, "Tạo ngân sách");
  await open(other);
  await expect(other.getByText("Chi chung")).toHaveCount(0);
  await page.getByRole("link", { name: "Quản lý quyền ngân sách" }).click();
  const viewer = page.getByRole("group", {
    name: "Cấp quyền Người xem cho Nam",
  });
  await viewer
    .getByLabel(
      "Tôi xác nhận chia sẻ nội dung với người này theo vai trò đã chọn.",
    )
    .check();
  await viewer.getByRole("button", { name: "Cấp quyền", exact: true }).click();
  const revoke = page.getByRole("button", {
    name: "Thu hồi quyền",
    exact: true,
  });
  await expect(revoke).toBeVisible();
  await open(other);
  await expect(other.getByText("Chi chung")).toBeVisible();
  await expect(other.getByText(/Ngân sách chung chỉ tính/)).toBeVisible();
  await expect(
    other.getByRole("button", { name: "Sửa ngân sách" }),
  ).toHaveCount(0);
  await page.getByLabel("Tôi xác nhận thu hồi quyền này.").check();
  await revoke.click();
  await expect(other.getByText("Chi chung")).toHaveCount(0, { timeout: 12000 });
});
