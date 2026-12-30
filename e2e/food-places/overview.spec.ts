import { test, expect, create, write, clickSave } from "./fixture";

test("Home selects the first five plans by instant across time zones", async ({
  page,
  pair: { other },
}) => {
  const place = await create(page, "Hẹn hai múi giờ");
  const day = `${new Date().getUTCFullYear() + 1}-01-04`;
  const ids: string[] = [];
  for (const [i, name] of ["A", "B", "C", "D", "E", "F"].entries()) {
    const id = await write(page, { op: "plan", place, name });
    const hour = i === 0 ? "19" : String(7 + i).padStart(2, "0");
    await write(page, {
      op: "plan.schedule",
      id,
      version: 1,
      timing: {
        kind: "timed",
        startLocal: `${day}T${hour}:00`,
        timeZone: i === 0 ? "Asia/Ho_Chi_Minh" : "America/New_York",
      },
    });
    ids.push(id);
  }
  const overview = "/api/places?view=overview";
  const response = await page.request.get(overview);
  expect(response.status()).toBe(200);
  const plans = (await response.json()).upcoming as { id: string }[];
  expect(plans.map((plan) => plan.id)).toEqual(ids.slice(0, 5));
  expect((await (await other.request.get(overview)).json()).upcoming).toEqual([]);

  await page.goto("/places");
  const home = page.getByRole("region", { name: "Tổng quan địa điểm" });
  const links = home.getByRole("link", { name: /^Mở lịch ·/ });
  await expect(links).toHaveCount(5);
  for (const [index, id] of ids.slice(0, 5).entries()) {
    await expect(links.nth(index)).toHaveAttribute("href", "/places/plans?id=" + id);
  }
  await expect(home.getByText(/19:00.*Asia\/Ho_Chi_Minh/)).toBeVisible();
  await expect(home.getByText(/08:00.*America\/New_York/)).toBeVisible();
});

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
