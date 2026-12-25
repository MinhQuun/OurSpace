import { test, expect, create, write, clickSave } from "./fixture";

test("Home previews use current visibility and canonical plan time", async ({
  page,
  pair: { other },
}) => {
  const shared = await create(page, "Vườn chung");
  const privatePlace = await create(page, "Vườn riêng");
  await write(page, { op: "preference", place: shared, favorite: true, revisit: false });
  const details = await (
    await page.request.get("/api/places?id=" + shared)
  ).json();
  await write(page, {
    op: "grant",
    id: shared,
    version: 1,
    role: "viewer",
    confirmed: true,
    space: details.partner.space,
    recipient: details.partner.recipient,
  });
  const list = await write(page, {
    op: "list.create",
    name: "Riêng",
    wishlist: true,
  });
  await write(page, {
    op: "list.add",
    id: list,
    version: 1,
    places: [shared, privatePlace],
  });
  await write(page, { op: "visit", place: shared, date: "2026-12-01" });
  const plan = await write(page, {
    op: "plan",
    place: shared,
    name: "Hẹn sắp tới",
  });
  await page.goto("/places/plans?id=" + plan);
  const day = new Date(Date.now() + 7 * 86400000).toISOString().slice(0, 10);
  await page.getByLabel("Ngày").fill(day);
  await page.getByLabel("Giờ", { exact: true }).fill("19:30");
  await clickSave(page, "Đặt lịch");
  await page.goto("/places");
  const home = page.getByRole("region", { name: "Tổng quan địa điểm" });
  await expect(
    home.getByRole("link", { name: "Mở lịch · Hẹn sắp tới" }),
  ).toBeVisible();
  await expect(
    home.getByRole("link", { name: "Wishlist · Vườn riêng" }),
  ).toBeVisible();
  await expect(
    home.getByRole("link", { name: "Mở lần ghé · Vườn chung" }),
  ).toBeVisible();
  await page.getByRole("link", { name: "Địa điểm yêu thích", exact: true }).click();
  await expect(page).toHaveURL(/favorite=mine/);
  await expect(page.getByRole("heading", { name: "1 địa điểm phù hợp" })).toBeVisible();
  await expect(page.getByRole("combobox", { name: "Yêu thích" })).toHaveValue("mine");
  await page.getByRole("button", { name: "Xóa bộ lọc", exact: true }).click();
  await expect(page.getByRole("combobox", { name: "Yêu thích" })).toHaveValue("");
  await expect(page.getByRole("heading", { name: "2 địa điểm phù hợp" })).toBeVisible();
  await expect(page).toHaveURL(/\/places\/discover$/);
  await page.reload();
  await expect(page.getByRole("combobox", { name: "Yêu thích" })).toHaveValue("");
  await expect(page.getByText("2 địa điểm phù hợp")).toBeVisible();
  await other.goto("/places");
  const otherHome = other.getByRole("region", { name: "Tổng quan địa điểm" });
  await expect(
    otherHome.getByRole("link", { name: "Địa điểm chung · Vườn chung" }),
  ).toBeVisible();
  await expect(otherHome.getByText("Vườn riêng")).toHaveCount(0);
  await expect(otherHome.getByRole("link", { name: /Mở lịch/ })).toHaveCount(0);
  await expect(otherHome.getByRole("link", { name: /Mở lần ghé/ })).toHaveCount(
    0,
  );
});
