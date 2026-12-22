import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("M05 per-account reminders, quiet hours, dedupe and revocation", async ({ browser, page, context }) => {
  const db = new Pool({
    host: "127.0.0.1", port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1,
  });
  const accounts = [randomUUID(), randomUUID()];
  const sessions = [randomUUID(), randomUUID()];
  const tokens = accounts.map(() => randomBytes(32).toString("base64url"));
  const hashes = tokens.map((token) => createHash("sha256").update(token).digest("hex"));
  const partner = await browser.newContext({ viewport: page.viewportSize()! });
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
    const created = await db.query<{ id: string }>(
      `WITH t AS (SELECT date_trunc('minute',now())+interval '30 minutes' AS a)
        SELECT app_internal.register_calendar_event($1,$2,'Private dinner','couple_date','Secret surprise','confirmed',
          false,(a AT TIME ZONE 'UTC')::date,NULL,'UTC',a AT TIME ZONE 'UTC',a,0::smallint,
          (a+interval '1 hour') AT TIME ZONE 'UTC',a+interval '1 hour',0::smallint) AS id FROM t`,
      [hashes[0], randomUUID()],
    );
    const eventId = created.rows[0].id;
    const path = `/api/calendar/events/${eventId}`;
    expect((await partner.request.get(`${origin}${path}`)).status()).toBe(403);
    const invitation = randomUUID(), space = randomUUID(), grant = randomUUID();
    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, accounts[0], randomBytes(32).toString("hex")]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, accounts[1]]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, ...accounts]);
    await db.query("INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Synthetic owner'),($2,'Synthetic partner')", accounts);
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [grant, eventId, ...accounts, space]);
    await db.query("COMMIT");


    const secondPage = await partner.newPage();
    const date = (await (await context.request.get(path)).json()).event.start_date;
    const endpoint = `${origin}${path}/reminders?date=${date}`;
    const list = origin + "/api/notifications/list";
    const count = origin + "/api/notifications/count";
    const headers = { origin };
    const save = {commandId: randomUUID(), enabled:true, offsets:[1440,10080]};
    expect((await partner.request.post(endpoint, {headers, data:{...save,recipientId:accounts[0]}})).status()).toBe(400);
    expect((await context.request.post(endpoint,{headers:{origin:"https://example.invalid"},data:save})).status()).toBe(403);
    await page.goto(`/calendar/events/${eventId}`);
    await secondPage.goto(`/calendar/events/${eventId}`);
    for (const client of [page,secondPage]) {
      await client.getByRole("button",{name:"Nhắc tôi"}).click();
      await expect(client.getByRole("button",{name:"Trước 1 ngày"})).toHaveAttribute("aria-pressed","false");
    }
    for (const name of ["Trước 1 ngày","Trước 7 ngày"]) await page.getByRole("button",{name}).click();
    await page.getByRole("button",{name:"Lưu lời nhắc"}).click();
    await expect(page.getByText("Đã lưu lời nhắc của bạn.")).toBeVisible();
    expect((await (await context.request.get(endpoint)).json()).reminders.map((r:{offset_minutes:number})=>r.offset_minutes)).toEqual([1440,10080]);
    expect((await (await partner.request.get(endpoint)).json()).reminders).toEqual([]);
    await secondPage.getByRole("button",{name:"Trước 1 giờ"}).click();
    await secondPage.getByRole("button",{name:"Trước 10 phút"}).click();
    await secondPage.getByRole("button",{name:"Lưu lời nhắc"}).click();
    await expect(secondPage.getByText("Đã lưu lời nhắc của bạn.")).toBeVisible();
    for (const client of [page,secondPage]) expect(await client.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
    await db.query("INSERT INTO account_platform.personal_preferences(user_id,timezone) VALUES ($1,'America/New_York')",[accounts[0]]);
    const minute = (await db.query("SELECT floor(extract(epoch FROM (now() AT TIME ZONE 'America/New_York')::time)/60)::int AS m")).rows[0].m;
    const prefs = {version:0,commandId:randomUUID(),enabled:true,quietHoursEnabled:true,
      quietStartMinutes:(minute+1430)%1440,quietEndMinutes:(minute+10)%1440,typePreferences:{calendar_defer:true}};
    const preferences = "/api/notifications/preferences_update";
    expect((await context.request.post(preferences,{headers,data:prefs})).status()).toBe(200);
    expect((await (await context.request.get(list)).json()).notifications).toEqual([]);
    const states = async () => (await db.query("SELECT state FROM couple_calendar.event_reminder_configs WHERE recipient_id=$1 AND event_id=$2 ORDER BY offset_minutes",[accounts[0],eventId])).rows.map(r=>r.state);
    expect(await states()).toEqual(["deferred","skipped"]);
    await Promise.all([partner.request.get(list),partner.request.get(count),partner.request.get(list)]);
    const notices = (await (await partner.request.get(list)).json()).notifications;
    expect(notices).toHaveLength(1);
    expect(notices[0]).toMatchObject({source_id:eventId,read_at:null,link_href:`/calendar/events/${eventId}`});
    expect(JSON.stringify(notices)).not.toMatch(/Private dinner|Secret surprise/);
    expect((await (await partner.request.get(count)).json()).unread).toBe(1);
    await secondPage.goto("/account/notifications");
    await expect(secondPage.getByText("Nhắc lịch",{exact:true})).toBeVisible();
    expect((await context.request.post(preferences,{headers,data:{...prefs,version:1,commandId:randomUUID(),quietHoursEnabled:false}})).status()).toBe(200);
    expect((await (await context.request.get(list)).json()).notifications).toHaveLength(1);
    for (let retry=0;retry<2;retry++) expect((await context.request.post(endpoint,{headers,data:save})).status()).toBe(200);
    expect((await context.request.post(endpoint,{headers,data:{...save,offsets:[60]}})).status()).toBe(409);
    expect((await (await context.request.get(list)).json()).notifications).toHaveLength(1);
    await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,1,true)", [hashes[0],randomUUID(),eventId,grant]);
    expect((await partner.request.get(endpoint)).status()).toBe(403);
    expect((await partner.request.post(endpoint,{headers,data:save})).status()).toBe(403);
    expect((await (await partner.request.get(list)).json()).notifications).toEqual([]);
    expect((await (await partner.request.get(count)).json()).unread).toBe(0);
    expect((await db.query("SELECT state FROM couple_calendar.event_reminder_configs WHERE recipient_id=$1 AND event_id=$2 AND offset_minutes=10",[accounts[1],eventId])).rows[0].state).toBe("cancelled");
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [randomUUID(),eventId,...accounts,space]);
    expect((await (await partner.request.get(endpoint)).json()).reminders).toEqual([]);
    expect((await (await partner.request.get(list)).json()).notifications).toEqual([]);
    await db.query("UPDATE couple_calendar.events SET status='cancelled',version=version+1 WHERE id=$1",[eventId]);
    expect((await (await context.request.get(list)).json()).notifications).toEqual([]);
  } finally {
    await db.query("ROLLBACK");
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [sessions]);
    await partner.close();
    await db.end();
  }
});
