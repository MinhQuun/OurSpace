import { expect } from "@playwright/test";
import { test, btn, commit, endpoint, create } from "./fixture";
test("Bộ sưu tập chung ẩn thành viên riêng, gỡ và xóa không mất ước muốn", async ({
  page,
  pair,
}) => {
  const wish = await create(page, "wish", "Ảnh tuyết");
  await create(page, "wish", "Sa mạc");
  await page.goto("/bucket-list");
  await btn(page, "+ Tạo bộ sưu tập").click();
  await page.getByLabel("Tên bộ sưu tập").fill("Bốn mùa");
  const id = await commit(page, "Lưu");
  await commit(page, "Chia sẻ với Nam");
  const url = endpoint + "?id=" + id;
  const before = await (await pair.other.request.get(url)).json();
  await page.getByLabel("Ảnh tuyết").check();
  await page.getByLabel("Sa mạc").check();
  await commit(page, "Thêm vào bộ sưu tập");
  expect(await (await pair.other.request.get(url)).json()).toEqual(before);
  await pair.other.goto("/bucket-list?id=" + id);
  await expect(
    pair.other.getByText("Chưa có ước muốn để hiển thị."),
  ).toBeVisible();
  await expect(pair.other.getByText("Ảnh tuyết")).toHaveCount(0);
  const second = await create(page, "collection", "Mùa đông");
  await page.goto("/bucket-list?id=" + second);
  await page.getByLabel("Ảnh tuyết").check();
  await commit(page, "Thêm vào bộ sưu tập");
  await page.goto("/bucket-list?id=" + id);
  await commit(page, "Gỡ Ảnh tuyết");
  page.once("dialog", (d) => d.accept());
  await commit(page, "Đưa vào thùng rác");
  await page.goto("/bucket-list?id=" + wish);
  await expect(btn(page, "Mùa đông")).toBeVisible();
  await expect(page.getByRole("heading", { name: "Ảnh tuyết" })).toBeVisible();
  expect((await pair.other.request.get(url)).status()).toBe(403);
});
