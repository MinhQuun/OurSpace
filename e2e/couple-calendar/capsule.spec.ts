import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("M05 shared Anniversary protects sealed Capsule until explicit authorized opening", async ({ browser, page, context }) => {
  const db = new Pool({
    host: "127.0.0.1", port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1,
  });
  const accounts = [randomUUID(), randomUUID()];
  const sessions = [randomUUID(), randomUUID()];
  const tokens = accounts.map(() => randomBytes(32).toString("base64url"));
  const hashes = tokens.map((token) => createHash("sha256").update(token).digest("hex"));
  const partner = await browser.newContext({ viewport: page.viewportSize()!, baseURL: "http://127.0.0.1:3103" });
  const recipientPage = await partner.newPage();
  const origin = "http://127.0.0.1:3103";
  test.setTimeout(90000);
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", accounts);
    for (let index = 0; index < 2; index++) {
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [sessions[index], accounts[index], hashes[index]]);
      await [context, partner][index].addCookies([{
        name: "ourspace_session", value: `${sessions[index]}:${tokens[index]}`, url: origin,
        httpOnly: true, sameSite: "Lax",
      }]);
    }
    const invitation = randomUUID(), space = randomUUID();
    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, accounts[0], randomBytes(32).toString("hex")]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, accounts[1]]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, ...accounts]);
    await db.query("COMMIT");

    const anniversary = await db.query<{ id: string }>(
      "SELECT app_internal.register_anniversary($1,$2,'Shared linked Anniversary','relationship',(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date,'Asia/Ho_Chi_Minh',true,'feb_28','elapsed') AS id",
      [hashes[0], randomUUID()],
    );
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), anniversary.rows[0].id, accounts[0], accounts[1], space]);

    const base = origin + "/api/special-moments/capsules";
    const headers = { origin };
    const anniversaryId = anniversary.rows[0].id;
    const sealed = {
      commandId: randomUUID(), confirmed: true, recipientId: accounts[1],
      anniversaryId, title: "Vault violet", content: "Quiet marigold",
      unlockAt: "2099-10-18T05:21:00Z", timezone: "Pacific/Kiritimati",
    };
    const seal = async (data: typeof sealed) => {
      const response = await context.request.post(base, { headers, data });
      expect(response.status(), await response.text()).toBe(201);
      return (await response.json()).capsule.id as string;
    };
    const today = (await db.query("SELECT original_date::text AS day FROM couple_calendar.anniversaries WHERE id=$1", [anniversaryId])).rows[0].day;
    for (const unlockAt of ["2099-02-30T12:00:00Z","2099-01-01T24:00:00Z"]) {
      expect((await context.request.post(base, {headers, data:{...sealed,unlockAt}})).status()).toBe(400);
    }
    const id = await seal(sealed);
    expect(await (await context.request.get(base)).json()).toEqual({capsules:[]});
    expect(await seal(sealed)).toBe(id);
    const action = (client: typeof context, key: string, action: string) =>
      client.request.post(base + "/" + key, { headers, data: { action, confirmed: true } });
    const list = async () => {
      const response = await partner.request.get(base);
      expect(response.status()).toBe(200);
      expect(response.headers()["cache-control"]).toContain("no-store");
      return (await response.json()).capsules;
    };
    const hidden = (text: string) => {
      for (const secret of [id, sealed.title, sealed.content, "2099-10-18", sealed.timezone])
        expect(text).not.toContain(secret);
    };
    for (const client of [context, partner]) {
      const denied = await client.request.get(base + "/" + id);
      expect(denied.status()).toBe(403);
      expect(await denied.json()).toEqual({error:"denied"});
      expect((await action(client, id, "open")).status()).toBe(403);
    }
    expect(await list()).toEqual([]);
    expect((await action(partner, id, "cancel")).status()).toBe(403);
    await recipientPage.clock.setFixedTime(new Date("2100-01-01T00:00:00Z"));
    await recipientPage.goto("/special-moments/capsules/" + id);
    await expect(recipientPage.getByText("Khoảnh khắc hiện không khả dụng")).toBeVisible();
    expect((await action(partner, id, "open")).status()).toBe(403);
    for (const path of ["/calendar", "/calendar/week", "/calendar/day", "/calendar/agenda", "/calendar/upcoming"]) {
      const response = await recipientPage.goto(path);
      expect(response?.status()).toBe(200);
      await expect(recipientPage.locator("h1").first()).toBeVisible();
      if (path === "/calendar") await expect(recipientPage.getByText("Shared linked Anniversary", {exact:true})).toBeVisible();
      await recipientPage.waitForLoadState("networkidle");
      hidden(await recipientPage.locator("body").innerText());
      await expect(recipientPage.getByRole("link", {name:/Hộp thời gian/})).toHaveCount(0);
    }
    await recipientPage.goto("/calendar");
    const card = recipientPage.getByRole("listitem").filter({hasText:"Shared linked Anniversary"});
    await card.locator("summary").click();
    await card.getByLabel("Đúng ngày").check();
    await card.getByLabel("Trước 1 ngày").check();
    await card.getByRole("button", {name:"Lưu lời nhắc riêng"}).click();
    await expect(card.locator("summary")).toContainText("Nhắc riêng cho tôi · 2");
    const own = await context.request.get(origin + "/api/calendar/anniversaries/" + anniversaryId);
    expect((await own.json()).anniversary.reminder_days).toEqual([]);
    const notices = await partner.request.get(origin + "/api/notifications/list");
    const alerts = (await notices.json()).notifications;
    expect(alerts).toHaveLength(1);
    expect(alerts[0]).toMatchObject({source_id:anniversaryId,notification_type:"calendar_reminder",link_href:"/calendar"});
    hidden(JSON.stringify(alerts));
    await recipientPage.goto("/account/notifications");
    await expect(recipientPage.getByText("Mở lịch để xem sự kiện.", {exact:true})).toBeVisible();
    hidden(await recipientPage.locator("body").innerText());
    for (const path of ["/api/calendar/anniversaries", "/api/calendar/anniversaries/" + anniversaryId,
      "/api/notifications/list", "/api/notifications/count"]) {
      const response = await partner.request.get(origin + path);
      expect(response.status()).toBe(200);
      hidden(await response.text());
    }
    for (const operation of ["search", "export"]) {
      const response = await partner.request.post(origin + "/api/calendar/" + operation, {
        headers, data: { from:today, through:today, query:"Shared linked" },
      });
      expect(response.status()).toBe(200);
      const text = await response.text();
      expect(text).toContain("Shared linked Anniversary");
      hidden(text);
    }
    expect((await db.query("SELECT count(*) FROM account_platform.notifications WHERE source_id=$1", [id])).rows[0].count).toBe("0");
    expect((await action(context, id, "cancel")).status()).toBe(200);
    expect((await action(context, id, "cancel")).status()).toBe(200);
    expect((await action(partner, id, "open")).status()).toBe(403);
    const unlockAt = (await db.query("SELECT clock_timestamp()+interval '3 seconds' AS due")).rows[0].due.toISOString();
    const dueId = await seal({...sealed, commandId:randomUUID(), unlockAt});
    await expect.poll(list, { timeout: 12000 }).toEqual([{ id:dueId, anniversary_id:anniversaryId, opened:false }]);
    await recipientPage.goto("/calendar");
    const link = recipientPage.getByRole("link", {name:/Hộp thời gian/});
    await expect(link).toBeVisible();
    hidden(await recipientPage.locator("body").innerText());
    await link.click();
    const button = recipientPage.getByRole("button", {name:"Mở hộp thời gian"});
    await expect(button).toBeVisible();
    expect((await list())[0].opened).toBe(false);
    await button.click();
    await expect(recipientPage.getByRole("heading", {name:sealed.title})).toBeVisible();
    await expect(recipientPage.getByText(sealed.content)).toBeVisible();
    expect((await list())[0].opened).toBe(true);
    expect(await recipientPage.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
    expect((await action(context,dueId,"revoke")).status()).toBe(200);
    expect((await action(partner,dueId,"open")).status()).toBe(403);
    expect(await list()).toEqual([]);
    expect((await partner.request.get(base + "/" + dueId)).status()).toBe(403);
    await recipientPage.reload();
    await expect(recipientPage.getByText("Khoảnh khắc hiện không khả dụng")).toBeVisible();
    await recipientPage.goto("/calendar");
    await expect(recipientPage.getByText("Shared linked Anniversary", {exact:true})).toBeVisible();
    await expect(link).toHaveCount(0);
    hidden(await recipientPage.locator("body").innerText());
  } finally {
    await partner.close();
    await db.end();
  }
});
