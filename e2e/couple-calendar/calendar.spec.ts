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
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", owners);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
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
    const overlapping = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'Overlapping appointment','appointment',NULL,'confirmed',false,'2028-02-29'::date,NULL,'Europe/Paris','2028-02-29T18:45'::timestamp,('2028-02-29T18:45'::timestamp AT TIME ZONE 'UTC')-interval '60 minutes',60::smallint,'2028-02-29T20:00'::timestamp,('2028-02-29T20:00'::timestamp AT TIME ZONE 'UTC')-interval '60 minutes',60::smallint) AS id",
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(overlapping.rows[0].id);
    const overnight = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'Overnight return','trip',NULL,'confirmed',false,'2028-02-29'::date,NULL,'UTC','2028-02-29T23:30'::timestamp,'2028-02-29T23:30'::timestamp AT TIME ZONE 'UTC',0::smallint,'2028-03-01T01:00'::timestamp,'2028-03-01T01:00'::timestamp AT TIME ZONE 'UTC',0::smallint) AS id",
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(overnight.rows[0].id);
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
    await secondContext.addCookies([{
      name: "ourspace_session",
      value: `${sessions[1]}:${tokens[1]}`,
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
    await expect(page.getByText("4 sự kiện có quyền xem", { exact: true })).toBeVisible();
    await expect(page.getByText("Cả ngày", { exact: true }).first()).toBeVisible();
    await expect(page.getByText("18:30", { exact: true })).toBeVisible();

    await page.getByRole("button", { name: "Tạo sự kiện ngày này" }).click();
    await expect(page.getByLabel("Ngày bắt đầu")).toHaveValue("2028-02-29");
    await page.getByRole("button", { name: "Lưu sự kiện riêng tư" }).click();
    await expect(page.getByText("Nhập tiêu đề sự kiện.")).toBeVisible();
    const retryTitle = "Private event saved once";
    await page.getByLabel(/Tiêu đề/).fill(retryTitle);

    let hideFirstAcknowledgement = true;
    let acceptedEventId = "";
    await page.route("**/api/calendar/events**", async (route) => {
      if (route.request().method() !== "POST" || !hideFirstAcknowledgement) {
        await route.continue();
        return;
      }
      hideFirstAcknowledgement = false;
      const response = await route.fetch();
      const result = await response.json() as { event: { id: string } };
      acceptedEventId = result.event.id;
      privateEventIds.push(acceptedEventId);
      await route.fulfill({
        status: 503,
        contentType: "application/json",
        body: JSON.stringify({ error: "unavailable" }),
      });
    });
    await page.getByRole("button", { name: "Lưu sự kiện riêng tư" }).click();
    await expect(page.getByText(/Chưa xác nhận lưu được/)).toBeVisible();
    const retryResponsePromise = page.waitForResponse((response) =>
      response.url().endsWith("/api/calendar/events") &&
      response.request().method() === "POST" &&
      response.status() === 201,
    );
    await page.getByRole("button", { name: "Lưu sự kiện riêng tư" }).click();
    const retryResponse = await retryResponsePromise;
    const retryResult = await retryResponse.json() as { event: { id: string } };
    expect(retryResult.event.id).toBe(acceptedEventId);
    await expect(page.getByRole("list").getByText(retryTitle, { exact: true })).toBeVisible();
    await page.unroute("**/api/calendar/events**");

    const partnerRead = await secondContext.request.get(
      "http://127.0.0.1:3103/api/calendar/events?from=2028-01-31&through=2028-03-12",
    );
    expect(partnerRead.status()).toBe(200);
    const partnerEvents = await partnerRead.json() as { events?: Array<{ title: string }> };
    expect(partnerEvents.events?.map((event) => event.title)).not.toContain(retryTitle);
    const duplicateCount = await db.query<{ count: string }>(
      "SELECT count(*)::text AS count FROM couple_calendar.events WHERE owner_id=$1 AND title=$2",
      [owners[0], retryTitle],
    );
    expect(duplicateCount.rows[0].count).toBe("1");
    await expect(page.getByText("5 sự kiện có quyền xem", { exact: true })).toBeVisible();

    await page.getByRole("button", { name: "Tạo sự kiện ngày này" }).click();
    await page.getByRole("radio", { name: "Sự kiện có giờ" }).check();
    await page.getByLabel(/Tiêu đề/).fill("Timed event in Paris");
    await page.getByLabel("Múi giờ IANA").fill("Europe/Paris");
    await page.getByLabel("Bắt đầu").fill("2028-02-29T18:30");
    const timedCreatePromise = page.waitForResponse((response) =>
      response.url().endsWith("/api/calendar/events") &&
      response.request().method() === "POST" &&
      response.status() === 201,
    );
    await page.getByRole("button", { name: "Lưu sự kiện riêng tư" }).click();
    const timedCreate = await timedCreatePromise;
    const timedResult = await timedCreate.json() as { event: { id: string } };
    privateEventIds.push(timedResult.event.id);
    await expect(page.getByText("Timed event in Paris", { exact: true })).toBeVisible();
    const timedRecord = await db.query<{ start_date: string; time_zone: string; start_local: string; start_offset_minutes: number }>(
      "SELECT start_date::text,time_zone,start_local::text,start_offset_minutes FROM couple_calendar.events WHERE id=$1",
      [timedResult.event.id],
    );
    expect(timedRecord.rows[0]).toMatchObject({
      start_date: "2028-02-29",
      time_zone: "Europe/Paris",
      start_offset_minutes: 60,
    });
    expect(timedRecord.rows[0].start_local).toContain("2028-02-29 18:30");
    await expect(page.getByText("6 sự kiện có quyền xem", { exact: true })).toBeVisible();
    await expect(page.getByText("18:30", { exact: true })).toHaveCount(2);

    await page.getByLabel("Đến ngày").fill("2028-11-01");
    await expect(page.getByRole("heading", { name: "tháng 11 năm 2028" })).toBeVisible();
    await page.getByRole("gridcell", { name: /Chủ Nhật, 5 tháng 11, 2028/i }).click();
    await page.getByRole("button", { name: "Tạo sự kiện ngày này" }).click();
    await page.getByRole("radio", { name: "Sự kiện có giờ" }).check();
    await page.getByLabel(/Tiêu đề/).fill("Repeated hour requires an offset");
    await page.getByLabel("Múi giờ IANA").fill("America/New_York");
    await page.getByLabel("Bắt đầu").fill("2028-11-05T01:30");
    await page.getByRole("button", { name: "Lưu sự kiện riêng tư" }).click();
    await expect(page.getByText(/Chọn độ lệch UTC cho lần xuất hiện/)).toBeVisible();
    const repeatedHourBeforeChoice = await db.query<{ count: string }>(
      "SELECT count(*)::text AS count FROM couple_calendar.events WHERE owner_id=$1 AND title=$2",
      [owners[0], "Repeated hour requires an offset"],
    );
    expect(repeatedHourBeforeChoice.rows[0].count).toBe("0");
    await page.getByRole("radio", { name: /UTC−04:00 · lần 1/ }).check();
    const repeatedHourCreatePromise = page.waitForResponse((response) =>
      response.url().endsWith("/api/calendar/events") &&
      response.request().method() === "POST" &&
      response.status() === 201,
    );
    await page.getByRole("button", { name: "Lưu sự kiện riêng tư" }).click();
    const repeatedHourCreate = await repeatedHourCreatePromise;
    const repeatedHourResult = await repeatedHourCreate.json() as { event: { id: string } };
    privateEventIds.push(repeatedHourResult.event.id);
    const repeatedHourRecord = await db.query<{ start_offset_minutes: number }>(
      "SELECT start_offset_minutes FROM couple_calendar.events WHERE id=$1",
      [repeatedHourResult.event.id],
    );
    expect(repeatedHourRecord.rows[0].start_offset_minutes).toBe(-240);
    await expect(page.getByRole("list").getByText("Repeated hour requires an offset", { exact: true })).toBeVisible();
    await expect(page.getByText("1 sự kiện có quyền xem", { exact: true })).toBeVisible();

    await page.getByRole("button", { name: "Tạo sự kiện ngày này" }).click();
    await page.getByRole("radio", { name: "Sự kiện có giờ" }).check();
    await page.getByLabel(/Tiêu đề/).fill("Invalid DST gap must not save");
    await page.getByLabel("Múi giờ IANA").fill("America/New_York");
    await page.getByLabel("Bắt đầu").fill("2025-03-09T02:30");
    await page.getByRole("button", { name: "Lưu sự kiện riêng tư" }).click();
    await expect(page.getByText("Giờ bắt đầu này không tồn tại do đổi giờ mùa hè. Chọn giờ khác.")).toBeVisible();
    await expect(page.getByLabel("Bắt đầu")).toHaveValue("2025-03-09T02:30");
    const invalidDstCount = await db.query<{ count: string }>(
      "SELECT count(*)::text AS count FROM couple_calendar.events WHERE owner_id=$1 AND title=$2",
      [owners[0], "Invalid DST gap must not save"],
    );
    expect(invalidDstCount.rows[0].count).toBe("0");
    page.once("dialog", (dialog) => dialog.accept());
    await page.getByRole("button", { name: "Bỏ qua" }).click();
    await expect(page.getByLabel(/Tiêu đề/)).toHaveCount(0);

    const todayKey = await page.evaluate(() => {
      const today = new Date();
      return `${today.getFullYear()}-${String(today.getMonth() + 1).padStart(2, "0")}-${String(today.getDate()).padStart(2, "0")}`;
    });
    await page.getByRole("button", { name: "Hôm nay" }).click();
    await expect(page.getByLabel("Đến ngày")).toHaveValue(todayKey);

    await page.goto("/calendar/week");
    const weekRead = page.waitForResponse((response) =>
      response.url().includes("/api/calendar/events?from=2028-02-28&through=2028-03-05") &&
      response.request().method() === "GET",
    );
    await page.getByLabel("Đến ngày").fill("2028-02-29");
    const weekResponse = await weekRead;
    expect(weekResponse.status()).toBe(200);
    await expect(page.getByRole("heading", { name: /28.*2.*5.*3.*2028/ })).toBeVisible();
    await expect(page.getByText("Our anniversary", { exact: true })).toBeVisible();
    await expect(page.getByText("Dinner together", { exact: true })).toBeVisible();
    await expect(page.getByText("Overlapping appointment", { exact: true })).toBeVisible();
    await expect(page.getByText("Overnight return", { exact: true })).toHaveCount(2);
    await expect(page.getByText("Partner private plan", { exact: true })).toHaveCount(0);
    await expect(page.getByText("Cả ngày", { exact: true }).first()).toBeVisible();
    await expect(page.getByText("23:30–01:00", { exact: true })).toBeVisible();
    await expect(page.getByText("Tiếp diễn · đến 01:00", { exact: true })).toBeVisible();
    await expect(page.locator("html")).toHaveJSProperty(
      "scrollWidth",
      await page.locator("html").evaluate((node) => node.clientWidth),
    );
    const nextWeekRead = page.waitForResponse((response) =>
      response.url().includes("/api/calendar/events?from=2028-03-06&through=2028-03-12") &&
      response.request().method() === "GET",
    );
    await page.getByRole("button", { name: "Tuần sau" }).click();
    expect((await nextWeekRead).status()).toBe(200);
    await expect(page.getByLabel("Đến ngày")).toHaveValue("2028-03-07");
    await page.getByRole("button", { name: "Tuần trước" }).click();
    await expect(page.getByLabel("Đến ngày")).toHaveValue("2028-02-29");
    await expect(page.getByText("Overnight return", { exact: true })).toHaveCount(2);

    await page.goto("/calendar/day");
    const dayReadResponsePromise = page.waitForResponse((response) =>
      response.url().includes("/api/calendar/events?from=2028-02-29&through=2028-02-29") &&
      response.request().method() === "GET",
    );
    await page.getByLabel("Đến ngày").fill("2028-02-29");
    await expect(page.getByRole("heading", { name: /thứ ba, 29 tháng 2, 2028/i })).toBeVisible();
    const dayReadResponse = await dayReadResponsePromise;
    expect(dayReadResponse.status()).toBe(200);
    await expect(page.getByText("6 sự kiện có quyền xem", { exact: true })).toBeVisible();
    await expect(page.getByRole("region", { name: "Sự kiện cả ngày" }).getByText("Our anniversary", { exact: true })).toBeVisible();
    await expect(page.getByRole("region", { name: "Sự kiện theo giờ" }).getByText("Dinner together", { exact: true })).toBeVisible();
    await expect(page.getByText("Overnight return", { exact: true })).toHaveCount(1);
    await expect(page.getByText("23:30–01:00", { exact: true })).toBeVisible();
    await expect(page.getByText("Partner private plan", { exact: true })).toHaveCount(0);
    await expect(page.locator("html")).toHaveJSProperty(
      "scrollWidth",
      await page.locator("html").evaluate((node) => node.clientWidth),
    );
    const nextDayRead = page.waitForResponse((response) =>
      response.url().includes("/api/calendar/events?from=2028-03-01&through=2028-03-01") &&
      response.request().method() === "GET",
    );
    await page.getByRole("button", { name: "Ngày sau" }).click();
    expect((await nextDayRead).status()).toBe(200);
    await expect(page.getByLabel("Đến ngày")).toHaveValue("2028-03-01");
    await expect(page.getByText("Overnight return", { exact: true })).toHaveCount(1);
    await expect(page.getByText("Tiếp diễn · đến 01:00", { exact: true })).toBeVisible();
    await page.getByRole("button", { name: "Ngày trước" }).click();
    await expect(page.getByLabel("Đến ngày")).toHaveValue("2028-02-29");

    await page.goto("/calendar/agenda");
    const agendaReadPromise = page.waitForResponse((response) =>
      response.url().includes("/api/calendar/events?from=2028-02-29&through=2028-03-13") &&
      response.request().method() === "GET",
    );
    await page.getByLabel("Từ ngày").fill("2028-02-29");
    const agendaResponse = await agendaReadPromise;
    expect(agendaResponse.status()).toBe(200);
    await expect(page.getByRole("heading", { name: /29.*2.*13.*3.*2028/ })).toBeVisible();
    await expect(page.getByRole("article", { name: /thứ ba, 29 tháng 2, 2028/i }).getByText("Our anniversary", { exact: true })).toBeVisible();
    await expect(page.getByText("Dinner together", { exact: true })).toBeVisible();
    await expect(page.getByText("Partner private plan", { exact: true })).toHaveCount(0);
    await expect(page.getByText("Overnight return", { exact: true })).toHaveCount(2);
    await expect(page.getByText("Tiếp diễn · đến 01:00", { exact: true })).toBeVisible();
    await expect(page.locator("html")).toHaveJSProperty(
      "scrollWidth",
      await page.locator("html").evaluate((node) => node.clientWidth),
    );
    const nextAgendaRead = page.waitForResponse((response) =>
      response.url().includes("/api/calendar/events?from=2028-03-14&through=2028-03-27") &&
      response.request().method() === "GET",
    );
    await page.getByRole("button", { name: "Khoảng thời gian sau" }).click();
    expect((await nextAgendaRead).status()).toBe(200);
    await expect(page.getByLabel("Từ ngày")).toHaveValue("2028-03-14");
    await page.getByRole("button", { name: "Khoảng thời gian trước" }).click();
    await expect(page.getByLabel("Từ ngày")).toHaveValue("2028-02-29");

    await page.goto("/calendar");
    await expect(page.getByRole("heading", { name: "Lịch của chúng mình" })).toBeVisible();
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
        "UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=ANY($1::uuid[]) AND deleted_at IS NULL",
        [privateEventIds],
      );
    }
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [sessions]);
    await secondContext.close();
    await db.end();
  }
});
