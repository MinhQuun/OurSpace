import { randomUUID } from "node:crypto";
import { test, expect, create, write, confirmSave, button } from "./fixture";

test("Place Media and Visit Diary links remain independent", async ({
  page,
  pair,
}) => {
  await pair.db.query(
    "SELECT app_internal.register_media($1,$2,'Garden photo','image/jpeg','test-media',$3,12,$4)",
    [pair.hashes[0], randomUUID(), randomUUID(), "a".repeat(64)],
  );
  const place = await create(page, "Garden");
  const visit = await write(page, { op: "visit", place, date: "2026-12-01" });
  await page.goto("/places?id=" + place);
  await button(page, "Chọn Media").click();
  await confirmSave(page, "Garden photo");
  await confirmSave(page, "Đặt làm bìa");
  await expect(page.getByText("Ảnh bìa", { exact: false })).toBeVisible();
  await confirmSave(page, "Gỡ Media");
  await page.goto("/places/visits?id=" + visit);
  await page.getByLabel("Tiêu đề nhật ký").fill("Garden diary");
  await page.getByLabel("Nội dung nhật ký").fill("A quiet afternoon");
  await confirmSave(page, "Tạo và liên kết nhật ký");
  await expect(page.getByRole("link", { name: "Garden diary" })).toBeVisible();
  await confirmSave(page, "Gỡ nhật ký");
  await expect(page.getByRole("link", { name: "Garden diary" })).toHaveCount(0);
  const result = await pair.db.query(
    "SELECT count(*)::int AS count FROM photobooks.diary_entries WHERE title='Garden diary' AND owner_id=$1",
    [pair.accounts[0]],
  );
  expect(result.rows[0].count).toBe(1);
});
