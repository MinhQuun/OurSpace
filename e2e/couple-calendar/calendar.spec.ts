import { expect, test, type Browser, type BrowserContext } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

async function impactFor(context: BrowserContext, path: string, day: string, scope: string) {
  const response = await context.request.get(path.replace(/\/occurrences$/, "?occurrence=" + day));
  expect(response.status()).toBe(200);
  const impact = (await response.json()).event.occurrence_impact[scope];
  expect(impact).toMatchObject({ scope, originalDate: day });
  return impact;
}

type CalendarActors = {
  db: Pool;
  owners: string[];
  sessions: string[];
  hashes: string[];
  secondContext: BrowserContext;
  privateEventIds: string[];
};

async function withCalendarActors(
  browser: Browser,
  context: BrowserContext,
  run: (actors: CalendarActors) => Promise<void>,
) {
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
  const secondContext = await browser.newContext({
    viewport: test.info().project.use.viewport ?? { width: 1280, height: 720 },
    deviceScaleFactor: test.info().project.use.deviceScaleFactor ?? 1,
    isMobile: test.info().project.use.isMobile ?? false,
    hasTouch: test.info().project.use.hasTouch ?? false,
  });
  const privateEventIds: string[] = [];

  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", owners);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [sessions[0], owners[0], hashes[0], sessions[1], owners[1], hashes[1]],
    );
    await db.query("INSERT INTO account_platform.personal_preferences(user_id,timezone) VALUES ($1,'UTC')", [owners[0]]);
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
    await run({ db, owners, sessions, hashes, secondContext, privateEventIds });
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
}

async function pairAccounts(db: Pool, owners: string[]) {
  const invitationId = randomUUID();
  const coupleSpaceId = randomUUID();
  await db.query("BEGIN");
  try {
    await db.query(
      "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [invitationId, owners[0], randomBytes(32).toString("hex")],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [invitationId, owners[1]],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
      [invitationId],
    );
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [coupleSpaceId, invitationId]);
    await db.query(
      "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
      [coupleSpaceId, owners[0], owners[1]],
    );
    await db.query("COMMIT");
  } catch (error) {
    await db.query("ROLLBACK");
    throw error;
  }
  return coupleSpaceId;
}

test("M05 adds a Date Plan or Activity once and respects the independent source grant", async ({ browser, page, context }) => {
  await withCalendarActors(browser, context, async ({ db, owners, hashes, secondContext, privateEventIds }) => {
    const space = await pairAccounts(db, owners);
    const origin = "http://127.0.0.1:3103";
    const headers = { origin };
    const events = origin + "/api/calendar/events";
    for (const [moduleName, kind, label] of [
      ["M03", "date_plan", "Kế hoạch hẹn"],
      ["M04", "activity", "Hoạt động"],
    ] as const) {
      const resourceId = randomUUID(), grant = randomUUID();
      await db.query("INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,$2,$3,$4)",
        [resourceId, moduleName, kind, owners[1]]);
      const data = {
        commandId: randomUUID(), title: "Schedule " + moduleName, category: "personal",
        status: "confirmed", source: { resourceId, version: 1 },
        timing: { kind: "timed", startLocal: "2028-02-29T19:00", timeZone: "Asia/Ho_Chi_Minh" },
      };
      const add = () => context.request.post(events, { headers, data });
      expect((await add()).status()).toBe(403);
      await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",
        [grant, resourceId, owners[1], owners[0], space]);
      const stale = await context.request.post(events, {
        headers, data: { ...data, source: { resourceId, version: 2 } },
      });
      expect(stale.status()).toBe(409);
      const created = await add();
      expect(created.status()).toBe(201);
      const { event } = await created.json();
      privateEventIds.push(event.id);
      expect(await (await add()).json()).toEqual({ event });
      const path = events + "/" + event.id;
      expect((await secondContext.request.get(path)).status()).toBe(403);
      const links = (await (await context.request.get(path + "/sources")).json()).sourceLinks;
      expect(links).toMatchObject([{ source_module: moduleName, state: "linked" }]);
      const proposal = await context.request.patch(path + "/sources/" + links[0].link_id, {
        headers, data: {
          commandId: randomUUID(), action: "propose", eventVersion: 1, linkVersion: 1, sourceVersion: 1,
          timing: { ...data.timing, startLocal: "2028-03-01T20:00" },
        },
      });
      expect(await proposal.json()).toMatchObject({ outcome: "applied", eventVersion: 2 });
      await page.goto("/calendar/events/" + event.id);
      await expect(page.getByText(label + " · sự kiện", { exact: true })).toBeVisible();
      expect(await (await add()).json()).toEqual({ event });
      await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,1,true)",
        [hashes[1], randomUUID(), resourceId, grant]);
      expect((await add()).status()).toBe(403);
      await page.reload();
      await expect(page.getByRole("heading", { name: data.title })).toBeVisible();
      await expect(page.getByText(label + " · sự kiện", { exact: true })).toHaveCount(0);
      const cancel = { headers, data: { commandId: randomUUID(), expectedVersion: 2, scope: "event", confirmed: true } };
      for (let attempt = 0; attempt < 2; attempt++) {
        expect((await context.request.post(path + "/cancel", cancel)).status()).toBe(200);
      }
      expect((await db.query("SELECT id FROM account_platform.resources WHERE id=$1 AND deleted_at IS NULL", [resourceId])).rowCount).toBe(1);
    }
  });
});

async function createDinner(db: Pool, hashes: string[], privateEventIds: string[]) {
  const timed = await db.query<{ id: string }>(
    "SELECT app_internal.register_calendar_event($1,$2,'Dinner together','couple_date',NULL,'confirmed',false,'2028-02-29'::date,NULL,'Europe/Paris','2028-02-29T18:30'::timestamp,('2028-02-29T18:30'::timestamp AT TIME ZONE 'UTC')-interval '60 minutes',60::smallint,NULL,NULL,NULL) AS id",
    [hashes[0], randomUUID()],
  );
  privateEventIds.push(timed.rows[0].id);
  return timed;
}

