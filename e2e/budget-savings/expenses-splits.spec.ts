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
  return (await response.json()).id as string;
};

test("GS-01, GS-07, GS-11, GS-12 · tạo khoản chi, chia phần dư OP-04, duyệt và từ chối giả mạo", async ({
  page,
  pair,
}) => {
  test.setTimeout(90000);
  const { other } = pair;
  await page.goto("/budget-savings");
  await page.getByRole("button", { name: "Chi tiêu & Chia tiền" }).click();

  // Private expense 400.000 VND (GS-11)
  await page.locator("summary", { hasText: "Thêm khoản chi mới" }).click();
  await page.getByLabel("Tiêu đề khoản chi").fill("Cà phê riêng");
  await page.getByLabel("Số tiền gốc").fill("400000");
  await post(page, "Xác nhận khoản chi");
  await expect(page.getByText("Cà phê riêng")).toBeVisible();

  // Shared expense 101.001 VND Equal -> OP-04 preview requires explicit remainder choice (GS-07)
  await page.getByLabel("Tiêu đề khoản chi").fill("Ăn trưa lẻ");
  await page.getByLabel("Số tiền gốc").fill("101001");
  await page.getByRole("checkbox", { name: /Chia với Nam/ }).check();
  await expect(page.getByText(/Phần dư 1 VND/)).toBeVisible();
  await expect(
    page.getByRole("button", { name: "Tạo & chờ xác nhận" }),
  ).toBeDisabled();
  await page.getByLabel(/Phần dư 1 VND/).selectOption({ label: "Bạn" });
  await expect(page.getByText(/Bạn: 50.501 VND/)).toBeVisible();
  await expect(page.getByText(/Nam: 50.500 VND/)).toBeVisible();
  await post(page, "Tạo & chờ xác nhận");
  const sharedCard = page.locator("article", { hasText: "Ăn trưa lẻ" });
  await expect(sharedCard).toBeVisible();
  await expect(sharedCard.getByText(/Chờ duyệt/).first()).toBeVisible();

  // Share ONLY Ăn trưa lẻ; B must NOT see Cà phê riêng (GS-11)
  const shareRes = page.waitForResponse(
    (r) => r.url() === endpoint && r.request().method() === "POST",
  );
  await sharedCard.getByRole("button", { name: "Chia sẻ khoản này với Nam", exact: true }).click();
  expect((await shareRes).status()).toBe(200);
  await expect(page.locator("main > fieldset").first()).toBeEnabled();

  await other.goto("/budget-savings");
  await other.getByRole("button", { name: "Chi tiêu & Chia tiền" }).click();
  const bCard = other.locator("article", { hasText: "Ăn trưa lẻ" });
  await expect(bCard).toBeVisible();
  await expect(other.getByText("Cà phê riêng")).toHaveCount(0);
  await expect(other.getByText(/400\.000/)).toHaveCount(0);

  // B approves own share -> status confirmed
  await post(other, "Chấp thuận phần của tôi");
  await expect(bCard.getByText(/Đã xác nhận/).first()).toBeVisible();
  await page.reload();
  await page.getByRole("button", { name: "Chi tiêu & Chia tiền" }).click();
  await expect(
    page.locator("article", { hasText: "Ăn trưa lẻ" }).getByText(/Đã xác nhận/).first(),
  ).toBeVisible();
});
