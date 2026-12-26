import { expect, type Page } from "@playwright/test";
import { test, origin } from "../travel-planner/fixture";

const endpoint = origin + "/api/budget-savings";
const post = async (page: Page, name: string) => {
  const res = page.waitForResponse(
    (r) => r.url() === endpoint && r.request().method() === "POST",
  );
  await page.getByRole("button", { name, exact: true }).click();
  const response = await res;
  expect(response.status()).toBe(200);
  await expect(page.locator("main > fieldset").first()).toBeEnabled();
};

test("GS-04 & GS-05 · đối soát từng phần, chỉ receiver xác nhận và hoàn tiền sau đối soát", async ({
  page,
  pair,
}) => {
  test.setTimeout(90000);
  const { other } = pair;
  await page.goto("/budget-savings");
  await page.getByRole("button", { name: "Chi tiêu & Chia tiền" }).click();
  await page.locator("summary", { hasText: "Thêm khoản chi mới" }).click();
  await page.getByLabel("Tiêu đề khoản chi").fill("Nhà hàng kỷ niệm");
  await page.getByLabel("Số tiền gốc").fill("600000");
  await page.getByRole("checkbox", { name: /Chia với Nam/ }).check();
  await post(page, "Tạo & chờ xác nhận");
  const card = page.locator("article", { hasText: "Nhà hàng kỷ niệm" });
  const shareRes = page.waitForResponse(
    (r) => r.url() === endpoint && r.request().method() === "POST",
  );
  await card
    .getByRole("button", { name: "Chia sẻ khoản này với Nam", exact: true })
    .click();
  expect((await shareRes).status()).toBe(200);
  await expect(page.locator("main > fieldset").first()).toBeEnabled();

  await other.goto("/budget-savings");
  await other.getByRole("button", { name: "Chi tiêu & Chia tiền" }).click();
  await post(other, "Chấp thuận phần của tôi");

  // B records partial settlement 200,000 VND -> net stays 300,000 until A confirms.
  await other.getByRole("button", { name: "Đối soát & Hoàn tiền" }).click();
  await other.locator("summary", { hasText: "Ghi nhận thanh toán đối soát" }).click();
  await other.getByLabel("Số tiền đã chuyển").fill("200000");
  await post(other, "Gửi ghi nhận hoàn trả");
  await expect(other.getByText(/Đang chờ người nhận xác nhận/)).toBeVisible();
  await expect(other.getByText(/Bạn cần hoàn .* 300\.000 VND/)).toBeVisible();

  await page.getByRole("button", { name: "Đối soát & Hoàn tiền" }).click();
  await post(page, "Xác nhận đã nhận");
  await expect(page.getByText(/Nam cần hoàn bạn 100\.000 VND/)).toBeVisible();
});