test("M05 Month View shows only authorized Events on desktop and mobile", async ({ browser, page, context }) => {
  test.setTimeout(90_000);
  await withCalendarActors(browser, context, async ({ db, owners, sessions, hashes, secondContext, privateEventIds }) => {
    const created = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'Our anniversary','anniversary',NULL,'confirmed',true,'2028-02-29'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(created.rows[0].id);
    await createDinner(db, hashes, privateEventIds);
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
    await page.goto("/calendar");
    await expect(page.getByRole("heading", { name: "Lịch của chúng mình" })).toBeVisible();
    await page.getByRole("button", { name: "Thêm ngày kỷ niệm" }).click();
    await page.getByLabel("Tên kỷ niệm").fill("Kỷ niệm kiểm thử giao diện");
    await page.getByLabel("Loại kỷ niệm").fill("relationship");
    await page.getByLabel("Ngày nguồn").fill("2024-02-29");
    await page.getByLabel("Múi giờ tham chiếu").fill("Asia/Ho_Chi_Minh");
    let firstCommand: string | undefined;
    await page.route("**/api/calendar/anniversaries", async (route) => {
      firstCommand = route.request().postDataJSON().commandId;
      expect((await route.fetch()).status()).toBe(201);
      await route.abort("failed");
    }, { times: 1 });
    await page.getByRole("button", { name: "Lưu ngày kỷ niệm" }).click();
    await expect(page.getByText("Chưa nhận được phản hồi. Hãy lưu lại.")).toBeVisible();
    const anniversaryCreate = page.waitForResponse((response) =>
      response.url().endsWith("/api/calendar/anniversaries") && response.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Lưu ngày kỷ niệm" }).click();
    const anniversaryResponse = await anniversaryCreate;
    expect(anniversaryResponse.status()).toBe(201);
    expect(anniversaryResponse.request().postDataJSON().commandId).toBe(firstCommand);
    const anniversaryRecord = await db.query<{ id: string }>(
      "SELECT id FROM couple_calendar.anniversaries WHERE owner_id=$1 AND name=$2",
      [owners[0], "Kỷ niệm kiểm thử giao diện"],
    );
    expect(anniversaryRecord.rows).toHaveLength(1);
    privateEventIds.push(anniversaryRecord.rows[0].id);
    const anniversaryItem = page.getByRole("listitem").filter({ hasText: "Kỷ niệm kiểm thử giao diện" });
    await expect(anniversaryItem).toContainText("Ngày nguồn 2024-02-29");
    await expect(anniversaryItem).toContainText("Asia/Ho_Chi_Minh");
    const outsiderAnniversaries = await secondContext.request.get("http://127.0.0.1:3103/api/calendar/anniversaries");
    expect(outsiderAnniversaries.status()).toBe(200);
    expect(await outsiderAnniversaries.json()).toMatchObject({ anniversaries: [] });
    const outsiderAnniversaryDetail = await secondContext.request.get(
      `http://127.0.0.1:3103/api/calendar/anniversaries/${anniversaryRecord.rows[0].id}`,
    );
    expect(outsiderAnniversaryDetail.status()).toBe(403);
    const coupleSpaceId = await pairAccounts(db, owners);
    const grantId = randomUUID();
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [grantId, anniversaryRecord.rows[0].id, owners[0], owners[1], coupleSpaceId],
    );
    const partnerAnniversaries = await secondContext.request.get("http://127.0.0.1:3103/api/calendar/anniversaries");
    expect(partnerAnniversaries.status()).toBe(200);
    expect(await partnerAnniversaries.json()).toMatchObject({ anniversaries: [{ id: anniversaryRecord.rows[0].id }] });
    const partnerAnniversaryDetail = await secondContext.request.get(
      `http://127.0.0.1:3103/api/calendar/anniversaries/${anniversaryRecord.rows[0].id}`,
    );
    expect(partnerAnniversaryDetail.status()).toBe(200);
    await anniversaryItem.getByRole("button", { name: "Sửa ngày nguồn Kỷ niệm kiểm thử giao diện" }).click();
    await page.getByLabel("Ngày nguồn mới").fill("2024-03-01");
    await expect(page.getByText(/Ngày mới sẽ tính lại bộ đếm/)).toBeVisible();
    const anniversaryEdit = page.waitForResponse((response) =>
      response.url().endsWith(`/api/calendar/anniversaries/${anniversaryRecord.rows[0].id}`) && response.request().method() === "PATCH",
    );
    await page.getByRole("button", { name: "Lưu ngày nguồn" }).click();
    const anniversaryEditResponse = await anniversaryEdit;
    expect(anniversaryEditResponse.status()).toBe(200);
    await expect(anniversaryItem).toContainText("Ngày nguồn 2024-03-01");
    expect((await db.query("SELECT 1 FROM couple_calendar.anniversaries WHERE id=$1 AND original_date='2024-03-01'", [anniversaryRecord.rows[0].id])).rowCount).toBe(1);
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
    await expect(page.getByText("17:30", { exact: true })).toBeVisible();

    await page.getByRole("button", { name: "Tạo sự kiện ngày này" }).click();
    await expect(page.getByLabel("Ngày bắt đầu")).toHaveValue("2028-02-29");
    await page.getByRole("button", { name: "Lưu sự kiện riêng tư" }).click();
    await expect(page.getByText("Nhập tiêu đề sự kiện.")).toBeVisible();
    const retryTitle = "Private event saved once";
    await page.getByLabel(/Tiêu đề/).fill(retryTitle);
    await page.getByLabel("Chu kỳ").selectOption("weekly");
    await page.getByLabel(/Số lần/).fill("4");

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
    const invalidEnd = await context.request.post("http://127.0.0.1:3103/api/calendar/events", {
      headers: { origin: "http://127.0.0.1:3103" },
      data: { commandId: randomUUID(), title: "Invalid bounds", category: "personal",
        timing: { kind: "all_day", startDate: "2028-01-01" },
        recurrenceRule: { frequency: "daily", interval: 1, endDate: "2027-12-31" } },
    });
    expect(invalidEnd.status()).toBe(400);
    const leapSeries = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event_with_recurrence($1,$2,'Leap day series','personal',NULL,'confirmed',true,'2028-02-29'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{\"frequency\":\"yearly\",\"interval\":1,\"count\":3}'::jsonb) AS id",
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(leapSeries.rows[0].id);
    const leapResponse = await context.request.get(
      "http://127.0.0.1:3103/api/calendar/events?from=2028-02-29&through=2029-02-28",
    );
    expect(leapResponse.status()).toBe(200);
    const leapBody = await leapResponse.json() as { events?: Array<{ id: string; start_date: string }> };
    expect(leapBody.events?.filter((event) => event.id === leapSeries.rows[0].id).map((event) => event.start_date)).toEqual([
      "2028-02-29", "2029-02-28",
    ]);
    const leapNextResponse = await context.request.get(
      "http://127.0.0.1:3103/api/calendar/events?from=2030-02-28&through=2030-02-28",
    );
    expect(leapNextResponse.status()).toBe(200);
    const leapNextBody = await leapNextResponse.json() as { events?: Array<{ id: string; start_date: string }> };
    expect(leapNextBody.events?.filter((event) => event.id === leapSeries.rows[0].id).map((event) => event.start_date)).toEqual([
      "2030-02-28",
    ]);
    const savedSeries = await db.query<{ frequency: string; count: number }>(
      "SELECT recurrence_rule->>'frequency' AS frequency,(recurrence_rule->>'count')::int AS count FROM couple_calendar.event_series WHERE event_id=$1",
      [retryResult.event.id],
    );
    expect(savedSeries.rows).toEqual([{ frequency: "weekly", count: 4 }]);
    const recurrenceRead = await context.request.get(
      "http://127.0.0.1:3103/api/calendar/events?from=2028-02-29&through=2028-03-28",
    );
    expect(recurrenceRead.status()).toBe(200);
    const recurrenceBody = await recurrenceRead.json() as { events?: Array<{ id: string; title: string; start_date: string; occurrence_id?: string }> };
    const savedOccurrences = recurrenceBody.events?.filter((event) => event.id === retryResult.event.id) ?? [];
    expect(savedOccurrences.map((event) => event.start_date)).toEqual([
      "2028-02-29", "2028-03-07", "2028-03-14", "2028-03-21",
    ]);
    expect(new Set(savedOccurrences.map((event) => event.occurrence_id)).size).toBe(4);
    await page.goto(`/calendar/events/${retryResult.event.id}?occurrence=2028-03-07`);
    await expect(page.getByRole("heading", { name: retryTitle })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Occurrence của chuỗi lặp" })).toBeVisible();
    await expect(page.getByRole("button", { name: "Hủy sự kiện", exact: true })).toHaveCount(0);
    const invalidCancel = await context.request.post(`http://127.0.0.1:3103/api/calendar/events/${retryResult.event.id}/cancel`, {
      headers: { origin: "http://127.0.0.1:3103" },
      data: { commandId: randomUUID(), expectedVersion: 1, scope: "event", confirmed: true },
    });
    expect(invalidCancel.status()).toBe(400);
    await page.getByLabel("Hủy recurrence").check();
    await expect(page.getByLabel("Phạm vi thay đổi")).toHaveValue("this_occurrence");
    page.once("dialog", async dialog => {
      expect(dialog.message()).toContain("Chỉ hủy lần lặp");
      await dialog.accept();
    });
    const cancelOccurrenceResponsePromise = page.waitForResponse((response) =>
      response.url().endsWith(`/api/calendar/events/${retryResult.event.id}/occurrences`) &&
      response.request().method() === "POST" && response.status() === 200,
    );
    await page.getByRole("button", { name: "Lưu thay đổi occurrence" }).click();
    expect((await cancelOccurrenceResponsePromise).status()).toBe(200);
    expect((await db.query(
      "SELECT 1 FROM couple_calendar.event_occurrence_exceptions WHERE series_event_id=$1 AND original_date='2028-03-07' AND is_cancelled",
      [retryResult.event.id],
    )).rowCount).toBe(1);
    await page.goto(`/calendar/events/${retryResult.event.id}?occurrence=2028-03-14`);
    await expect(page.getByRole("heading", { name: "Occurrence của chuỗi lặp" })).toBeVisible();
    await page.getByLabel("Hủy recurrence").check();
    await page.getByLabel("Phạm vi thay đổi").selectOption("this_and_following");
    page.once("dialog", async dialog => {
      expect(dialog.message()).toContain("Hủy từ ngày");
      await dialog.accept();
    });
    const cancelFollowingResponsePromise = page.waitForResponse((response) =>
      response.url().endsWith(`/api/calendar/events/${retryResult.event.id}/occurrences`) &&
      response.request().method() === "POST" && response.status() === 200,
    );
    await page.getByRole("button", { name: "Lưu thay đổi occurrence" }).click();
    const followingResponse = await cancelFollowingResponsePromise;
    expect(followingResponse.status()).toBe(200);
    const retryScope = (commandId: string) => context.request.post(followingResponse.url(), {
      headers: { origin: "http://127.0.0.1:3103" },
      data: { ...followingResponse.request().postDataJSON(), commandId },
    });
    expect((await retryScope(followingResponse.request().postDataJSON().commandId)).status()).toBe(200);
    expect((await retryScope(randomUUID())).status()).toBe(400);
    const changedReplay = await context.request.post(followingResponse.url(), {
      headers: { origin: "http://127.0.0.1:3103" },
      data: { ...followingResponse.request().postDataJSON(), originalDate: "2028-03-21" },
    });
    expect(changedReplay.status()).toBe(400);
    const truncatedSeries = await db.query<{ recurrence_rule: { count?: number; endDate?: string } }>(
      "SELECT recurrence_rule FROM couple_calendar.event_series WHERE event_id=$1",
      [retryResult.event.id],
    );
    expect(truncatedSeries.rows[0].recurrence_rule).toEqual(expect.objectContaining({ endDate: "2028-03-13" }));
    expect(truncatedSeries.rows[0].recurrence_rule).not.toHaveProperty("count");
    expect((await db.query(
      "SELECT 1 FROM couple_calendar.event_occurrence_exceptions WHERE series_event_id=$1 AND original_date='2028-03-07' AND is_cancelled",
      [retryResult.event.id],
    )).rowCount).toBe(1);
    const editableSeries = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event_with_recurrence($1,$2,'Scoped edit series','personal',NULL,'confirmed',true,'2028-04-03'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{\"frequency\":\"weekly\",\"interval\":1,\"weekdays\":[1],\"count\":4}'::jsonb) AS id",
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(editableSeries.rows[0].id);
    await page.goto(`/calendar/events/${editableSeries.rows[0].id}?occurrence=2028-04-10`);
    await expect(page.getByRole("heading", { name: "Occurrence của chuỗi lặp" })).toBeVisible();
    await page.getByLabel("Chỉnh sửa tiêu đề và mô tả").check();
    await page.getByLabel("Tiêu đề", { exact: true }).fill("Edited occurrence");
    await page.getByLabel("Mô tả", { exact: true }).fill("One date only");
    const editOneResponsePromise = page.waitForResponse((response) =>
      response.url().endsWith(`/api/calendar/events/${editableSeries.rows[0].id}/occurrences`) &&
      response.request().method() === "POST" && response.status() === 200,
    );
    await page.getByRole("button", { name: "Lưu thay đổi occurrence" }).click();
    expect((await editOneResponsePromise).status()).toBe(200);
    const editOneList = await context.request.get(
      "http://127.0.0.1:3103/api/calendar/events?from=2028-04-03&through=2028-04-24",
    );
    const editOneEvents = (await editOneList.json() as { events?: Array<{ id: string; title: string }> }).events
      ?.filter((event) => event.id === editableSeries.rows[0].id) ?? [];
    expect(editOneEvents.map((event) => event.title)).toEqual([
      "Scoped edit series", "Edited occurrence", "Scoped edit series", "Scoped edit series",
    ]);
    await page.goto(`/calendar/events/${editableSeries.rows[0].id}?occurrence=2028-04-10`);
    await page.getByLabel("Chỉnh sửa tiêu đề và mô tả").check();
    await page.getByLabel("Tiêu đề", { exact: true }).fill("Edited future series");
    await page.getByLabel("Phạm vi thay đổi").selectOption("this_and_following");
    page.once("dialog", dialog => {
      expect(dialog.message()).toContain("Những lần trước không đổi");
      expect(dialog.message()).toContain("Thay đổi tiêu đề hoặc mô tả");
      void dialog.accept();
    });
    const editFutureResponse = page.waitForResponse(response =>
      response.url().endsWith(`/api/calendar/events/${editableSeries.rows[0].id}/occurrences`) &&
      response.request().method() === "POST" && response.status() === 200);
    await page.getByRole("button", { name: "Lưu thay đổi occurrence" }).click();
    expect((await editFutureResponse).status()).toBe(200);
    const afterUiFuture = await context.request.get("http://127.0.0.1:3103/api/calendar/events?from=2028-04-03&through=2028-04-24");
    expect(((await afterUiFuture.json() as { events?: Array<{id:string;title:string}> }).events ?? [])
      .filter(event => event.id === editableSeries.rows[0].id).map(event => event.title)).toEqual([
        "Scoped edit series", "Edited future series", "Edited future series", "Edited future series",
      ]);
    const editScopePath = `http://127.0.0.1:3103/api/calendar/events/${editableSeries.rows[0].id}/occurrences`;
    const preview = (day: string, scope: string) => impactFor(context, editScopePath, day, scope);
    const editFollowing = await context.request.post(editScopePath, {
      headers: { origin: "http://127.0.0.1:3103" },
      data: { impact: await preview("2028-04-17", "this_and_following"), commandId: randomUUID(), scope: "this_and_following", originalDate: "2028-04-17", changes: { title: "Rest of series" } },
    });
    expect(editFollowing.status()).toBe(200);
    const editFollowingList = await context.request.get(
      "http://127.0.0.1:3103/api/calendar/events?from=2028-04-03&through=2028-04-24",
    );
    const editFollowingEvents = (await editFollowingList.json() as { events?: Array<{ id: string; title: string }> }).events
      ?.filter((event) => event.id === editableSeries.rows[0].id) ?? [];
    expect(editFollowingEvents.map((event) => event.title)).toEqual([
      "Scoped edit series", "Edited future series", "Rest of series", "Rest of series",
    ]);
    const editEntire = await context.request.post(editScopePath, {
      headers: { origin: "http://127.0.0.1:3103" },
      data: { impact: await preview("2028-04-24", "entire_series"), commandId: randomUUID(), scope: "entire_series", originalDate: "2028-04-24", changes: { title: "Entire series changed" } },
    });
    expect(editEntire.status()).toBe(200);
    const editEntireList = await context.request.get(
      "http://127.0.0.1:3103/api/calendar/events?from=2028-04-03&through=2028-04-24",
    );
    const editEntireEvents = (await editEntireList.json() as { events?: Array<{ id: string; title: string }> }).events
      ?.filter((event) => event.id === editableSeries.rows[0].id) ?? [];
    expect(editEntireEvents.map((event) => event.title)).toEqual([
      "Entire series changed", "Entire series changed", "Entire series changed", "Entire series changed",
    ]);
    const lastPreview = await preview("2028-04-24", "this_occurrence");
    const cancelOccurrence = await context.request.post(editScopePath, {
      headers: { origin: "http://127.0.0.1:3103" },
      data: { impact: lastPreview, commandId: randomUUID(), scope: "this_occurrence", originalDate: "2028-04-24", cancelled: true },
    });
    expect(cancelOccurrence.status()).toBe(200);
    const staleMove = await context.request.post(editScopePath, {
      headers: { origin: "http://127.0.0.1:3103" },
      data: { impact: lastPreview, commandId: randomUUID(), scope: "this_occurrence", originalDate: "2028-04-24", overrideStartDate: "2028-04-25", cancelled: false },
    });
    expect(staleMove.status()).toBe(409);
    expect((await db.query(
      "SELECT 1 FROM couple_calendar.event_occurrence_exceptions WHERE series_event_id=$1 AND original_date='2028-04-24' AND is_cancelled",
      [editableSeries.rows[0].id],
    )).rowCount).toBe(1);
    expect((await db.query(
      "SELECT 1 FROM couple_calendar.event_occurrence_edits WHERE series_event_id=$1 HAVING count(*)=4",
      [editableSeries.rows[0].id],
    )).rowCount).toBe(1);

    await page.goto("/calendar");
    await page.getByLabel("Đến ngày").fill("2028-02-29");
    await expect(page.getByRole("heading", { name: "tháng 2 năm 2028" })).toBeVisible();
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
    await expect(page.getByText("6 sự kiện có quyền xem", { exact: true })).toBeVisible();

    await page.getByRole("button", { name: "Tạo sự kiện ngày này" }).click();
    await page.getByRole("radio", { name: "Sự kiện có giờ" }).check();
    await page.getByLabel(/Tiêu đề/).fill("Timed event in Paris");
    await page.getByLabel("Múi giờ IANA").fill("Europe/Paris");
    await page.getByLabel("Bắt đầu").fill("2028-02-29T18:30");
    await page.getByLabel("Kết thúc", {exact:true}).fill("2028-02-29T19:30");
    const timedCreatePromise = page.waitForResponse((response) =>
      response.url().endsWith("/api/calendar/events") &&
      response.request().method() === "POST" &&
      response.status() === 201,
    );
    await page.getByRole("button", { name: "Lưu sự kiện riêng tư" }).click();
    await expect(page.locator("form").getByRole("alert")).toContainText("Overlapping appointment");
    await expect(page.locator("form").getByRole("alert")).not.toContainText("Our anniversary");
    await page.getByRole("button",{name:"Vẫn lưu sự kiện"}).click();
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
    await expect(page.getByText("7 sự kiện có quyền xem", { exact: true })).toBeVisible();
    await expect(page.getByText("17:30", { exact: true })).toHaveCount(2);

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
    await page.getByLabel("Kết thúc",{exact:true}).fill("2028-11-05T02:30");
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

    const todayKey = new Date().toISOString().slice(0, 10);
    await page.getByRole("button", { name: "Hôm nay" }).click();
    await expect(page.getByLabel("Đến ngày")).toHaveValue(todayKey);

    const boundary = await db.query<{ id: string }>(
      `SELECT app_internal.register_calendar_event($1,$2,'Monday in Tokyo','appointment',NULL,'confirmed',false,
        '2028-03-06',NULL,'Asia/Tokyo','2028-03-06 01:00','2028-03-05 16:00Z',540::smallint,
        '2028-03-06 02:00','2028-03-05 17:00Z',540::smallint) AS id`, [hashes[0], randomUUID()],
    );
    privateEventIds.push(boundary.rows[0].id);
    await db.query("UPDATE account_platform.personal_preferences SET timezone='Asia/Tokyo',hour_cycle='h12' WHERE user_id=$1", [owners[0]]);
    await page.goto("/calendar/week");
    await expect(page.getByText("Múi giờ hiển thị · Asia/Tokyo")).toBeVisible();
    await page.getByLabel("Đến ngày").fill("2028-02-29");
    await expect(page.getByText("Our anniversary", { exact: true })).toBeVisible();
    await expect(page.getByText("Monday in Tokyo")).toHaveCount(0);
    await page.getByRole("button", { name: "Tuần sau" }).click();
    await expect(page.getByText("Monday in Tokyo")).toBeVisible();
    await expect(page.getByText(/01:00.*02:00/)).toBeVisible();
    await db.query("UPDATE account_platform.personal_preferences SET timezone='UTC',hour_cycle='h23' WHERE user_id=$1", [owners[0]]);

    await page.goto("/calendar/week");
    await expect(page.getByText("Múi giờ hiển thị · UTC")).toBeVisible();
    const weekRead = page.waitForResponse((response) =>
      response.url().includes("/api/calendar/events?from=2028-02-28&through=2028-03-05") &&
      response.request().method() === "GET",
    );
    await page.getByLabel("Đến ngày").fill("2028-02-29");
    const weekResponse = await weekRead;
    await expect(page.getByText("Monday in Tokyo")).toBeVisible();
    await expect(page.getByText("16:00–17:00", { exact: true })).toBeVisible();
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
    await expect(page.getByText("7 sự kiện có quyền xem", { exact: true })).toBeVisible();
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
    const sevenDays = page.waitForResponse((response) =>
      response.url().includes("/api/calendar/events?from=2028-02-29&through=2028-03-06"),
    );
    await page.getByLabel("Hiển thị", { exact: true }).selectOption("7");
    expect((await sevenDays).status()).toBe(200);
    await expect(page.getByText("Overnight return", { exact: true })).toHaveCount(2);
    await expect(page.getByText("Partner private plan", { exact: true })).toHaveCount(0);
    await page.getByRole("button", { name: "Khoảng thời gian sau" }).click();
    await expect(page.getByLabel("Từ ngày")).toHaveValue("2028-03-07");
    await page.getByRole("button", { name: "Khoảng thời gian trước" }).click();
    await expect(page.getByLabel("Từ ngày")).toHaveValue("2028-02-29");
    await expect(page.getByText("Tiếp diễn · đến 01:00", { exact: true })).toBeVisible();

    await page.goto(`/calendar/events/${overnight.rows[0].id}`);
    await page.getByRole("button", { name: "Chỉnh sửa sự kiện" }).click();
    await expect(page.getByLabel("Ngày kết thúc mới")).toHaveValue("2028-03-01");
    await page.getByLabel("Tiêu đề").fill("Overnight return edited");
    await page.route("**/api/calendar/events/" + overnight.rows[0].id, async (route) => {
      expect(route.request().method()).toBe("PATCH");
      const result = await route.fetch();
      expect(result.status()).toBe(200);
      await route.abort("connectionreset");
    }, { times: 1 });
    await page.getByRole("button", { name: "Lưu thay đổi" }).click();
    await expect(page.getByText("Chưa xác nhận được thay đổi. Hãy thử lưu lại.")).toBeVisible();
    await expect(page.getByLabel("Tiêu đề")).toHaveValue("Overnight return edited");
    await expect(page.getByText("Đã cập nhật sự kiện.")).toHaveCount(0);
    await page.getByRole("button", { name: "Lưu thay đổi" }).click();
    await expect(page.getByText("Đã cập nhật sự kiện.")).toBeVisible();
    const updated = await page.request.get(`/api/calendar/events/${overnight.rows[0].id}`);
    expect((await updated.json()).event).toMatchObject({
      title: "Overnight return edited",
      start_at: "2028-02-29T23:30:00.000Z", end_at: "2028-03-01T01:00:00.000Z",
      start_offset_minutes: 0, end_offset_minutes: 0,
    });
    expect((await db.query("SELECT version::int FROM couple_calendar.events WHERE id=$1",
      [overnight.rows[0].id])).rows[0].version).toBe(2);
    // A separate signed-in device sees the same date boundary and acknowledged edit.
    const mobile = test.info().project.name === "desktop";
    const otherDevice = await browser.newContext({
      viewport: mobile ? { width: 412, height: 915 } : { width: 1280, height: 720 },
      isMobile: mobile, hasTouch: mobile, timezoneId: "America/Los_Angeles",
    });
    try {
      const deviceId = randomUUID();
      const deviceToken = randomBytes(32).toString("base64url");
      sessions.push(deviceId);
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
        [deviceId, owners[0], createHash("sha256").update(deviceToken).digest("hex")]);
      await otherDevice.addCookies([{
        name: "ourspace_session", value: deviceId + ":" + deviceToken, url: "http://127.0.0.1:3103",
        httpOnly: true, sameSite: "Lax",
      }]);
      const headers = { origin: "http://127.0.0.1:3103" };
      const move = await context.request.post(editScopePath, {
        headers, data: {
          impact: await preview("2028-04-10", "this_occurrence"),
          commandId: randomUUID(), scope: "this_occurrence", originalDate: "2028-04-10",
          overrideStartDate: "2028-04-11", cancelled: false,
        },
      });
      expect(move.status()).toBe(200);
      const eventPath = headers.origin + "/api/calendar/events/" + editableSeries.rows[0].id;
      const remindersPath = eventPath + "/reminders?date=2028-04-10";
      const personal = await context.request.post(remindersPath, {
        headers, data: { commandId: randomUUID(), enabled: true, offsets: [15] },
      });
      expect(personal.ok()).toBe(true);
      const firstDevice = (await (await context.request.get(remindersPath)).json()).reminders;
      expect(firstDevice).toMatchObject([{ offset_minutes: 15, enabled: true, due_at: "2028-04-10T23:45:00.000Z" }]);
      expect((await (await otherDevice.request.get(remindersPath)).json()).reminders).toEqual(firstDevice);
      const moved = (await (await otherDevice.request.get(eventPath + "?occurrence=2028-04-10")).json()).event;
      expect(moved).toMatchObject({
        start_date: "2028-04-11", original_start_date: "2028-04-10", title: "Entire series changed",
      });
      expect((await secondContext.request.get(remindersPath)).status()).toBe(403);
      const device = await otherDevice.newPage();
      await device.clock.setFixedTime(new Date("2028-02-29T23:59:00Z"));
      await device.goto("/calendar/day");
      await expect(device.getByText("Múi giờ hiển thị · UTC")).toBeVisible();
      await expect(device.getByLabel("Đến ngày")).toHaveValue("2028-02-29");
      await expect(device.getByText("Overnight return edited")).toBeVisible();
      await expect(device.getByText("23:30–01:00", { exact: true })).toBeVisible();
      await device.clock.setFixedTime(new Date("2028-03-01T00:01:00Z"));
      await device.getByRole("button", { name: "Hôm nay" }).click();
      await expect(device.getByLabel("Đến ngày")).toHaveValue("2028-03-01");
      await expect(device.getByText("Tiếp diễn · đến 01:00", { exact: true })).toBeVisible();
    } finally {
      await otherDevice.close();
    }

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
    await page.goto("/calendar");
    await expect(page.getByRole("heading", { name: "Lịch của chúng mình" })).toBeVisible();

    await context.clearCookies({ name: "ourspace_session" });
    await page.getByRole("button", { name: "Tháng trước" }).click();
    await expect(page.locator("div[role='alert']").filter({ hasText: "Đăng nhập để xem lịch của bạn." })).toBeVisible();
    await expect(page.getByText("Our anniversary", { exact: true })).toHaveCount(0);
    await expect(page.locator("html")).toHaveJSProperty(
      "scrollWidth",
      await page.locator("html").evaluate((node) => node.clientWidth),
    );
  });
});

test("M05 recurrence boundaries, whole-series cancellation and revoked editor", async ({ browser, context, page }) => {
  await withCalendarActors(browser, context, async ({ db, owners, hashes, secondContext, privateEventIds }) => {
    const coupleSpaceId = await pairAccounts(db, owners);
    const dstSeries = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event_with_recurrence($1,$2,'DST gap series','personal',NULL,'confirmed',false,'2026-03-01'::date,NULL,'America/New_York','2026-03-01T02:30'::timestamp,'2026-03-01T07:30:00Z'::timestamptz,-300::smallint,'2026-03-01T03:30'::timestamp,'2026-03-01T08:30:00Z'::timestamptz,-300::smallint,'{\"frequency\":\"weekly\",\"interval\":1,\"weekdays\":[0],\"count\":2,\"dstGapPolicy\":\"shift_forward\",\"dstFoldPolicy\":\"later\"}'::jsonb) AS id",
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(dstSeries.rows[0].id);
    await page.goto("/calendar/events/" + dstSeries.rows[0].id + "?occurrence=2026-03-01");
    await page.getByLabel("Đổi quy tắc lặp").check();
    await page.getByLabel("Số lần tính từ mốc").fill("3");
    await expect(page.getByText(/Ngày theo quy tắc trước/)).toContainText("2026-03-08 03:30 (đã dịch giờ)");
    const dstResponse = await context.request.get(
      "http://127.0.0.1:3103/api/calendar/events?from=2026-03-01&through=2026-03-08",
    );
    const dstResponseBody = await dstResponse.text();
    expect(dstResponse.status(), dstResponseBody).toBe(200);
    const dstBody = JSON.parse(dstResponseBody) as { events?: Array<{ id: string; end_local: string; start_local?: string; start_at?: string; start_offset_minutes?: number }> };
    const dstOccurrences = dstBody.events?.filter((event) => event.id === dstSeries.rows[0].id) ?? [];
    expect(dstOccurrences.map((event) => [event.start_local, event.start_at, event.start_offset_minutes])).toEqual([
      ["2026-03-01T02:30:00", "2026-03-01T07:30:00.000Z", -300],
      ["2026-03-08T03:30:00", "2026-03-08T07:30:00.000Z", -240],
    ]);
    expect(dstOccurrences.map(event => event.end_local)).toEqual(["2026-03-01T03:30:00", "2026-03-08T04:30:00"]);
    const monthEndSeries = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event_with_recurrence($1,$2,'Month end','personal',NULL,'confirmed',true,'2026-01-31'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{\"frequency\":\"monthly\",\"interval\":1,\"dayOfMonth\":31,\"count\":5}'::jsonb) AS id",
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(monthEndSeries.rows[0].id);
    const monthEndResponse = await context.request.get(
      "http://127.0.0.1:3103/api/calendar/events?from=2026-02-01&through=2026-05-31",
    );
    const monthEndBody = await monthEndResponse.json() as { events?: Array<{ id: string; start_date: string }> };
    expect(monthEndBody.events?.filter((event) => event.id === monthEndSeries.rows[0].id).map((event) => event.start_date)).toEqual([
      "2026-02-28", "2026-03-31", "2026-04-30", "2026-05-31",
    ]);
    const foldSeries = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event_with_recurrence($1,$2,'DST fold series','personal',NULL,'confirmed',false,'2026-10-25'::date,NULL,'America/New_York','2026-10-25T01:30'::timestamp,'2026-10-25T05:30:00Z'::timestamptz,-240::smallint,NULL,NULL,NULL,'{\"frequency\":\"weekly\",\"interval\":1,\"weekdays\":[0],\"count\":2,\"dstGapPolicy\":\"shift_forward\",\"dstFoldPolicy\":\"later\"}'::jsonb) AS id",
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(foldSeries.rows[0].id);
    const firstFold = await db.query<{ id: string }>(
      `SELECT app_internal.register_calendar_event_with_recurrence($1,$2,'First fold','personal',NULL,'confirmed',
         false,'2026-11-01',NULL,'America/New_York','2026-11-01 01:30','2026-11-01 06:30Z',-300::smallint,
         NULL,NULL,NULL,'{"frequency":"weekly","interval":1,"count":2,"dstGapPolicy":"skip","dstFoldPolicy":"earlier"}'::jsonb) AS id`,
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(firstFold.rows[0].id);
    await db.query(
      "SELECT app_internal.set_calendar_event_occurrence_scope($1,$2,$3,'2026-11-08','this_occurrence','2026-11-01',false)",
      [hashes[0], randomUUID(), firstFold.rows[0].id],
    );
    const foldResponse = await context.request.get(
      "http://127.0.0.1:3103/api/calendar/events?from=2026-10-25&through=2026-11-01",
    );
    const foldBody = await foldResponse.json() as { events?: Array<{ id: string; start_local?: string; start_at?: string; start_offset_minutes?: number }> };
    expect(foldBody.events?.filter((event) => event.id === foldSeries.rows[0].id).map((event) => [event.start_local, event.start_at, event.start_offset_minutes])).toEqual([
      ["2026-10-25T01:30:00", "2026-10-25T05:30:00.000Z", -240],
      ["2026-11-01T01:30:00", "2026-11-01T06:30:00.000Z", -300],
    ]);
    expect(foldBody.events?.filter(event => event.id === firstFold.rows[0].id)).toMatchObject([
      { original_start_date: "2026-11-01", start_local: "2026-11-01T01:30:00", start_at: "2026-11-01T06:30:00.000Z", start_offset_minutes: -300 },
      { original_start_date: "2026-11-08", start_local: "2026-11-01T01:30:00", start_at: "2026-11-01T05:30:00.000Z", start_offset_minutes: -240 },
    ]);
    const wholeSeries = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event_with_recurrence($1,$2,'Whole series cancellation','personal',NULL,'confirmed',true,'2028-02-29'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{\"frequency\":\"weekly\",\"interval\":1,\"weekdays\":[4],\"count\":3}'::jsonb) AS id",
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(wholeSeries.rows[0].id);
    await page.goto(`/calendar/events/${wholeSeries.rows[0].id}?occurrence=2028-03-02`);
    await expect(page.getByRole("heading", { name: "Whole series cancellation" })).toBeVisible();
    await page.getByLabel("Hủy recurrence").check();
    await page.getByLabel("Phạm vi thay đổi").selectOption("entire_series");
    page.once("dialog", async dialog => {
      expect(dialog.message()).toContain("Hủy toàn bộ chuỗi");
      await dialog.accept();
    });
    const cancelEntireResponsePromise = page.waitForResponse((response) =>
      response.url().endsWith(`/api/calendar/events/${wholeSeries.rows[0].id}/occurrences`) &&
      response.request().method() === "POST" && response.status() === 200,
    );
    await page.getByRole("button", { name: "Lưu thay đổi occurrence" }).click();
    expect((await cancelEntireResponsePromise).status()).toBe(200);
    expect((await db.query(
      "SELECT 1 FROM couple_calendar.events WHERE id=$1 AND status='cancelled'",
      [wholeSeries.rows[0].id],
    )).rowCount).toBe(1);

    const protectedSeries = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event_with_recurrence($1,$2,'Revoked recurrence','personal',NULL,'confirmed',true,'2028-02-29'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{\"frequency\":\"weekly\",\"interval\":1,\"weekdays\":[4],\"count\":3}'::jsonb) AS id",
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(protectedSeries.rows[0].id);
    const recurrenceGrantId = randomUUID();
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",
      [recurrenceGrantId, protectedSeries.rows[0].id, owners[0], owners[1], coupleSpaceId],
    );
    const recurrenceScopePath = `http://127.0.0.1:3103/api/calendar/events/${protectedSeries.rows[0].id}/occurrences`;
    const partnerOccurrenceEdit = await secondContext.request.post(recurrenceScopePath, {
      headers: { origin: "http://127.0.0.1:3103" },
      data: { impact: await impactFor(secondContext, recurrenceScopePath, "2028-03-02", "this_occurrence"),
        commandId: randomUUID(), scope: "this_occurrence", originalDate: "2028-03-02", cancelled: true },
    });
    expect(partnerOccurrenceEdit.status()).toBe(200);
    const seriesCancel = { impact: await impactFor(secondContext, recurrenceScopePath, "2028-03-09", "entire_series"),
      commandId: randomUUID(), scope: "entire_series", originalDate: "2028-03-09", cancelled: true };
    const cancelAsEditor = () => secondContext.request.post(recurrenceScopePath, {
      headers: { origin: "http://127.0.0.1:3103" }, data: seriesCancel,
    });
    expect((await cancelAsEditor()).status()).toBe(200);
    expect((await cancelAsEditor()).status()).toBe(200);
    expect((await db.query(
      "SELECT source_revision::int AS revision FROM app_internal.outbox WHERE source_id=$1 AND event_type='calendar.event.occurrence_scope' ORDER BY source_revision",
      [protectedSeries.rows[0].id],
    )).rows).toEqual([{ revision: 2 }, { revision: 3 }]);
    expect((await db.query(
      "SELECT actor_id FROM couple_calendar.event_revisions WHERE event_id=$1 AND action='cancelled'",
      [protectedSeries.rows[0].id],
    )).rows).toEqual([{ actor_id: owners[1] }]);
    await db.query(
      "SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,1,true)",
      [hashes[0], randomUUID(), protectedSeries.rows[0].id, recurrenceGrantId],
    );
    expect((await cancelAsEditor()).status()).toBe(403);
    const revokedOccurrenceEdit = await secondContext.request.post(recurrenceScopePath, {
      headers: { origin: "http://127.0.0.1:3103" },
      data: { commandId: randomUUID(), scope: "this_occurrence", originalDate: "2028-03-09", cancelled: true },
    });
    expect(revokedOccurrenceEdit.status()).toBe(403);
  });
});

test("M05 lifecycle checks access at each role and serializes competing edits and unlinks", async ({
  browser, context, page,
}) => {
  await withCalendarActors(browser, context, async ({
    db, owners, hashes, secondContext, privateEventIds,
  }) => {
    const origin = "http://127.0.0.1:3103";
    const headers = { origin };
    const owner = page.request;
    const partner = secondContext.request;
    const guest = await secondContext.newPage();
    const event = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'Private outing','personal',NULL,'confirmed',true,'2028-04-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hashes[0], randomUUID()],
    );
    const id = event.rows[0].id;
    privateEventIds.push(id);
    const path = origin + "/api/calendar/events/" + id;
    const detail = origin + "/calendar/events/" + id;
    const edit = (expectedVersion: number, title: string, startDate: string) => ({
      headers,
      data: {
        commandId: randomUUID(), expectedVersion, title, category: "personal",
        timing: { kind: "all_day", startDate },
      },
    });
    const lifecycle = (expectedVersion: number) => ({
      headers,
      data: { commandId: randomUUID(), expectedVersion, scope: "event", confirmed: true },
    });
    const denyRead = async () => {
      for (const suffix of ["", "/history"]) {
        const response = await partner.get(path + suffix);
        expect(response.status()).toBe(403);
        expect(await response.json()).toEqual({ error: "denied" });
      }
      await guest.goto(detail);
      await expect(guest.getByText("Bạn không có quyền xem sự kiện này.")).toBeVisible();
      await expect(guest.getByText("Private outing")).toHaveCount(0);
    };
    const denyWrites = async (version: number) => {
      expect((await partner.patch(path, edit(version, "Denied", "2028-04-02"))).status()).toBe(403);
      for (const suffix of ["/cancel", "/trash"]) {
        expect((await partner.post(path + suffix, lifecycle(version))).status()).toBe(403);
      }
    };

    await denyRead();
    await denyWrites(1);
    const space = await pairAccounts(db, owners);
    await denyRead();
    await denyWrites(1);
    async function grant(resource: string, role: "viewer" | "editor") {
      const grantId = randomUUID();
      await db.query(
        "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,$6)",
        [grantId, resource, ...owners, space, role],
      );
      return grantId;
    }
    async function revoke(resource: string, grantId: string) {
      await db.query(
        `SELECT app_internal.revoke_resource_grant($1,$2,id,$4,version,true)
         FROM account_platform.resources WHERE id=$3`,
        [hashes[0], randomUUID(), resource, grantId],
      );
    }
    const viewer = await grant(id, "viewer");
    expect((await owner.post(path + "/participants", {
      headers, data: { participantId: owners[1], confirmed: true },
    })).status()).toBe(200);
    expect((await partner.patch(path + "/attendance", {
      headers, data: { response: "going" },
    })).status()).toBe(200);
    await guest.reload();
    await expect(guest.getByRole("heading", { name: "Private outing" })).toBeVisible();
    await expect(guest.getByRole("button", { name: "Chỉnh sửa sự kiện" })).toHaveCount(0);
    await denyWrites(1);
    await revoke(id, viewer);
    await denyRead();
    const editor = await grant(id, "editor");
    await guest.reload();
    await expect(guest.getByRole("button", { name: "Chỉnh sửa sự kiện" })).toBeVisible();
    await expect(guest.getByRole("button", { name: "Chuyển vào Thùng rác" })).toHaveCount(0);
    expect((await partner.post(path + "/trash", lifecycle(1))).status()).toBe(403);

    const rename = edit(1, "Shared outing", "2028-04-01");
    const move = edit(1, "Private outing", "2028-04-02");
    const independent = await Promise.all([owner.patch(path, rename), partner.patch(path, move)]);
    expect(independent.map(result => result.status())).toEqual([200, 200]);
    const replay = await partner.patch(path, move);
    expect(replay.status()).toBe(200);
    expect(await replay.json()).toEqual(await independent[1].json());
    const stored = async () => (await db.query(
      "SELECT title,start_date::text AS date,version::int FROM couple_calendar.events WHERE id=$1",
      [id],
    )).rows[0];
    expect(await stored()).toEqual({ title: "Shared outing", date: "2028-04-02", version: 3 });

    const dates = ["2028-04-03", "2028-04-04"];
    const clients = [owner, partner];
    const competing = await Promise.all(clients.map((client, index) =>
      client.patch(path, edit(3, "Shared outing", dates[index]))));
    expect(competing.map(result => result.status()).sort()).toEqual([200, 409]);
    const date = dates[competing.findIndex(result => result.ok())];
    expect(await stored()).toEqual({ title: "Shared outing", date, version: 4 });

    const source = randomUUID();
    await db.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M04','activity',$2)",
      [source, owners[0]],
    );
    const created = await owner.post(path + "/sources", {
      headers, data: {
        commandId: randomUUID(), sourceResourceId: source, purpose: "calendar",
        scope: "event", eventVersion: 4, sourceVersion: 1,
      },
    });
    expect(created.status()).toBe(201);
    const { link: { linkId } } = await created.json();
    const linkPath = path + "/sources/" + linkId;
    const unlink = () => ({ headers, data: { commandId: randomUUID(), expectedVersion: 1 } });
    expect((await partner.delete(linkPath, unlink())).status()).toBe(403);
    await grant(source, "editor");
    const commands = [unlink(), unlink()];
    const results = await Promise.all(clients.map((client, i) => client.delete(linkPath, commands[i])));
    expect(results.map(result => result.status()).sort()).toEqual([200, 409]);
    const winner = results.findIndex(result => result.ok());
    expect((await clients[winner].delete(linkPath, commands[winner])).status()).toBe(200);
    expect((await db.query(
      `SELECT count(*)::int AS total FROM app_internal.outbox
       WHERE source_id=$1 AND event_type='calendar.source.unlinked'`,
      [linkId],
    )).rows[0].total).toBe(1);
    expect((await db.query(
      "SELECT id FROM account_platform.resources WHERE id=$1 AND version=1 AND deleted_at IS NULL",
      [source],
    )).rowCount).toBe(1);

    const stale = edit(4, "Stale draft", date);
    const trash = await owner.post(path + "/trash", lifecycle(4));
    expect(trash.status()).toBe(200);
    const { itemId } = await trash.json();
    await denyRead();
    const restore = { headers, data: { commandId: randomUUID(), itemId } };
    // M10 reports unavailable and unowned Trash items identically (0073).
    for (const target of [itemId, randomUUID()]) {
      const denied = await partner.post(origin + "/api/trash/restore", {
        headers, data: { commandId: randomUUID(), itemId: target },
      });
      expect(denied.status()).toBe(409);
      expect(await denied.json()).toEqual({ error: "conflict" });
    }
    expect((await stored()).version).toBe(5);
    expect((await owner.post(origin + "/api/trash/restore", restore)).status()).toBe(200);
    expect((await owner.post(origin + "/api/trash/restore", restore)).status()).toBe(200);
    expect((await partner.patch(path, stale)).status()).toBe(409);
    expect(await stored()).toEqual({ title: "Shared outing", date, version: 6 });
    await guest.reload();
    await expect(guest.getByRole("heading", { name: "Shared outing" })).toBeVisible();
    await revoke(id, editor);
    expect((await partner.patch(path, move)).status()).toBe(403);
    await denyWrites(6);
    await denyRead();
    await expect(guest.getByText("Shared outing")).toHaveCount(0);
    expect(await stored()).toEqual({ title: "Shared outing", date, version: 6 });
  });
});

test("M05 rule segments keep history and exceptions across future and whole-series changes", async ({
  browser, context, page,
}) => {
  await withCalendarActors(browser, context, async ({ db, hashes, privateEventIds, secondContext }) => {
    const { rows: [{ id }] } = await db.query<{ id: string }>(
      `SELECT app_internal.register_calendar_event_with_recurrence(
        $1,$2,'Routine','personal',NULL,'confirmed',true,'2033-05-01',NULL,
        NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{"frequency":"daily","interval":1,"count":10}') AS id`,
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(id);
    const origin = "http://127.0.0.1:3103";
    const url = origin + "/api/calendar/events/" + id;
    const path = url + "/occurrences";
    const headers = { origin };
    const day = (n: number) => "2033-05-" + String(n).padStart(2, "0");
    for (const n of [5, 7]) {
      await db.query("SELECT app_internal.set_calendar_event_occurrence_scope($1,$2,$3,$4,'this_occurrence',$5,$6)",
        [hashes[0], randomUUID(), id, day(n), n === 5 ? day(12) : null, n === 7]);
    }
    for (const n of [2, 4, 5, 9]) {
      expect((await context.request.post(url + "/reminders?date=" + day(n), {
        headers, data: { commandId: randomUUID(), enabled: true, offsets: [10] },
      })).status()).toBe(200);
    }
    const verify = async (expected: number[], enabled: number[]) => {
      const list = await context.request.get(origin + "/api/calendar/events?from=" + day(1) + "&through=" + day(15));
      const events = (await list.json()).events as Array<{ id: string; original_start_date: string; start_date: string }>;
      const rows = events.filter(item => item.id === id).sort((a,b) => a.original_start_date.localeCompare(b.original_start_date));
      expect(rows.map(r => [r.original_start_date, r.start_date])).toEqual(expected.map(n => [day(n), day(n === 5 ? 12 : n)]));
      const configs = await db.query(
        "SELECT occurrence_date::text AS day FROM couple_calendar.event_reminder_configs WHERE event_id=$1 AND enabled ORDER BY occurrence_date", [id]);
      expect(configs.rows.map(row => row.day)).toEqual(enabled.map(day));
    };
    const edit = async (n: number, interval: number, count: number, scope: string) => {
      await page.goto("/calendar/events/" + id + "?occurrence=" + day(n));
      await page.getByLabel("Đổi quy tắc lặp").check();
      await page.getByLabel("Phạm vi thay đổi").selectOption(scope);
      await page.getByLabel("Đơn vị lặp").selectOption("daily");
      await page.getByLabel("Lặp sau mỗi").fill(String(interval));
      await page.getByLabel("Số lần tính từ mốc").fill(String(count));
      await expect(page.getByText(/Ngày theo quy tắc trước/)).toContainText(day(scope === "entire_series" ? 1 : n));
      await expect(page.getByRole("group", { name: "Ảnh hưởng của thay đổi" })).toContainText("1 lần đã dời · 1 lần đã hủy");
      page.once("dialog", dialog => dialog.accept());
      const response = page.waitForResponse(res => res.url() === path && res.request().method() === "POST");
      await page.getByRole("button", { name: "Lưu thay đổi occurrence" }).click();
      const result = await response;
      expect(result.status()).toBe(200);
      if (scope === "entire_series" && n !== 1) {
        await expect(page).toHaveURL(origin + "/calendar/events/" + id);
        await expect(page.getByText(/Để sửa hoặc hủy lịch lặp/)).toBeVisible();
      } else {
        await expect(page.getByLabel("Đổi quy tắc lặp")).not.toBeChecked();
      }
      return result.request().postDataJSON();
    };
    const first = await edit(3, 2, 5, "this_and_following");
    await verify([1, 2, 3, 5, 9, 11], [2, 5, 9]);
    expect((await secondContext.request.post(path, { headers, data: first })).status()).toBe(403);
    const entire = await edit(9, 3, 4, "entire_series");
    await verify([1, 4, 10], []);
    expect((await context.request.post(path, { headers, data: entire })).status()).toBe(200);
    expect((await context.request.post(path, { headers, data: { ...entire, commandId: randomUUID() } })).status()).toBe(409);
    expect((await context.request.get(url + "?occurrence=" + day(5))).status()).toBe(403);
    await edit(1, 1, 10, "entire_series");
    await verify([1, 2, 3, 4, 5, 6, 8, 9, 10], []);
    expect((await context.request.post(path, { headers, data: {
      commandId: randomUUID(), scope: "this_occurrence", originalDate: day(1), cancelled: true,
      impact: await impactFor(context, path, day(1), "this_occurrence"),
    } })).status()).toBe(200);
    expect((await context.request.post(path, { headers, data: {
      commandId: randomUUID(), scope: "entire_series", originalDate: day(3),
      impact: await impactFor(context, path, day(3), "entire_series"),
      changes: { pattern: { frequency: "daily", interval: 1, count: 1 } },
    } })).status()).toBe(400);
    await page.goto("/calendar/events/" + id + "?occurrence=" + day(3));
    await page.getByLabel("Đổi quy tắc lặp").check();
    await page.getByLabel("Phạm vi thay đổi").selectOption("entire_series");
    await page.getByLabel("Đơn vị lặp").selectOption("daily");
    await page.getByLabel("Số lần tính từ mốc").fill("3");
    page.once("dialog", dialog => dialog.accept());
    await page.getByRole("button", { name: "Lưu thay đổi occurrence" }).click();
    await expect(page).toHaveURL(origin + "/calendar/events/" + id);
    await expect(page.getByText(/Để sửa hoặc hủy lịch lặp/)).toBeVisible();
    await verify([2, 3], []);
  });
});

test("M05 whole series clock warning includes the selected moved day beyond the first twelve", async ({
  browser, context,
}) => {
  await withCalendarActors(browser, context, async ({ db, hashes, privateEventIds }) => {
    const origin = "http://127.0.0.1:3103";
    const { rows: [{ id }] } = await db.query<{ id: string }>(
      `SELECT app_internal.register_calendar_event_with_recurrence(
        $1,$2,'Lunch','personal',NULL,'confirmed',false,'2032-06-01',NULL,'UTC',
        '2032-06-01T10:00','2032-06-01T10:00Z',0::smallint,'2032-06-01T11:00','2032-06-01T11:00Z',0::smallint,
        '{"frequency":"daily","interval":1,"count":22,"dstGapPolicy":"skip","dstFoldPolicy":"later"}') AS id`,
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(id);
    await db.query(
      "SELECT app_internal.set_calendar_event_occurrence_scope($1,$2,$3,'2032-06-20','this_occurrence','2032-06-26',false)",
      [hashes[0], randomUUID(), id],
    );
    const collision = await db.query(
      `SELECT app_internal.register_calendar_event($1,$2,'Late appointment','personal',NULL,'confirmed',false,
        '2032-06-26',NULL,'UTC','2032-06-26T15:30','2032-06-26T15:30Z',0::smallint,
        '2032-06-26T16:30','2032-06-26T16:30Z',0::smallint) AS id`, [hashes[0], randomUUID()],
    );
    privateEventIds.push(collision.rows[0].id);
    const check = await context.request.post(origin + "/api/calendar/conflicts", {
      headers: { origin }, data: { move: { eventId: id, originalDate: "2032-06-20", startDate: "2032-06-26",
        timing: { start: "15:00", end: "16:00" }, scope: "entire_series" } },
    });
    expect(check.status()).toBe(200);
    expect((await check.json()).visible).toMatchObject([{ title: "Late appointment" }]);
    const morning = await db.query(
      `SELECT app_internal.register_calendar_event($1,$2,'Morning appointment','personal',NULL,'confirmed',false,
        '2032-06-26',NULL,'UTC','2032-06-26T10:30','2032-06-26T10:30Z',0::smallint,
        '2032-06-26T11:30','2032-06-26T11:30Z',0::smallint) AS id`, [hashes[0], randomUUID()],
    );
    privateEventIds.push(morning.rows[0].id);
    const patternCheck = await context.request.post(origin + "/api/calendar/conflicts", {
      headers: { origin }, data: { move: { eventId: id, originalDate: "2032-06-20", startDate: "2032-06-26",
        pattern: { frequency: "daily", interval: 1, count: 25 }, scope: "entire_series" } },
    });
    expect(patternCheck.status()).toBe(200);
    expect((await patternCheck.json()).visible).toMatchObject([{ title: "Morning appointment" }]);
  });
});

test("M05 scoped clock edits preserve earlier days, shift DST and reschedule each pending reminder", async ({
  browser, context, page,
}) => {
  await withCalendarActors(browser, context, async ({ db, hashes, privateEventIds }) => {
    const { rows: [{ id }] } = await db.query<{ id: string }>(
      `SELECT app_internal.register_calendar_event_with_recurrence(
        $1,$2,'Sunday walk','personal',NULL,'confirmed',false,'2032-03-07',NULL,'America/New_York',
        '2032-03-07T10:00','2032-03-07T15:00Z',-300::smallint,'2032-03-07T11:00','2032-03-07T16:00Z',-300::smallint,
        '{"frequency":"weekly","interval":1,"weekdays":[0],"count":4,"dstGapPolicy":"shift_forward","dstFoldPolicy":"later"}') AS id`,
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(id);
    const origin = "http://127.0.0.1:3103";
    const url = origin + "/api/calendar/events/" + id;
    const headers = { origin };
    const day = "2032-03-14";
    const following = "2032-03-21";
    const last = "2032-03-28";
    const days = ["2032-03-07", day, following, last];
    for (const date of days) {
      const response = await context.request.post(url + "/reminders?date=" + date, {
        headers, data: { commandId: randomUUID(), enabled: true, offsets: [15] },
      });
      expect(response.status()).toBe(200);
    }
    const times = async () => {
      const response = await context.request.get(origin + "/api/calendar/events?from=2032-03-01&through=2032-04-01");
      const events = (await response.json()).events as Array<{ id: string; start_local: string; start_at: string }>;
      const values = events.filter(event => event.id === id);
      const configs = await db.query(
        "SELECT starts_at,enabled,state FROM couple_calendar.event_reminder_configs WHERE event_id=$1 ORDER BY occurrence_date", [id],
      );
      expect(configs.rows).toEqual(values.map(event => ({
        starts_at: new Date(event.start_at), enabled: true, state: "scheduled",
      })));
      return values.map(event => event.start_local.slice(11, 16));
    };
    const save = async (date: string, scope: string, start: string, end: string) => {
      await page.goto("/calendar/events/" + id + "?occurrence=" + date);
      await page.getByLabel("Đổi giờ lặp").check();
      await page.getByLabel("Giờ bắt đầu mới").fill(start);
      await page.getByLabel("Giờ kết thúc mới").fill(end);
      await page.getByLabel("Phạm vi thay đổi").selectOption(scope);
      page.once("dialog", dialog => dialog.accept());
      const result = page.waitForResponse(response => response.url().endsWith("/occurrences") && response.request().method() === "POST");
      await page.getByRole("button", { name: "Lưu thay đổi occurrence" }).click();
      const response = await result;
      expect(response.status()).toBe(200);
      await expect(page.getByLabel("Đổi giờ lặp")).not.toBeChecked();
      return response.request().postDataJSON();
    };
    const first = await save(day, "this_occurrence", "02:30", "03:30");
    expect(await times()).toEqual(["10:00", "03:30", "10:00", "10:00"]);
    const reminder = await context.request.get(url + "/reminders?date=" + day);
    expect((await reminder.json()).reminders[0].due_at).toBe("2032-03-14T07:15:00.000Z");
    await save(following, "this_and_following", "15:00", "16:00");
    expect(await times()).toEqual(["10:00", "03:30", "15:00", "15:00"]);
    const path = url + "/occurrences";
    expect((await context.request.post(path, { headers, data: {
      impact: await impactFor(context, path, last, "this_occurrence"), commandId: randomUUID(),
      originalDate: last, scope: "this_occurrence", cancelled: false, overrideStartDate: "2032-03-29",
    } })).status()).toBe(200);
    expect(await times()).toEqual(["10:00", "03:30", "15:00", "15:00"]);
    await save(day, "entire_series", "16:00", "17:00");
    expect((await context.request.post(path, { headers, data: first })).status()).toBe(200);
    expect(await times()).toEqual(["16:00", "16:00", "16:00", "16:00"]);
    const moved = (await (await context.request.get(url + "?occurrence=" + last)).json()).event;
    expect(moved).toMatchObject({ start_date: "2032-03-29", original_start_date: last });
    expect((await context.request.post(path, { headers, data: {
      ...first, commandId: randomUUID(), impact: await impactFor(context, path, day, "this_occurrence"),
      changes: { timing: { start: "16:30", end: "15:30" } },
    } })).status()).toBe(400);
    expect(await times()).toEqual(["16:00", "16:00", "16:00", "16:00"]);
  });
});

test("M05 occurrence preview respects source and reminder privacy and rejects stale drafts", async ({
  browser, context, page,
}) => {
  await withCalendarActors(browser, context, async ({
    db, owners, hashes, secondContext, privateEventIds,
  }) => {
    const space = await pairAccounts(db, owners);
    const series = await db.query<{ id: string }>(
      `SELECT app_internal.register_calendar_event_with_recurrence(
        $1,$2,'Walk','personal',NULL,'confirmed',true,'2032-05-01'::date,NULL,
        NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{"frequency":"daily","interval":1,"count":6}'::jsonb) AS id`,
      [hashes[0], randomUUID()],
    );
    const id = series.rows[0].id;
    privateEventIds.push(id);
    const source = randomUUID();
    await db.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M03','date_plan',$2)",
      [source, owners[0]],
    );
    await db.query(
      "SELECT app_internal.link_calendar_source($1,$2,$3,$4,'calendar','occurrence','2032-05-05',1,1)",
      [hashes[0], randomUUID(), id, source],
    );
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",
      [randomUUID(), id, ...owners, space],
    );
    const change = (day: string, moved: string | null) => db.query(
      "SELECT app_internal.set_calendar_event_occurrence_scope($1,$2,$3,$4,'this_occurrence',$5,$6)",
      [hashes[0], randomUUID(), id, day, moved, moved === null],
    );
    await change("2032-05-01", null);
    await change("2032-05-04", "2032-04-30");
    await db.query(
      `SELECT app_internal.configure_calendar_reminders($1,$2,$3,'2032-05-05',1,
         (SELECT version FROM couple_calendar.event_series WHERE event_id=$3),NULL,NULL,ARRAY[60],true)`,
      [hashes[0], randomUUID(), id],
    );
    const target = "/calendar/events/" + id + "?occurrence=2032-05-02";
    await page.goto(target);
    const impact = page.getByRole("group", { name: "Ảnh hưởng của thay đổi" });
    await expect(impact).toContainText("0 lần đã dời · 0 lần đã hủy");
    await expect(impact).toContainText("0 kế hoạch hẹn");
    await page.getByLabel("Chỉnh sửa tiêu đề và mô tả").check();
    const scope = page.getByLabel("Phạm vi thay đổi");
    await scope.selectOption("this_and_following");
    await expect(impact).toContainText("1 lần đã dời · 0 lần đã hủy");
    await expect(impact).toContainText("1 kế hoạch hẹn");
    await expect(impact).toContainText("1 lời nhắc đang chờ");
    await scope.selectOption("entire_series");
    await expect(impact).toContainText("1 lần đã dời · 1 lần đã hủy");
    const other = await secondContext.newPage();
    await other.goto(target);
    await other.getByLabel("Chỉnh sửa tiêu đề và mô tả").check();
    await other.getByLabel("Phạm vi thay đổi").selectOption("entire_series");
    const restricted = other.getByRole("group", { name: "Ảnh hưởng của thay đổi" });
    await expect(restricted).toContainText("0 kế hoạch hẹn");
    await expect(restricted).toContainText("0 lời nhắc đang chờ");

    await page.getByLabel("Tiêu đề", { exact: true }).fill("Old draft");
    await change("2032-05-06", null);
    page.once("dialog", dialog => dialog.accept());
    const rejected = page.waitForResponse(response =>
      response.request().method() === "POST" && response.url().endsWith("/occurrences"));
    await page.getByRole("button", { name: "Lưu thay đổi occurrence" }).click();
    expect((await rejected).status()).toBe(409);
    await expect(page.getByRole("alert").filter({ hasText: "Lịch hoặc dữ liệu liên quan đã thay đổi" })).toBeVisible();
    await expect(page.getByLabel("Tiêu đề", { exact: true })).toHaveValue("Old draft");
    await page.getByRole("button", { name: "Tải lại lịch" }).click();
    await expect(page.getByRole("heading", { name: "Walk", exact: true })).toBeVisible();
    await page.getByLabel("Chỉnh sửa tiêu đề và mô tả").check();
    await scope.selectOption("entire_series");
    await expect(impact).toContainText("1 lần đã dời · 2 lần đã hủy");
    const url = "http://127.0.0.1:3103/api/calendar/events/" + id + "/occurrences";
    const send = (data: object) => context.request.post(url, { headers: { origin: "http://127.0.0.1:3103" }, data });
    const day = "2032-05-05";
    const edit = { commandId: randomUUID(), originalDate: day, scope: "this_occurrence", changes: { title: "Walk later" } };
    expect((await send(edit)).status()).toBe(409);
    const saved = { ...edit, impact: await impactFor(context, url, day, edit.scope) };
    expect((await send({ ...saved, changes: { status: "completed" } })).status()).toBe(400);
    expect((await send(saved)).status()).toBe(200);
    await page.getByLabel("Tiêu đề", { exact: true }).fill("Local draft");
    await page.getByRole("button", { name: "Nhắc tôi", exact: true }).click();
    await page.getByRole("button", { name: "Đúng giờ", exact: true }).click();
    await page.getByRole("button", { name: "Lưu lời nhắc" }).click();
    await expect(page.getByRole("button", { name: "Tải lại lịch", exact: true })).toBeVisible();
    await expect(page.getByLabel("Tiêu đề", { exact: true })).toHaveValue("Local draft");
    await expect(page.getByRole("button", { name: "Lưu thay đổi occurrence" })).toBeDisabled();
    const cut = "this_and_following";
    expect((await send({ commandId: randomUUID(), scope: cut, originalDate: day, cancelled: true,
      impact: await impactFor(context, url, day, cut) })).status()).toBe(200);
    expect((await send(saved)).status()).toBe(200);
    expect((await send({ ...saved, commandId: randomUUID() })).status()).toBe(400);
  });
});

test("M05 timed edits, DST fold, trash, restore and editor cancellation", async ({ browser, context, page }) => {
  await withCalendarActors(browser, context, async ({ db, owners, hashes, secondContext, privateEventIds }) => {
    const coupleSpaceId = await pairAccounts(db, owners);
    const timed = await createDinner(db, hashes, privateEventIds);
    await page.goto(`/calendar/events/${timed.rows[0].id}`);
    await expect(page.getByRole("heading", { name: "Dinner together" })).toBeVisible();
    const ownerDetail = await page.request.get(`/api/calendar/events/${timed.rows[0].id}`);
    expect(ownerDetail.status()).toBe(200);
    expect((await ownerDetail.json()).event).toMatchObject({ is_owner: true, can_manage: true });
    await page.getByRole("button", { name: "Chỉnh sửa sự kiện" }).click();
    await page.getByLabel("Giờ bắt đầu mới").fill("19:00");
    await page.getByRole("button", { name: "Lưu thay đổi" }).click();
    await expect(page.getByText("Đã cập nhật sự kiện.")).toBeVisible();
    await expect(page.getByText(/19:00/)).toBeVisible();
    expect((await db.query<{ version: number }>("SELECT version::int AS version FROM couple_calendar.events WHERE id=$1", [timed.rows[0].id])).rows[0].version).toBe(2);

    const foldEvent = await db.query<{ id: string }>(
      `SELECT app_internal.register_calendar_event(
        $1,$2,'DST fold event','appointment',NULL,'confirmed',false,
        '2026-11-01'::date,NULL,'America/New_York',
        '2026-11-01 01:30'::timestamp,'2026-11-01 05:30Z'::timestamptz,-240::smallint,
        '2026-11-01 02:30'::timestamp,'2026-11-01 07:30Z'::timestamptz,-300::smallint
      ) AS id`,
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(foldEvent.rows[0].id);
    await page.goto(`/calendar/events/${foldEvent.rows[0].id}`);
    await page.getByRole("button", { name: "Chỉnh sửa sự kiện" }).click();
    await expect(page.getByLabel("Lần xuất hiện của giờ bắt đầu")).toHaveValue("-240");
    await expect(page.getByLabel("Lần xuất hiện của giờ bắt đầu").locator("option")).toHaveCount(3);
    await page.getByLabel("Tiêu đề").fill("DST fold event edited");
    await page.getByRole("button", { name: "Lưu thay đổi" }).click();
    await expect(page.getByText("Đã cập nhật sự kiện.")).toBeVisible();
    expect((await db.query<{ version: number }>("SELECT version::int AS version FROM couple_calendar.events WHERE id=$1", [foldEvent.rows[0].id])).rows[0].version).toBe(2);
    await page.goto(`/calendar/events/${timed.rows[0].id}`);

    const trashEvent = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'Trash and restore this event','appointment',NULL,'confirmed',true,'2028-05-20'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hashes[1], randomUUID()],
    );
    privateEventIds.push(trashEvent.rows[0].id);
    const trashPage = await secondContext.newPage();
    await trashPage.goto(`/calendar/events/${trashEvent.rows[0].id}`);
    trashPage.once("dialog", (dialog) => dialog.accept());
    await trashPage.getByRole("button", { name: "Chuyển vào Thùng rác" }).click();
    await expect(trashPage).toHaveURL(/\/account\/trash$/);
    const trashedEvent = trashPage.getByRole("listitem").filter({ hasText: "Trash and restore this event" });
    await expect(trashedEvent).toBeVisible();
    await trashedEvent.getByRole("button", { name: "Khôi phục" }).click();
    await expect(trashPage.getByText("Đã khôi phục nội dung.")).toBeVisible();
    await trashPage.close();
    expect((await db.query<{ deleted_at: Date | null; version: number }>(
      "SELECT r.deleted_at,e.version::int AS version FROM account_platform.resources r JOIN couple_calendar.events e ON e.id=r.id WHERE e.id=$1",
      [trashEvent.rows[0].id],
    )).rows[0]).toMatchObject({ deleted_at: null, version: 3 });
    await expect(page.getByText("Trash and restore this event")).toHaveCount(0);
    await page.goto(`/calendar/events/${timed.rows[0].id}`);

    const editorEvent = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'Editor cancellation','appointment',NULL,'confirmed',true,'2028-02-29'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hashes[0], randomUUID()],
    );
    privateEventIds.push(editorEvent.rows[0].id);
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",
      [randomUUID(), editorEvent.rows[0].id, owners[0], owners[1], coupleSpaceId],
    );
    const editorPage = await secondContext.newPage();
    await editorPage.goto(`/calendar/events/${editorEvent.rows[0].id}`);
    await expect(editorPage.getByRole("heading", { name: "Editor cancellation" })).toBeVisible();
    const editorDetail = await editorPage.request.get(`/api/calendar/events/${editorEvent.rows[0].id}`);
    expect(editorDetail.status()).toBe(200);
    expect((await editorDetail.json()).event).toMatchObject({ is_owner: false, can_manage: true });
    await expect(editorPage.getByRole("button", { name: "Hủy sự kiện" })).toBeVisible();
    editorPage.once("dialog", (dialog) => dialog.accept());
    await editorPage.getByRole("button", { name: "Hủy sự kiện" }).click();
    await expect(editorPage.getByText("Đã hủy sự kiện.").first()).toBeVisible();
    expect((await db.query<{ status: string }>("SELECT status FROM couple_calendar.events WHERE id=$1", [editorEvent.rows[0].id])).rows[0].status).toBe("cancelled");
    await editorPage.close();

    const hiddenHistory = await secondContext.request.get(`http://127.0.0.1:3103/api/calendar/events/${timed.rows[0].id}/history`);
    expect(hiddenHistory.status()).toBe(403);
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",
      [randomUUID(), timed.rows[0].id, owners[0], owners[1], coupleSpaceId],
    );
    const cancelPage = await secondContext.newPage();
    await cancelPage.goto(`/calendar/events/${timed.rows[0].id}`);
    cancelPage.once("dialog", (dialog) => dialog.accept());
    await cancelPage.getByRole("button", { name: "Hủy sự kiện" }).click();
    await expect(cancelPage.getByText("Đã hủy sự kiện.").first()).toBeVisible();
    await expect(cancelPage.getByRole("heading", { name: "Lịch sử sự kiện" })).toBeVisible();
    const historyItem = cancelPage.getByRole("listitem").filter({ hasText: "Hủy sự kiện" });
    await expect(historyItem).toContainText("Bạn");
    await cancelPage.reload();
    await expect(cancelPage.getByRole("heading", { name: "Lịch sử sự kiện" })).toBeVisible();
    await expect(cancelPage.getByRole("listitem").filter({ hasText: "Hủy sự kiện" })).toContainText("Bạn");
    const historyResponse = await cancelPage.request.get(`/api/calendar/events/${timed.rows[0].id}/history`);
    expect(historyResponse.status()).toBe(200);
    expect((await historyResponse.json()).revisions.map((revision: { action: string }) => revision.action)).toEqual(["cancelled", "updated", "created"]);
    await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,1,true)",
      [hashes[0], randomUUID(), timed.rows[0].id,
        (await db.query<{ id: string }>("SELECT id FROM account_platform.resource_grants WHERE resource_id=$1 AND grantee_id=$2 AND role='editor' AND revoked_at IS NULL", [timed.rows[0].id, owners[1]])).rows[0].id]);
    expect((await cancelPage.request.get(`/api/calendar/events/${timed.rows[0].id}/history`)).status()).toBe(403);
    await cancelPage.close();
    const cancelled = await db.query<{ status: string; version: number }>("SELECT status,version::int AS version FROM couple_calendar.events WHERE id=$1", [timed.rows[0].id]);
    expect(cancelled.rows[0]).toMatchObject({ status: "cancelled", version: 3 });
  });
});
