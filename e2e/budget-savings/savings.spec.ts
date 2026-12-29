import { expect, type Page } from "@playwright/test";
import { test, origin } from "../travel-planner/fixture";
import { addGoal, shareGoal, viewGoal } from "../bucket-list/goal-fixture";
import { commit } from "../bucket-list/fixture";

const endpoint = origin + "/api/budget-savings";
const click = async (page: Page, name: string) => {
  const result = page.waitForResponse(
    (r) => r.url() === endpoint && r.request().method() === "POST",
  );
  await page.getByRole("button", { name, exact: true }).click();
  const response = await result;
  expect(response.status()).toBe(200);
  await expect(page.locator("main > fieldset").first()).toBeEnabled();
  return (await response.json()).id as string;
};
async function create(page: Page) {
  await page.goto("/budget-savings");
  await page.getByText("Tạo quỹ tiết kiệm", { exact: true }).click();
  await page.getByLabel("Tên quỹ").fill("Chuyến đi tháng tư");
  await page.getByLabel("Mục tiêu", { exact: true }).fill("5000000");
  await page.getByLabel("Số dư ban đầu").fill("2000000");
  const id = await click(page, "Tạo quỹ riêng tư");
  await expect(page.getByText("2.000.000 / 5.000.000 VND")).toBeVisible();
  return id;
}

test("M06 S04 và S08 · duyệt, rút, thu hồi và khôi phục liên kết", async ({
  page,
  pair,
}) => {
  test.setTimeout(90000);
  const { other } = pair;
  const fund = await create(page);
  const goal = await addGoal(page);
  await shareGoal(page, "viewer");
  await page.getByLabel("Quỹ của tôi").selectOption(fund);
  await click(page, "Liên kết quỹ");
  await expect(page.getByText("2.000.000 / 5.000.000 VND")).toBeVisible();
  await viewGoal(other, goal);
  await expect(other.getByText(/Chưa liên kết quỹ tiết kiệm/)).toBeVisible();
  expect((await other.request.get(endpoint + "?id=" + fund)).status()).toBe(
    403,
  );
  await page.goto("/budget-savings");
  await page.getByText("Quyền và trạng thái").click();
  await page.getByLabel("Quyền của Nam").selectOption("editor");
  await click(page, "Chia sẻ với Nam");
  await other.reload();
  await expect(other.getByText("2.000.000 / 5.000.000 VND")).toBeVisible();
  for (const [kind, amount, before, after] of [
    ["contribution", "500000", "2.000.000", "2.500.000"],
    ["withdrawal", "300000", "2.500.000", "2.200.000"],
  ]) {
    await page
      .getByRole("combobox", { name: "Biến động", exact: true })
      .selectOption(kind);
    await page.getByLabel("Số tiền (VND)").fill(amount);
    await click(page, "Gửi đề xuất");
    await expect(page.getByText(/Chờ xác nhận/)).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Xác nhận", exact: true }),
    ).toHaveCount(0);
    await other.reload();
    await expect(other.getByText(before + " / 5.000.000 VND")).toBeVisible();
    await other.goto("/budget-savings");
    await click(other, "Xác nhận");
    await viewGoal(other, goal);
    await expect(other.getByText(after + " / 5.000.000 VND")).toBeVisible();
    await page.reload();
    await expect(page.getByText(after + " / 5.000.000 VND")).toBeVisible();
  }
  await page.getByText("Quyền và trạng thái").click();
  await click(page, "Thu hồi quyền");
  await expect(other.getByText(/Chưa liên kết quỹ tiết kiệm/)).toBeVisible();
  await expect(other.getByText(/2.200.000/)).toHaveCount(0);
  await viewGoal(page, goal);
  page.once("dialog", (dialog) => dialog.accept());
  await commit(page, "Đưa vào thùng rác");
  await page.getByRole("button", { name: "Thùng rác" }).click();
  await page
    .getByRole("button", { name: /Cùng chuẩn bị/ })
    .first()
    .click();
  await commit(page, "Khôi phục");
  await viewGoal(page, goal);
  await expect(page.getByText("2.200.000 / 5.000.000 VND")).toBeVisible();
  await expect(
    page.getByText("Chuyến đi tháng tư", { exact: true }),
  ).not.toBeVisible();
  await page.goto("/budget-savings");
  await expect(page.locator("article")).toHaveCount(1);
  await expect(page.locator("article section:not([data-m09-target])")).toHaveCount(2);
});

