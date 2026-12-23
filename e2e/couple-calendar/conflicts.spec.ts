import { expect, test as base, type BrowserContext } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

const test = base.extend<{
  actors: {
    db: Pool;
    accounts: string[];
    hashes: string[];
    partner: BrowserContext;
    origin: string;
    pair: () => Promise<{ space: string; grant: string }>;
  };
}>({
  actors: async ({ browser, page, context }, runScenario) => {
    const db = new Pool({
      host: "127.0.0.1", port: 55432,
      database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
      user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1,
    });
    const accounts = [randomUUID(), randomUUID()];
    const sessions = [randomUUID(), randomUUID()];
    const tokens = accounts.map(() => randomBytes(32).toString("base64url"));
    const hashes = tokens.map((token) => createHash("sha256").update(token).digest("hex"));
    const partner = await browser.newContext({
      viewport: page.viewportSize()!,
      deviceScaleFactor: await page.evaluate(() => devicePixelRatio),
      hasTouch: await page.evaluate(() => navigator.maxTouchPoints > 0),
      isMobile: await page.evaluate(() => navigator.maxTouchPoints > 0),
    });
    const origin = "http://127.0.0.1:3103";
    try {
      await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", accounts);
      for (let index = 0; index < 2; index++) {
        await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [sessions[index], accounts[index], hashes[index]]);
        await [context, partner][index].addCookies([{
          name: "ourspace_session", value: `${sessions[index]}:${tokens[index]}`, url: origin,
          httpOnly: true, sameSite: "Lax",
        }]);
      }
      async function pair() {
        const invitation = randomUUID(), space = randomUUID(), grant = randomUUID();
        await db.query("BEGIN");
        await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, accounts[0], randomBytes(32).toString("hex")]);
        await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, accounts[1]]);
        await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
        await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
        await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, ...accounts]);
        await db.query("INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Synthetic owner'),($2,'Synthetic partner')", accounts);
        await db.query("COMMIT");
        return { space, grant };
      }
      await runScenario({ db, accounts, hashes, partner, origin, pair });
    } finally {
      await db.query("ROLLBACK");
      await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [sessions]);
      await partner.close();
      await db.end();
    }
  },
});

