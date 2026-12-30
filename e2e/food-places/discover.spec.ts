import { test, expect, write, button, create } from "./fixture";

test("A late picker failure cannot clear a newer filtered result", async ({
  page,
  pair: { other },
}) => {
  await create(page, "Hồ sen");
  await create(page, "Vườn yên");
  await page.goto("/places/discover");
  await expect(page.getByText("2 địa điểm phù hợp")).toBeVisible();
  const picker = button(page, "Chọn ngẫu nhiên");
  let release!: () => void;
  const stale = new Promise<void>((resolve) => { release = resolve; });
  const seeded = /\/api\/places\?[^#]*\bseed=/;
  await page.route(seeded, async (route) => {
    await stale;
    await route.fulfill({ status: 503, json: { error: "unavailable" } });
  }, { times: 1 });
  const started = page.waitForRequest(seeded);
  await picker.click();
  await started;
  const failed = page.waitForResponse(seeded);
  try {
    await page.getByLabel("Từ khóa").fill("Vườn");
    await button(page, "Lọc địa điểm").click();
    await expect(page.getByText("1 địa điểm phù hợp")).toBeVisible();
    await expect(picker).toBeEnabled();
  } finally {
    release();
  }
  const late = await failed;
  expect(late.status()).toBe(503);
  await late.finished();
  await expect(page.getByRole("main").getByRole("alert")).toHaveCount(0);
  await expect(page.getByText("1 địa điểm phù hợp")).toBeVisible();
  await picker.click();
  await expect(page.getByRole("heading", { name: "Đã chọn · Vườn yên" })).toBeVisible();
  await expect(page.getByRole("main").getByRole("alert")).toHaveCount(0);
  await expect(page.getByText("1 địa điểm phù hợp")).toBeVisible();
  await expect(page.getByRole("link", { name: "Vườn yên" })).toBeVisible();
  await expect(page.getByRole("link", { name: "Hồ sen" })).toHaveCount(0);
  await other.goto("/places/discover");
  await expect(other.getByText("0 địa điểm phù hợp")).toBeVisible();
});

test("Discovery combines filters, picks from the visible pool and counts visible visits", async ({
  page,
  pair: { other },
}) => {
  const place = await write(page, {
    op: "place",
    name: "Vườn yên",
    categories: ["nature"],
    tags: ["quiet"],
    details: { area: "District 1" },
  });
  const info = await (await page.request.get("/api/places?id=" + place)).json();
  await write(page, {
    op: "grant",
    id: place,
    version: 1,
    role: "viewer",
    confirmed: true,
    space: info.partner.space,
    recipient: info.partner.recipient,
  });
  const list = await write(page, {
    op: "list.create",
    name: "Cuối tuần",
    wishlist: true,
  });
  await write(page, { op: "list.add", id: list, version: 1, places: [place] });
  await write(page, { op: "preference", place, favorite: true, revisit: true });
  const visit = await write(page, { op: "visit", place, date: "2025-12-01" });
  await write(page, {
    op: "expense.create", target: visit, title: "Lunch", amount: "100",
    currency: "VND", date: "2025-12-01", payer: "self", confirmed: true,
  });
  await write(page, { op: "visit", place, date: "2026-01-01" });
  await write(other, { op: "visit", place, date: "2026-02-01" });
  await page.goto("/places/discover");
  await page.getByLabel("Nhóm").selectOption("nature");
  await page.getByLabel("Khu vực").fill("District 1");
  await page.getByLabel("Thẻ, cách nhau bằng dấu phẩy").fill("quiet");
  await page.getByLabel("Danh sách").selectOption(list);
  await page.getByLabel("Yêu thích").selectOption("mine");
  await button(page, "Lọc địa điểm").click();
  await expect(page.getByText("1 địa điểm phù hợp")).toBeVisible();
  await expect(
    page.getByText("Đã lưu 1 · Địa điểm đã ghé 1 · Tổng lần ghé 2"),
  ).toBeVisible();
  await expect(page.getByText("2026-02")).toHaveCount(0);
  await expect(page.getByText("100.00 VND")).toBeVisible();
  await button(page, "Chọn ngẫu nhiên").click();
  await expect(
    page.getByRole("heading", { name: "Đã chọn · Vườn yên" }),
  ).toBeVisible();
  await button(page, "Chọn lại").click();
  await expect(
    page.getByRole("heading", { name: "Đã chọn · Vườn yên" }),
  ).toBeVisible();
  page.once("dialog", (d) => d.accept());
  await button(page, "Lập kế hoạch").click();
  await expect(page).toHaveURL(/\/places\/plans\?place=/);
  await page.goto("/places/discover");
  await page.getByLabel("Từ khóa").fill("không tồn tại");
  await button(page, "Lọc địa điểm").click();
  await expect(
    page.getByText("Không có địa điểm phù hợp.", { exact: false }),
  ).toBeVisible();
  await expect(button(page, "Chọn ngẫu nhiên")).toBeDisabled();
  await button(page, "Xóa bộ lọc").click();
  await expect(page.getByText("1 địa điểm phù hợp")).toBeVisible();
});