test("M07 · không gian tiền riêng không lộ quỹ khi chia sẻ space", async ({
  page,
  pair,
}) => {
  await page.goto("/budget-savings");
  await page.locator("summary", { hasText: "Không gian tiền" }).click();
  await page.getByLabel("Tên không gian").fill("Du lịch 2027");
  await click(page, "Tạo không gian riêng");
  await expect(page.getByText("Du lịch 2027").first()).toBeVisible();
  await click(page, "Chia sẻ không gian với Nam");
  await page.getByText("Tạo quỹ tiết kiệm", { exact: true }).click();
  await page.getByLabel("Tên quỹ").fill("Quỹ ẩn cá nhân");
  await page.getByLabel("Mục tiêu", { exact: true }).fill("3000000");
  await page.getByLabel("Số dư ban đầu").fill("500000");
  await page
    .getByRole("combobox", { name: "Không gian tiền", exact: true })
    .selectOption({ label: "Du lịch 2027" });
  await click(page, "Tạo quỹ riêng tư");
  await expect(page.getByText("500.000 / 3.000.000 VND")).toBeVisible();
  await pair.other.goto("/budget-savings");
  await pair.other.locator("summary", { hasText: "Không gian tiền" }).click();
  await expect(pair.other.getByText("Du lịch 2027").first()).toBeVisible();
  await expect(pair.other.getByText("Quỹ ẩn cá nhân")).toHaveCount(0);
  await expect(pair.other.getByText(/500\.000/)).toHaveCount(0);
});

test("M07 · mất phản hồi khi ghi và retry chỉ có một đề xuất", async ({
  page,
  pair,
}) => {
  await create(page);
  await page.getByLabel("Số tiền (VND)").fill("10000");
  await page.route(endpoint, async (route) => {
    if (route.request().method() === "POST") {
      expect((await route.fetch()).status()).toBe(200);
      await route.abort();
    } else await route.continue();
  });
  await page.getByRole("button", { name: "Gửi đề xuất" }).click();
  await expect(page.getByRole("main").getByRole("alert")).toContainText(
    "Chưa xác nhận lưu",
  );
  await expect(page.getByText("Đã lưu", { exact: true })).toHaveCount(0);
  await page.unroute(endpoint);
  await click(page, "Gửi đề xuất");
  await page.reload();
  await expect(page.locator("article section:not([data-m09-target])")).toHaveCount(1);
  await expect(page.getByText("2.000.000 / 5.000.000 VND")).toBeVisible();
  await expect(
    pair.other.request.get(endpoint).then((r) => r.json()),
  ).resolves.toEqual([]);
});

test("M07 · vượt mục tiêu, góp A/B, đổi mục tiêu và lưu trữ còn lịch sử", async ({
  page,
  pair,
}) => {
  const { other } = pair;
  await create(page);
  await page.getByText("Quyền và trạng thái").click();
  await page.getByLabel("Quyền của Nam").selectOption("editor");
  await click(page, "Chia sẻ với Nam");
  async function contribute(from: Page, to: Page, value: string) {
    await from.goto("/budget-savings");
    await from.getByLabel("Số tiền (VND)").fill(value);
    await click(from, "Gửi đề xuất");
    await to.goto("/budget-savings");
    await click(to, "Xác nhận");
  }
  await contribute(page, other, "1500000");
  await contribute(other, page, "2500000");
  await expect(page.getByText(/Tiến độ thực: 120%/)).toBeVisible();
  await expect(page.getByText(/Bạn \(\+1\.500\.000/)).toContainText(
    "Người đồng hành (+2.500.000",
  );
  await page
    .getByRole("combobox", { name: "Biến động", exact: true })
    .selectOption("target");
  await page.getByLabel("Mục tiêu mới (VND)").fill("7500000");
  await page.locator("article form input[name=reason]").first().fill("Gia hạn");
  await click(page, "Gửi đề xuất");
  await other.reload();
  await expect(other.getByText("6.000.000 / 5.000.000 VND")).toBeVisible();
  await click(other, "Xác nhận");
  await page.reload();
  await expect(page.getByText("6.000.000 / 7.500.000 VND")).toBeVisible();
  await page.getByText("Quyền và trạng thái").click();
  await click(page, "Lưu trữ quỹ");
  await other.reload();
  await expect(other.getByText(/80% · Đã lưu trữ/)).toBeVisible();
  await expect(other.locator("article section:not([data-m09-target])")).toHaveCount(3);
  await expect(other.getByRole("button", { name: "Gửi đề xuất" })).toHaveCount(
    0,
  );
});