test("M05 private Busy/Free, overlap, DST and save anyway", async ({ page, context, actors }) => {
    const { db, accounts, hashes, partner, origin, pair } = actors;
    const {rows:[{id:eventId}]} = await db.query(
      `SELECT app_internal.register_calendar_event_with_recurrence($1,$2,'Private night','personal','Hidden location',
      'confirmed',false,'2028-03-04',NULL,'America/New_York','2028-03-04 23:30','2028-03-05 04:30Z',
      -300::smallint,'2028-03-05 03:30','2028-03-05 08:30Z',-300::smallint,
      '{"frequency":"weekly","interval":1,"count":4}'::jsonb) AS id`,[hashes[0],randomUUID()]);
    const path = `/api/calendar/events/${eventId}`;
    expect((await partner.request.get(`${origin}${path}`)).status()).toBe(403);
    const { space, grant } = await pair();

    const headers = {origin};
    const range = {start:"2028-03-12T07:00:00.000Z",end:"2028-03-12T08:00:00.000Z"};
    const overlap = {start:range.start,end:"2028-03-12T07:30:00.000Z"};
    const busy = `${origin}${path}/busy?date=2028-03-11`;
    async function check(client: typeof context, data=range) {
      const response=await client.request.post(origin+"/api/calendar/conflicts",{headers,data});
      expect(response.status()).toBe(200);
      return response.json();
    }
    expect(await check(partner)).toEqual({visible:[],busy:[]});
    expect(await check(context)).toEqual({visible:[{title:"Private night",...overlap}],busy:[]});
    expect((await partner.request.post(busy,{headers,data:{enabled:true,commandId:randomUUID()}})).status()).toBe(403);
    await page.goto(`/calendar/events/${eventId}?occurrence=2028-03-11`);
    const share = page.getByRole("button",{name:"Chia sẻ khoảng bận",exact:true});
    await expect(share).toHaveAttribute("aria-pressed","false");
    await share.click();
    await expect(page.getByText("Đã chia sẻ khoảng bận.")).toBeVisible();
    expect(await check(partner)).toEqual({visible:[],busy:[overlap]});
    expect(await check(partner,{start:overlap.end,end:range.end})).toEqual({visible:[],busy:[]});
    expect((await partner.request.get(origin+path)).status()).toBe(403);

    const other=await partner.newPage();
    await other.goto("/calendar");
    await other.getByRole("button",{name:"Tạo sự kiện ngày này"}).click();
    await other.getByRole("radio",{name:"Sự kiện có giờ"}).check();
    await other.getByLabel(/Tiêu đề/).fill("Another event");
    await other.getByLabel("Múi giờ IANA").fill("UTC");
    await other.getByLabel("Bắt đầu").fill("2028-03-12T07:00");
    await other.getByLabel("Kết thúc",{exact:true}).fill("2028-03-12T08:00");
    await other.getByRole("button",{name:"Lưu sự kiện riêng tư"}).click();
    await expect(other.locator("form").getByRole("alert")).toContainText("Khoảng thời gian bận");
    await expect(other.locator("form").getByRole("alert")).not.toContainText("Private night");
    expect(await other.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
    const saved=other.waitForResponse(r=>r.url().endsWith("/api/calendar/events")&&r.request().method()==="POST");
    await other.getByRole("button",{name:"Vẫn lưu sự kiện"}).click();
    expect((await saved).status()).toBe(201);
    await page.getByRole("button",{name:"Ngừng chia sẻ khoảng bận"}).click();
    await expect(share).toBeVisible();
    expect(await check(partner)).toEqual({visible:[{title:"Another event",...range}],busy:[]});
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [grant,eventId,...accounts,space]);
    expect((await check(partner)).visible).toContainEqual({title:"Private night",...overlap});
    await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,1,true)",[hashes[0],randomUUID(),eventId,grant]);
    expect(await check(partner)).toEqual({visible:[{title:"Another event",...range}],busy:[]});
    await share.click();
    await expect(page.getByRole("button",{name:"Ngừng chia sẻ khoảng bận"})).toBeVisible();
    await db.query("UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id=$1",[space]);
    expect((await check(partner)).busy).toEqual([]);
    const previousId = (await (await saved).json()).event.id;
    const denied = await partner.request.post(origin + "/api/calendar/conflicts", {
      headers, data: { move: { eventId, originalDate: "2028-03-11", startDate: "2028-03-12" } },
    });
    expect(denied.status()).toBe(403);
    const oversized = await partner.request.post(origin + "/api/calendar/conflicts", {
      headers, data: { intervals: Array(13).fill(range) },
    });
    expect(oversized.status()).toBe(400);
    const consecutive = async (end: string) => {
      const response = await partner.request.post(origin + "/api/calendar/conflicts", {
        headers, data: { intervals: [
          { start: "2028-03-04T20:00:00.000Z", end },
          { start: "2028-03-05T20:00:00.000Z", end: "2028-03-06T22:00:00.000Z" },
        ] },
      });
      expect(response.status()).toBe(200);
      return response.json();
    };
    expect(await consecutive("2028-03-05T20:00:00.000Z")).toEqual({ visible: [], busy: [] });
    expect(await consecutive("2028-03-05T22:00:00.000Z")).toEqual({
      visible: [{
        title: "Hai lần lặp của sự kiện này trùng nhau",
        start: "2028-03-05T20:00:00.000Z", end: "2028-03-05T22:00:00.000Z",
      }],
      busy: [],
    });

    // The first date is free. Only the second occurrence overlaps a readable Event.
    await other.goto("/calendar");
    await other.getByRole("button", { name: "Tạo sự kiện ngày này" }).click();
    await other.getByRole("radio", { name: "Sự kiện có giờ" }).check();
    await other.getByLabel(/Tiêu đề/).fill("Sunday walk");
    await other.getByLabel("Múi giờ IANA").fill("UTC");
    await other.getByLabel("Bắt đầu").fill("2028-03-05T07:00");
    await other.getByLabel("Kết thúc", { exact: true }).fill("2028-03-05T08:00");
    await other.getByLabel("Chu kỳ").selectOption("weekly");
    await other.getByLabel(/Số lần/).fill("2");
    await expect(other.getByLabel("Xem trước lịch lặp")).toContainText("2028-03-12");
    await other.getByRole("button", { name: "Lưu sự kiện riêng tư" }).click();
    const warning = other.getByRole("alert").filter({ hasText: "Kiểm tra trùng lịch" });
    await expect(warning).toContainText("Another event");
    await expect(warning).not.toContainText("Private night");
    const created = other.waitForResponse(r => r.url().endsWith("/api/calendar/events") && r.request().method() === "POST");
    await other.getByRole("button", { name: "Vẫn lưu sự kiện" }).click();
    const seriesId = (await (await created).json()).event.id;

    await other.goto("/calendar/events/" + previousId);
    await other.getByRole("button", { name: "Chỉnh sửa sự kiện" }).click();
    await other.getByLabel("Giờ bắt đầu mới").fill("07:15");
    await other.getByRole("button", { name: "Lưu thay đổi" }).click();
    await expect(warning).toContainText("Sunday walk");
    await expect(warning).not.toContainText("Another event");
    await other.getByRole("button", { name: "Vẫn lưu thay đổi" }).click();
    await expect(other.getByText("Đã cập nhật sự kiện.")).toBeVisible();

    await other.goto("/calendar/events/" + seriesId + "?occurrence=2028-03-05");
    await other.getByLabel("Ngày mới cho occurrence").fill("2028-03-12");
    await other.getByRole("button", { name: "Lưu thay đổi occurrence" }).click();
    await expect(warning).toContainText("Sunday walk");
    await expect(warning).toContainText("Another event");
    await expect(warning).not.toContainText("Private night");
    await other.getByRole("button", { name: "Vẫn dời lịch" }).click();
    await expect(other.getByText("Đã lưu ngày mới cho occurrence này.")).toBeVisible();
    expect((await check(partner)).visible.filter((row: { title: string }) => row.title === "Sunday walk")).toHaveLength(2);
    expect(await check(partner, { start: "2028-03-05T07:00:00.000Z", end: "2028-03-05T08:00:00.000Z" }))
      .toEqual({ visible: [], busy: [] });
});

