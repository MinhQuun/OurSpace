import { readFile } from "node:fs/promises";
import { test, expect, create, write, confirmSave, button } from "./fixture";

test("Trash and scoped M03 backup and export preserve the Place", async ({
  page,
  pair,
}) => {
  const place = await create(page, "Restore garden");
  const visit = await write(page, { op: "visit", place, date: "2026-12-01" });
  await page.goto("/places?id=" + place);
  await confirmSave(page, "Xóa địa điểm");
  await page.goto("/account/trash");
  const item = page.getByRole("listitem").filter({ hasText: "Restore garden" });
  await expect(item).toBeVisible();
  await item.getByRole("button", { name: "Khôi phục" }).click();
  await expect(item).toHaveCount(0);
  await page.goto("/places?id=" + place);
  await expect(
    page.getByRole("heading", { name: "Restore garden" }),
  ).toBeVisible();
  await page.goto("/places/visits?id=" + visit);
  await expect(page.getByRole("link", { name: "Xem địa điểm" })).toBeVisible();
  await page.goto("/places/portability");
  await confirmSave(page, "Tạo bản sao lưu M03");
  await confirmSave(page, "Tạo bản xuất M03");
  const downloading = page.waitForEvent("download");
  await button(page, "Tải JSON").click();
  const download = await downloading;
  const data = JSON.parse(await readFile((await download.path())!, "utf8"));
  expect(data.places.some((p: { id: string }) => p.id === place)).toBe(true);
  await confirmSave(page, "Phục hồi bản này");
  await expect(page.getByText(/Đã khôi phục/)).toBeVisible();
  const jobs = await pair.db.query(
    "SELECT count(*)::int AS count FROM account_platform.restore_jobs WHERE account_id=$1",
    [pair.accounts[0]],
  );
  expect(jobs.rows[0].count).toBe(1);
});
