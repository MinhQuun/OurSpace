import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("M05 Month View shows only authorized Events on desktop and mobile", async ({ browser, page, context }) => {
  test.setTimeout(45_000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const owners = [randomUUID(), randomUUID()];
  const sessions = [randomUUID(), randomUUID()];
  const tokens = [randomBytes(32).toString("base64url"), randomBytes(32).toString("base64url")];
  const hashes = tokens.map((token) => createHash("sha256").update(token).digest("hex"));
  const secondContext = await browser.newContext();
  const privateEventIds: string[] = [];

  try {
    await db.query("INSERT INTO m10.accounts(id,state) VALUES ($1,'active'),($2,'active')", owners);
    await db.query(
      "INSERT INTO m10.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [sessions[0], owners[0], hashes[0], sessions[1], owners[1], hashes[1]],
    );
    const created = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'Our anniversary','anniversary',NULL,'confirmed',true,'2028-02-29'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(created.rows[0].id);
    const timed = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'Dinner together','couple_date',NULL,'confirmed',false,'2028-02-29'::date,NULL,'Europe/Paris','2028-02-29T18:30'::timestamp,('2028-02-29T18:30'::timestamp AT TIME ZONE 'UTC')-interval '60 minutes',60::smallint,NULL,NULL,NULL) AS id",
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(timed.rows[0].id);
    const outsider = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'Partner private plan','personal',NULL,'confirmed',true,'2028-02-29'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hashes[1], randomUUID()],
    );
    privateEventIds.push(outsider.rows[0].id);
    await context.addCookies([{
      name: "ourspace_session",
      value: `${sessions[0]}:${tokens[0]}`,
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);

    await page.goto("/calendar");
    await expect(page.getByRole("heading", { name: "Lịch của chúng mình" })).toBeVisible();
    const rangeRead = page.waitForResponse((response) =>
      response.url().includes("/api/calendar/events?from=2028-01-") && response.request().method() === "GET",
    );
    await page.getByLabel("Đến ngày").fill("2028-02-01");
    await expect(page.getByRole("heading", { name: "tháng 2 năm 2028" })).toBeVisible();
    const readResponse = await rangeRead;
    expect(readResponse.status()).toBe(200);
    const readBody = await readResponse.json() as { events?: Array<{ title: string }> };
    expect(readBody.events?.map((event) => event.title)).toEqual(
      expect.arrayContaining(["Our anniversary", "Dinner together"]),
    );
    expect(readBody.events?.map((event) => event.title)).not.toContain("Partner private plan");
    const leapDay = page.getByRole("gridcell", { name: /thứ ba, 29 tháng 2, 2028/i });
    await expect(leapDay).toBeVisible();
    await leapDay.click();
    await expect(
      page.getByRole("region", { name: /Thứ Ba, 29 tháng 2, 2028/i }).getByText("Our anniversary", { exact: true }),
    ).toBeVisible();
    await expect(page.getByText("Partner private plan", { exact: true })).toHaveCount(0);
    await expect(page.getByText("2 sự kiện có quyền xem", { exact: true })).toBeVisible();
    await expect(page.getByText("Cả ngày", { exact: true })).toBeVisible();
    await expect(page.getByText("18:30", { exact: true })).toBeVisible();

    const todayKey = await page.evaluate(() => {
      const today = new Date();
      return `${today.getFullYear()}-${String(today.getMonth() + 1).padStart(2, "0")}-${String(today.getDate()).padStart(2, "0")}`;
    });
    await page.getByRole("button", { name: "Hôm nay" }).click();
    await expect(page.getByLabel("Đến ngày")).toHaveValue(todayKey);
    await page.getByLabel("Đến ngày").fill("2028-02-29");
    await expect(page.getByRole("heading", { name: "tháng 2 năm 2028" })).toBeVisible();

    await page.getByRole("gridcell", { name: /Thứ Tư, 2 tháng 2, 2028/i }).click();
    await expect(page.getByRole("heading", { name: /Thứ Tư, 2 tháng 2, 2028/i })).toBeVisible();
    await expect(page.getByText("0 sự kiện có quyền xem", { exact: true })).toBeVisible();
    await expect(page.getByText("Không có sự kiện nào được phép hiển thị trong ngày này.")).toBeVisible();

    await page.route("**/api/calendar/events**", (route) =>
      route.fulfill({
        status: 503,
        contentType: "application/json",
        body: JSON.stringify({ error: "unavailable" }),
      }),
    );
    await page.getByRole("button", { name: "Tháng sau" }).click();
    await expect(page.getByRole("heading", { name: "tháng 3 năm 2028" })).toBeVisible();
    await expect(page.locator("div[role='alert']").filter({ hasText: "Không thể tải lịch." })).toBeVisible();
    await expect(page.getByText("Our anniversary", { exact: true })).toHaveCount(0);
    await page.unroute("**/api/calendar/events**");

    await page.getByRole("button", { name: "Tháng trước" }).click();
    await expect(page.getByRole("heading", { name: "tháng 2 năm 2028" })).toBeVisible();
    await page.getByRole("button", { name: "Tháng sau" }).click();
    await expect(page.getByRole("heading", { name: "tháng 3 năm 2028" })).toBeVisible();
    await context.clearCookies({ name: "ourspace_session" });
    await page.getByRole("button", { name: "Tháng trước" }).click();
    await expect(page.locator("div[role='alert']").filter({ hasText: "Đăng nhập để xem lịch của bạn." })).toBeVisible();
    await expect(page.getByText("Our anniversary", { exact: true })).toHaveCount(0);
    await expect(page.locator("html")).toHaveJSProperty(
      "scrollWidth",
      await page.locator("html").evaluate((node) => node.clientWidth),
    );
  } finally {
    if (privateEventIds.length) {
      await db.query(
        "UPDATE m10.resources SET deleted_at=clock_timestamp() WHERE id=ANY($1::uuid[]) AND deleted_at IS NULL",
        [privateEventIds],
      );
    }
    await db.query("UPDATE m10.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [sessions]);
    await secondContext.close();
    await db.end();
  }
});
