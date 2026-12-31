import { expect, test } from "@playwright/test";

test("public scaffold renders without browser errors or horizontal overflow", async ({
  page,
}) => {
  const errors: string[] = [];
  page.on("pageerror", (error) => errors.push(error.message));
  const response = await page.goto("/");
  expect(response?.status()).toBe(200);
  await expect(page).toHaveTitle("Our Space");
  await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
  await expect(page.getByRole("status")).toContainText("Bản thử nghiệm");
  expect(await page.locator("html").getAttribute("lang")).toBe("vi-VN");
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= window.innerWidth,
    ),
  ).toBe(true);
  expect(errors).toEqual([]);
});

test("health response stays minimal and non-cacheable", async ({ request }) => {
  const response = await request.get("/api/health");
  expect(response.status()).toBe(200);
  expect(response.headers()["cache-control"]).toBe("no-store");
  expect(await response.json()).toEqual({ status: "ok" });
});

test("guest actions open the right form and keep private settings out of the sign-in flow", async ({
  page,
}) => {
  await page.goto("/");
  await page.getByRole("link", { name: "Tạo tài khoản" }).click();
  await expect(page.getByLabel("Tên hiển thị")).toBeVisible();
  await expect(
    page.getByRole("navigation", { name: "Quản lý tài khoản" }),
  ).toHaveCount(0);
  await page
    .getByRole("button", { name: "Đã có tài khoản? Đăng nhập" })
    .click();
  await expect(page.getByLabel("Tên hiển thị")).toHaveCount(0);
  await expect(
    page.getByRole("link", { name: "Quên mật khẩu?" }),
  ).toHaveAttribute("href", "/account/reset");
  await page.getByRole("link", { name: "Our Space" }).click();
  await page.getByRole("link", { name: "Đăng nhập" }).click();
  await expect(
    page.getByRole("button", { name: "Đăng nhập", exact: true }),
  ).toBeVisible();
});

test("home shortcuts are keyboard accessible and dashboard fits a narrow dark screen", async ({
  page,
}) => {
  await page.emulateMedia({ colorScheme: "dark", reducedMotion: "reduce" });
  await page.route("**/api/auth/session", (route) =>
    route.fulfill({ json: { accountId: "demo" } }),
  );
  await page.route("**/api/home/dashboard", (route) =>
    route.fulfill({
      json: {
        dashboard: {
          preferences: {
            version: 1,
            widgets: [
              "couple_summary",
              "upcoming_events",
              "recent_memories",
              "goals_progress",
              "unread_notifications",
            ].map((id) => ({ id, enabled: true })),
          },
          spaceState: null,
        },
      },
    }),
  );
  await page.goto("/");
  const menu = page.getByRole("navigation", { name: "Lối tắt nhanh" });
  const toggle = menu.getByRole("button", { name: "Lối tắt" });
  await expect(page.locator("[data-widget]")).toHaveCount(5);
  if (page.viewportSize()!.width < 960) {
    await toggle.press("Enter");
    await expect(toggle).toHaveAttribute("aria-expanded", "true");
  }
  await expect(menu.getByRole("link", { name: "Thư viện ảnh" })).toBeVisible();
  await page.getByRole("button", { name: "Tùy chỉnh trang chủ" }).click();
  await expect(
    page.getByRole("checkbox", { name: "Kỷ niệm gần đây" }),
  ).toBeEnabled();
  await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
  expect(
    await page.evaluate(() => document.documentElement.scrollWidth),
  ).toBeLessThanOrEqual(page.viewportSize()!.width);
});

test("forms and toolbars reflow at double text size", async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 800 });
  await page.route("**/api/profile/preferences", (route) =>
    route.fulfill({
      json: { preferences: { theme: "dark", font_scale: "2.00" } },
    }),
  );
  for (const path of [
    "/media",
    "/calendar/month",
    "/diary",
    "/photobooks",
    "/interactions",
  ]) {
    await page.goto(path);
    await expect(page.locator("html")).toHaveCSS("font-size", "32px");
    await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
    await expect(page.locator("main button").first()).toBeVisible();
    expect(
      await page.evaluate(() => document.documentElement.scrollWidth),
      path,
    ).toBeLessThanOrEqual(320);
  }
});
