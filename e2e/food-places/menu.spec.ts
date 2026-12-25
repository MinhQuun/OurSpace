import { test, expect, create, write, clickSave, button } from "./fixture";

test("Optional menu keeps personal choices and historical prices separate", async ({
  page,
  pair: { other },
}) => {
  const place = await create(page, "Quán trà", "cafe");
  await page.goto("/places?id=" + place);
  await page.getByLabel("Địa điểm yêu thích của tôi").check();
  await page.getByLabel("Muốn ghé lại").selectOption("no");
  await clickSave(page, "Lưu tùy chọn");
  await page.getByText("Thực đơn và món đã thử").click();
  await page.getByLabel("Tên món").fill("Matcha");
  await page.getByLabel("Loại").selectOption("drink");
  await page.getByLabel("Giá tham khảo").fill("30");
  await clickSave(page, "Lưu món");
  await expect(page.getByRole("heading", { name: "Matcha" })).toBeVisible();
  await clickSave(page, "Muốn thử");
  await expect(button(page, "Bỏ muốn thử")).toBeVisible();
  const visit = await write(page, { op: "visit", place, date: "2026-12-01" });
  await page.goto("/places/visits?id=" + visit);
  await page.getByText("Thực đơn và món đã thử").click();
  await button(page, "Chọn món này").click();
  await page.getByLabel("Giá quan sát").fill("28");
  await clickSave(page, "Lưu món đã gọi");
  await expect(page.getByText("2 · 28 VND")).toHaveCount(0);
  await expect(
    page.getByRole("heading", { name: "Matcha" }).first(),
  ).toBeVisible();
  await page.goto("/places?id=" + place);
  await page.getByText("Thực đơn và món đã thử").click();
  await button(page, "Sửa món").click();
  await page.getByLabel("Giá tham khảo").fill("35");
  await clickSave(page, "Lưu món");
  await page.goto("/places/visits?id=" + visit);
  await page.getByText("Thực đơn và món đã thử").click();
  await expect(page.getByText("— · 28 VND")).toBeVisible();
  await other.goto("/places?id=" + place);
  await expect(other.locator("main").getByRole("alert")).toBeVisible();
});