test("M05 merges independent edits, flags competing times and rejects revoked drafts", async ({ page, actors }) => {
  const { db, accounts, hashes, partner, origin, pair } = actors;
  const { space, grant } = await pair();
  const created = await db.query<{ id: string }>(
    `SELECT app_internal.register_calendar_event($1,$2,'Dinner','personal',NULL,'confirmed',
      false,'2029-04-05',NULL,'UTC','2029-04-05 18:00','2029-04-05 18:00Z',0::smallint,
      '2029-04-05 20:00','2029-04-05 20:00Z',0::smallint) AS id`,
    [hashes[0], randomUUID()],
  );
  const id = created.rows[0].id;
  await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')", [grant,id,...accounts,space]);
  const other = await partner.newPage();
  const open = async (tab: typeof page) => {
    await tab.goto(origin + "/calendar/events/" + id);
    await tab.getByRole("button", { name: "Chỉnh sửa sự kiện" }).click();
  };
  const save = async (tab: typeof page, status: number) => {
    const reply = tab.waitForResponse(r => r.url().endsWith("/api/calendar/events/" + id) && r.request().method() === "PATCH");
    await tab.getByRole("button", { name: "Lưu thay đổi", exact: true }).click();
    expect((await reply).status()).toBe(status);
    if (status === 200) await expect(tab.getByText("Đã cập nhật sự kiện.")).toBeVisible();
  };
  await Promise.all([open(page), open(other)]);
  await page.getByLabel("Tiêu đề").fill("Dinner outside");
  await other.getByLabel("Giờ bắt đầu mới").fill("18:30");
  await save(page, 200);
  await save(other, 200);
  await Promise.all([open(page), open(other)]);
  for (const tab of [page, other]) {
    await expect(tab.getByLabel("Tiêu đề")).toHaveValue("Dinner outside");
    await expect(tab.getByLabel("Giờ bắt đầu mới")).toHaveValue("18:30");
  }
  await page.getByLabel("Giờ bắt đầu mới").fill("19:00");
  await other.getByLabel("Giờ bắt đầu mới").fill("19:15");
  await save(page, 200);
  await save(other, 409);
  const conflict = other.getByRole("alert").filter({ hasText: "Bản nháp của bạn chưa được lưu" });
  await expect(conflict).toContainText("19:00");
  await expect(other.getByLabel("Giờ bắt đầu mới")).toHaveValue("19:15");
  await expect(other.getByRole("button", { name: "Lưu thay đổi", exact: true })).toBeDisabled();
  await conflict.getByRole("button", { name: "Bỏ bản nháp và sửa từ bản đã lưu" }).click();
  await expect(other.getByLabel("Giờ bắt đầu mới")).toHaveValue("19:00");
  await other.getByLabel("Giờ bắt đầu mới").fill("19:20");
  await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,1,true)", [hashes[0],randomUUID(),id,grant]);
  await save(other, 403);
  await expect(other.getByText("Bạn không có quyền xem sự kiện này.")).toBeVisible();
  await expect(other.getByLabel("Giờ bắt đầu mới")).toHaveCount(0);
  expect((await db.query("SELECT version::int, title, start_local::time::text AS time FROM couple_calendar.events WHERE id=$1", [id])).rows)
    .toEqual([{ version: 4, title: "Dinner outside", time: "19:00:00" }]);
});
