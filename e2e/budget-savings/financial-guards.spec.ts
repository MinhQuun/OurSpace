import { randomUUID } from "node:crypto";
import { expect, type Page } from "@playwright/test";
import { test, origin } from "../travel-planner/fixture";

const endpoint = origin + "/api/budget-savings";
async function send(page: Page, label: string) {
  const response = page.waitForResponse(
    (r) => r.url() === endpoint && r.request().method() === "POST",
  );
  await page.getByRole("button", { name: label, exact: true }).click();
  const res = await response;
  expect(res.status()).toBe(200);
  await expect(page.locator("main > fieldset").first()).toBeEnabled();
  return (await res.json()).id as string;
}
async function open(page: Page, tab: string) {
  await page.goto("/budget-savings");
  await page.getByRole("button", { name: tab, exact: true }).click();
}
const ledger = "Chi tiêu & Chia tiền";
const settlement = "Đối soát & Hoàn tiền";

test("M07 · sửa bản nháp, chứng từ M02, điều chỉnh và hoàn tiền qua hai phiên", async ({
  page,
  pair,
}) => {
  test.setTimeout(100000);
  const { other, db, hashes } = pair;
  const receipt = await db.query(
    "SELECT app_internal.register_media($1,$2,'Bien-lai-07.jpg','image/jpeg','media',$3,123,repeat('1',64)) AS id",
    [hashes[0], randomUUID(), randomUUID()],
  );
  await open(page, ledger);
  await page.getByText("Thêm khoản chi mới", { exact: true }).click();
  await page.getByLabel("Tiêu đề khoản chi").fill("Đặt tiệc");
  await page.getByLabel("Số tiền gốc").fill("580000");
  await send(page, "Lưu nháp");
  await page
    .getByRole("button", { name: "Sửa khoản chi", exact: true })
    .click();
  await page.getByLabel("Số tiền gốc").fill("600000");
  await page.getByRole("checkbox", { name: /Chia với Nam/ }).check();
  await page.getByLabel("Bạn đã trả").fill("600000");
  await send(page, "Lưu thay đổi khoản chi");
  await send(page, "Chia sẻ khoản này với Nam");
  await page.getByText("Chứng từ và liên kết nguồn", { exact: true }).click();
  await page
    .getByLabel("Chứng từ từ thư viện M02")
    .selectOption(receipt.rows[0].id);
  await send(page, "Gắn chứng từ");
  await open(other, ledger);
  await expect(other.getByText(/Chứng từ riêng tư/)).toBeVisible();
  expect(
    await (await other.request.get(endpoint + "?view=workspace")).text(),
  ).not.toContain(receipt.rows[0].id);
  await send(other, "Chấp thuận phần của tôi");
  await open(page, settlement);
  await page
    .locator("summary", { hasText: "Đề xuất điều chỉnh khoản chi" })
    .click();
  await page.getByLabel("Khoản chi cần điều chỉnh").selectOption({ index: 1 });
  await page.getByLabel("Chênh lệch tăng hoặc giảm").fill("100000");
  await page
    .getByLabel("Người trả phần chênh lệch")
    .selectOption({ label: "Bạn" });
  await page.getByLabel("Điều chỉnh phần bạn").fill("50000");
  await page.getByLabel("Điều chỉnh phần Nam").fill("50000");
  await page.getByLabel("Ngày điều chỉnh").fill("2026-12-27");
  await page.getByLabel("Lý do điều chỉnh").fill("Bổ sung vé");
  await expect(page.getByText(/600\.000 → 700\.000/)).toBeVisible();
  await send(page, "Gửi đề xuất điều chỉnh");
  await open(other, settlement);
  await expect(other.getByText(/600\.000 → 700\.000/)).toBeVisible();
  await send(other, "Duyệt điều chỉnh");
  await expect(other.getByText(/Bạn cần hoàn .*350\.000/)).toBeVisible();
  await open(page, settlement);
  await page
    .locator("summary", { hasText: "Ghi nhận hoàn tiền nhà cung cấp" })
    .click();
  await page
    .getByRole("combobox", { name: "Khoản chi gốc", exact: true })
    .selectOption({ index: 1 });
  await page.getByLabel("Số tiền hoàn", { exact: true }).fill("100000");
  await page.getByLabel("Người nhận hoàn").selectOption({ label: "Bạn" });
  await page.getByLabel("Phần hoàn cho bạn").fill("50000");
  await page.getByLabel("Phần hoàn cho Nam").fill("50000");
  await page.getByLabel("Ngày hoàn").fill("2027-01-01");
  await page.getByLabel("Lý do hoàn tiền").fill("Hoàn vé");
  await send(page, "Gửi đề xuất hoàn tiền");
  await open(other, settlement);
  await send(other, "Duyệt phân bổ hoàn tiền");
  await expect(other.getByText(/Bạn cần hoàn .*300\.000/)).toBeVisible();
  await open(page, "Báo cáo & Khôi phục");
  await page.getByLabel("Từ ngày").fill("2027-01-01");
  await page.getByLabel("Đến ngày").fill("2027-01-01");
  await expect(page.getByText(/Điều chỉnh trong kỳ · -100\.000/)).toBeVisible();
});
