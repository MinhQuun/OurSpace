import { expect, type Page } from "@playwright/test";
import { test, origin } from "../travel-planner/fixture";

const endpoint = origin + "/api/budget-savings";
async function post(page: Page, name: string) {
  const response = page.waitForResponse(
    (r) => r.url() === endpoint && r.request().method() === "POST",
  );
  await page.getByRole("button", { name, exact: true }).click();
  expect((await response).status()).toBe(200);
  await expect(page.locator("main > fieldset").first()).toBeEnabled();
  return (await (await response).json()).id as string;
}
async function reports(page: Page) {
  await page.getByRole("button", { name: "Báo cáo & Khôi phục" }).click();
  await expect(
    page.getByRole("heading", { name: "Chi tiêu theo kỳ" }),
  ).toBeVisible();
}

test("M07 · mất phản hồi, thử lại, báo cáo, xuất CSV/JSON và khôi phục", async ({
  page,
  pair,
}) => {
  test.setTimeout(90000);
  await page.goto("/budget-savings");
  await page.getByRole("button", { name: "Chi tiêu & Chia tiền" }).click();
  await page.locator("summary", { hasText: "Thêm khoản chi mới" }).click();
  await page.getByLabel("Tiêu đề khoản chi").fill("=Vé riêng");
  await page.getByLabel("Số tiền gốc").fill("400000");
  let committed = "";
  await page.route(
    endpoint,
    async (route) => {
      const response = await route.fetch();
      expect(response.status()).toBe(200);
      committed = (await response.json()).id;
      await route.abort("failed");
    },
    { times: 1 },
  );
  await page
    .getByRole("button", { name: "Xác nhận khoản chi", exact: true })
    .click();
  await expect(page.getByRole("main").getByRole("alert")).toContainText(
    "Chưa xác nhận lưu",
  );
  await expect(page.getByText("Đã lưu", { exact: true })).toHaveCount(0);
  expect(await post(page, "Xác nhận khoản chi")).toBe(committed);
  await reports(page);
  await expect(page.getByText("VND · 1 khoản đã xác nhận")).toBeVisible();
  await page.getByLabel("Tìm khoản chi").fill("không có");
  await expect(page.getByText(/400\.000/)).toHaveCount(0);
  await page.getByLabel("Tìm khoản chi").fill("VÉ");
  const job = await post(page, "Tạo bản xuất");
  const getUrl = endpoint + "?view=download&id=" + job;
  const json = await page.request.get(getUrl);
  expect(json.status()).toBe(200);
  expect(json.headers()["cache-control"]).toContain("no-store");
  expect((await json.json()).items).toMatchObject([
    { id: committed, amount: "400000", currency: "VND" },
  ]);
  expect((await pair.other.request.get(getUrl)).status()).toBe(403);
  const csv = await page.request.get(getUrl + "&format=csv");
  expect(csv.headers()["content-disposition"]).toContain(".csv");
  expect(await csv.text()).toContain("'=Vé riêng");
  const download = page.waitForEvent("download");
  await page.getByRole("link", { name: "Tải CSV" }).click();
  expect((await download).suggestedFilename()).toBe("ourspace-money.csv");
  await page.locator("summary", { hasText: "=Vé riêng" }).click();
  await page.getByLabel("Lý do xóa").fill("Kiểm thử khôi phục");
  await post(page, "Chuyển vào thùng rác");
  await expect(page.getByText("VND · 1 khoản đã xác nhận")).toHaveCount(0);
  expect((await page.request.get(getUrl)).status()).toBe(403);
  expect(await post(page, "Khôi phục =Vé riêng")).toBe(committed);
  await page.reload();
  await reports(page);
  await expect(page.getByText("VND · 1 khoản đã xác nhận")).toBeVisible();
  await expect(page.getByText(/Giá trị hiện tại.*400\.000 VND/)).toBeVisible();
});

test("M07 · thu hồi quyền xuất khi tab của người nhận vẫn mở", async ({
  page,
  pair,
}) => {
  test.setTimeout(90000);
  const { other } = pair;
  await prepareSharedReport(page);
  await post(page, "Cho người đồng hành xuất · Chi chung");
  await other.goto("/budget-savings");
  await reports(other);
  await expect(other.getByText(/400\.000|Riêng của A/)).toHaveCount(0);
  await expect(other.getByText("VND · 1 khoản đã xác nhận")).toBeVisible();
  await other.getByLabel("Phạm vi xuất").selectOption("shared");
  const job = await post(other, "Tạo bản xuất");
  const download = endpoint + "?view=download&id=" + job;
  const data = await other.request.get(download);
  expect(data.status()).toBe(200);
  expect((await data.json()).items).toMatchObject([
    { title: "Chi chung", amount: "600000" },
  ]);
  await post(page, "Thu hồi quyền xuất · Chi chung");
  expect((await other.request.get(download)).status()).toBe(403);
  expect((await other.request.get(download + "&format=csv")).status()).toBe(
    403,
  );
});

async function prepareSharedReport(page: Page) {
  await page.goto("/budget-savings");
  await page.getByRole("button", { name: "Chi tiêu & Chia tiền" }).click();
  await page.locator("summary", { hasText: "Thêm khoản chi mới" }).click();
  for (const [title, value] of [
    ["Riêng của A", "400000"],
    ["Chi chung", "600000"],
  ]) {
    await page.getByLabel("Tiêu đề khoản chi").fill(title);
    await page.getByLabel("Số tiền gốc").fill(value);
    await post(page, "Xác nhận khoản chi");
  }
  await page
    .locator("article", { hasText: "Chi chung" })
    .getByRole("button", { name: "Chia sẻ khoản này với Nam", exact: true })
    .click();
  await expect(page.locator("main > fieldset").first()).toBeEnabled();
  await reports(page);
}

test("OP-03 · xóa tài khoản đồng hành khi đang mở báo cáo chung", async ({
  page,
  pair,
}) => {
  await prepareSharedReport(page);
  const scope = page.getByLabel("Phạm vi xuất");
  await scope.selectOption("shared");
  const job = await post(page, "Tạo bản xuất");
  const download = endpoint + "?view=download&id=" + job;
  const before = await page.request.get(download);
  expect(before.status()).toBe(200);
  expect((await before.json()).items).toMatchObject([
    { title: "Chi chung", amount: "600000" },
  ]);
  await pair.db.query(
    "UPDATE account_platform.accounts SET state='deleted' WHERE id=$1",
    [pair.accounts[1]],
  );
  for (const format of ["csv", "json"]) {
    expect(
      (await page.request.get(download + "&format=" + format)).status(),
    ).toBe(403);
  }
  await expect(page.getByText(/Quyền xuất chung đã hết/)).toBeVisible();
  await expect(
    page.getByRole("button", { name: "Tạo bản xuất" }),
  ).toBeDisabled();
  await expect(page.getByRole("link", { name: "Tải CSV" })).toHaveCount(0);
  await expect(page.getByText(/Chi chung|600\.000/)).toHaveCount(0);
  await expect(page.getByText("VND · 1 khoản đã xác nhận")).toBeVisible();
  await scope.selectOption("personal");
  const own = await post(page, "Tạo bản xuất");
  const after = await page.request.get(endpoint + "?view=download&id=" + own);
  expect(after.status()).toBe(200);
  expect((await after.json()).items).toMatchObject([
    { title: "Riêng của A", amount: "400000" },
  ]);
});
