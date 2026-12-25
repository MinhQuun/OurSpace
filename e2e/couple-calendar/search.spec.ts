import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("Calendar search and export recheck Event and linked resource permissions", async ({ browser, page, context }) => {
  // Includes the search/export matrix for three per-account reminder settings.
  test.setTimeout(60_000);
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
  let eventId = "";
  const sourceId = randomUUID();
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", accounts);
    for (let index = 0; index < 2; index++) {
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [sessions[index], accounts[index], hashes[index]]);
      await [context, partner][index].addCookies([{
        name: "ourspace_session", value: `${sessions[index]}:${tokens[index]}`, url: origin,
        httpOnly: true, sameSite: "Lax",
      }]);
    }
    const filters = { from: "2028-02-01", through: "2028-03-31" };
    const headers = { origin };
    const url = origin + "/api/calendar/export";
    const read = async (client: typeof context, extra = {}) => {
      const response = await client.request.post(url, { headers, data: { ...filters, ...extra } });
      expect(response.status()).toBe(200);
      expect(response.headers()["cache-control"]).toContain("no-store");
      expect(response.headers()["content-disposition"]).toContain("attachment");
      return response.json();
    };
    const { rows } = await db.query(
      `SELECT app_internal.register_calendar_event_with_recurrence($1,$2,'Chuyến đi','trip',NULL,
        'confirmed',false,'2028-03-04',NULL,'America/New_York','2028-03-04 23:30','2028-03-05 04:30Z',
        -300::smallint,'2028-03-05 03:30','2028-03-05 08:30Z',-300::smallint,
        '{"frequency":"weekly","interval":1,"count":3}'::jsonb) AS id`, [hashes[0], randomUUID()]);
    eventId = rows[0].id;
    await db.query("SELECT app_internal.set_calendar_event_occurrence_edit($1,$2,$3,'2028-03-11','this_occurrence',$4)",
      [hashes[0], randomUUID(), eventId, { title: "Chuyến đi đêm" }]);
    await db.query("SELECT app_internal.set_calendar_event_occurrence_scope($1,$2,$3,'2028-03-18','this_occurrence',NULL,true)",
      [hashes[0], randomUUID(), eventId]);
    const created = await db.query("SELECT app_internal.register_anniversary($1,$2,'Kỷ niệm riêng','relationship','2024-02-29','Asia/Ho_Chi_Minh',true,'feb_28','elapsed') AS id",
      [hashes[0], randomUUID()]);
    const anniversaryId = created.rows[0].id;
    let revision = 0;
    for (const days of [[], [0], [1, 7]]) {
      if (days.length) {
        const result = await context.request.post(origin + "/api/calendar/anniversaries/" + anniversaryId + "/reminders",
          { headers, data: { commandId: randomUUID(), revision, days } });
        expect(result.ok()).toBeTruthy();
        revision++;
      }
      for (const endpoint of ["search", "export"]) {
        for (const reminder of [undefined, "yes", "no"]) {
          const response = await context.request.post(origin + "/api/calendar/" + endpoint, { headers, data: { ...filters, reminder } });
          expect(response.status()).toBe(200);
          expect((await response.json()).anniversaries).toHaveLength(!reminder || (reminder === "yes") === !!days.length ? 1 : 0);
        }
      }
    }
    await db.query("SELECT app_internal.register_calendar_event($1,$2,'Private partner','personal',NULL,'confirmed',true,'2028-02-29',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL)",
      [hashes[1], randomUUID()]);
    expect((await read(partner, { query: "Chuyến" })).events).toEqual([]);
    expect((await read(partner)).anniversaries).toEqual([]);
    expect((await context.request.post(url, { headers, data: { ...filters, through: "2030-02-01" } })).status()).toBe(400);
    expect((await context.request.post(url, { headers, data: { ...filters, actor: accounts[1] } })).status()).toBe(400);
    await db.query("INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M04','activity',$2)", [sourceId, accounts[0]]);
    for (const day of ["2028-03-05", "2028-03-18", "2028-03-25"]) {
      await expect(db.query("SELECT app_internal.link_calendar_source($1,$2,$3,$4,'calendar','occurrence',$5,1,1)",
        [hashes[0],randomUUID(),eventId,sourceId,day])).rejects.toMatchObject({code:"22023"});
    }
    const sourceLink = await db.query<{ link_id: string }>("SELECT app_internal.link_calendar_source($1,$2,$3,$4,'calendar','occurrence','2028-03-11',1,1) AS link_id",
      [hashes[0],randomUUID(),eventId,sourceId]);
    const planSourceId = randomUUID();
    await db.query("INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M03','date_plan',$2)", [planSourceId, accounts[0]]);
    const planLink = await db.query<{ link_id: string }>("SELECT app_internal.link_calendar_source($1,$2,$3,$4,'calendar','event',NULL,1,1) AS link_id",
      [hashes[0], randomUUID(), eventId, planSourceId]);
    const media = await db.query<{ id: string }>(
      "SELECT app_internal.register_media($1,$2,'Private media title','image/jpeg','media',$3,3,$4) AS id",
      [hashes[0], randomUUID(), randomUUID(), "a".repeat(64)],
    );
    const mediaId = media.rows[0].id;
    await db.query("SELECT app_internal.register_media_usage_link($1,$2,$3,NULL,'M05',$4,$5,'event',true)",
      [hashes[0], randomUUID(), mediaId, eventId, randomUUID()]);
    const diary = await db.query<{ id: string }>(
      "SELECT app_internal.create_diary_entry_with_metadata($1,$2,'2028-03-11'::date,'Linked private Diary title','Private Diary body must not enter export',NULL,ARRAY[]::text[]) AS id",
      [hashes[0], randomUUID()],
    );
    const diaryId = diary.rows[0].id;
    const diaryLink = await db.query<{ link_id: string }>("SELECT app_internal.link_calendar_source($1,$2,$3,$4,'calendar','event',NULL,1,1) AS link_id",
      [hashes[0], randomUUID(), eventId, diaryId]);
    const linkedOutbox = await db.query<{ count: string }>(
      "SELECT count(*)::text AS count FROM app_internal.outbox WHERE source_module='M05' AND event_type='calendar.source.linked' AND source_id IN ($1,$2,$3)",
      [sourceLink.rows[0].link_id, diaryLink.rows[0].link_id, planLink.rows[0].link_id],
    );
    expect(linkedOutbox.rows[0].count).toBe("3");
    const invitation = randomUUID(), space = randomUUID(), eventGrant = randomUUID();
    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, accounts[0], randomBytes(32).toString("hex")]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, accounts[1]]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, ...accounts]);
    await db.query("INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Synthetic owner'),($2,'Synthetic partner')", accounts);
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [eventGrant, eventId, ...accounts, space]);
    await db.query("COMMIT");

    await db.query("SELECT app_internal.invite_calendar_participant($1,$2,$3,true)", [hashes[0],eventId,accounts[1]]);
    const onlyNight = { from: "2028-03-12", through: "2028-03-12", participant: "self", creator: "partner", calendar: "shared" };
    const mediaPath = `${origin}/api/calendar/events/${eventId}/media`;
    const mediaTitles = async () => ((await (await partner.request.get(mediaPath)).json()) as {
      attachments: Array<{ title: string }>;
    }).attachments.map((item) => item.title);
    const visible = await read(partner, onlyNight);
    expect(visible.events).toHaveLength(1);
    expect(visible.events[0]).toMatchObject({ title: "Chuyến đi đêm", links: [], original_start_date: "2028-03-11" });
    expect(await mediaTitles()).toEqual([]);
    expect((await read(partner, { module: "M04" })).events).toEqual([]);
    const sourceGrant = randomUUID();
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [sourceGrant, sourceId, ...accounts, space]);
    expect((await read(partner, { module: "M04" })).events).toHaveLength(1);
    await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,1,true)",[hashes[0],randomUUID(),sourceId,sourceGrant]);
    expect(await read(partner, onlyNight)).toEqual(visible);

    const planGrant = randomUUID();
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [planGrant, planSourceId, ...accounts, space]);
    const planVisible = await read(partner, onlyNight);
    expect(planVisible.events[0].links).toEqual([expect.objectContaining({ source_module: "M03" })]);
    expect(JSON.stringify(planVisible)).not.toContain(planSourceId);
    await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,1,true)",[hashes[0],randomUUID(),planSourceId,planGrant]);
    expect(await read(partner, onlyNight)).toEqual(visible);

    const mediaGrant = randomUUID();
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [mediaGrant, mediaId, ...accounts, space]);
    expect(await mediaTitles()).toEqual(["Private media title"]);
    const mediaVisibleExport = await read(partner, onlyNight);
    expect(JSON.stringify(mediaVisibleExport)).not.toContain("Private media title");
    expect(JSON.stringify(mediaVisibleExport)).not.toContain(mediaId);
    await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,1,true)",[hashes[0],randomUUID(),mediaId,mediaGrant]);
    expect(await mediaTitles()).toEqual([]);

    const diaryGrant = randomUUID();
    await db.query("BEGIN");
    await db.query("UPDATE photobooks.diary_entries SET status='published',published_at=clock_timestamp(),version=version+1 WHERE id=$1", [diaryId]);
    await db.query("UPDATE account_platform.resources SET version=version+1 WHERE id=$1", [diaryId]);
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [diaryGrant, diaryId, ...accounts, space]);
    await db.query("COMMIT");
    const diaryVisible = await read(partner, onlyNight);
    expect(diaryVisible.events[0].links).toEqual([expect.objectContaining({ source_module: "M01" })]);
    expect(JSON.stringify(diaryVisible)).not.toContain("Linked private Diary title");
    expect(JSON.stringify(diaryVisible)).not.toContain("Private Diary body must not enter export");
    const diaryVersion = await db.query<{ version: string }>("SELECT version::text FROM account_platform.resources WHERE id=$1", [diaryId]);
    await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,$5,true)",
      [hashes[0], randomUUID(), diaryId, diaryGrant, Number(diaryVersion.rows[0].version)]);
    expect(await read(partner, onlyNight)).toEqual(visible);

    await page.goto("/calendar/search");
    await page.getByLabel("Từ ngày").fill(filters.from);
    await page.getByLabel("Đến ngày").fill(filters.through);
    await page.getByRole("button", { name: "Tìm kiếm", exact: true }).click();
    await expect(page.getByText("Kỷ niệm riêng")).toBeVisible();
    await expect(page.getByText("Private partner")).toHaveCount(0);
    await page.getByRole("button", { name: "Bộ lọc" }).click();
    await page.getByLabel("Danh mục").selectOption("trip");
    await page.getByLabel("Lặp lại").selectOption("yes");
    await page.getByRole("button", { name: "Áp dụng" }).click();
    await page.getByLabel("Tên sự kiện hoặc ngày kỷ niệm").fill("CHUYẾN");
    await page.getByRole("button", { name: "Tìm kiếm", exact: true }).click();
    await expect(page.getByRole("link", { name: "Chuyến đi" })).toHaveCount(2);
    await expect(page.getByText("Kỷ niệm riêng")).toHaveCount(0);
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
    const download = page.waitForEvent("download");
    await page.getByRole("button", { name: "Xuất lịch JSON" }).click();
    const file = JSON.parse(readFileSync(await (await download).path(), "utf8"));
    expect(file.events).toHaveLength(2);
    expect(file.events[1]).toMatchObject({ time_zone: "America/New_York", end_at: "2028-03-12T07:30:00.000Z" });
    expect(file.series[0]).toMatchObject({ id: eventId, rule: { count: 3 }, exceptions: { "2028-03-18": { cancelled: true } } });
    expect(JSON.stringify(file)).not.toContain("Private partner");
    expect(JSON.stringify(file)).not.toContain("Private media title");
    expect(JSON.stringify(file)).not.toContain("Linked private Diary title");
    expect(JSON.stringify(file)).not.toContain("Private Diary body must not enter export");
    expect(await read(context, { category: "trip", recurrence: "yes", query: "CHUYẾN" })).toEqual(file);
    await db.query("SELECT app_internal.set_calendar_event_occurrence_scope($1,$2,$3,'2028-03-11','this_occurrence','2028-03-14',false)",
      [hashes[0], randomUUID(), eventId]);
    await page.getByRole("button", { name: "Tìm kiếm", exact: true }).click();
    await expect(page.getByRole("article").filter({ hasText: "Chuyến đi đêm" })).toContainText("2028-03-14");
    await page.getByRole("link", { name: "Chuyến đi đêm" }).click();
    await expect(page.getByRole("heading", { name: "Chuyến đi đêm" })).toBeVisible();
    await expect(page.getByLabel("Ngày mới cho occurrence")).toHaveValue("2028-03-14");
    const continuation = await read(context, { from: "2028-03-15", through: "2028-03-15" });
    expect(continuation.events[0]).toMatchObject({
      title: "Chuyến đi đêm", original_start_date: "2028-03-11", start_date: "2028-03-14",
    });
    expect(continuation.series[0].exceptions["2028-03-11"]).toEqual({ startDate: "2028-03-14", cancelled: false });
    await db.query("SELECT app_internal.set_calendar_event_occurrence_edit($1,$2,$3,'2028-03-11','entire_series',$4)",
      [hashes[0], randomUUID(), eventId, { description: "Áp dụng toàn chuỗi" }]);
    const first = await read(context, { from: "2028-03-04", through: "2028-03-04" });
    expect(first.events[0].description).toBe("Áp dụng toàn chuỗi");
    for (const day of ["2028-03-03", "2026-03-03", "2030-03-03"]) {
      await db.query("SELECT app_internal.set_calendar_event_occurrence_scope($1,$2,$3,'2028-03-11','this_occurrence',$4,false)",
        [hashes[0], randomUUID(), eventId, day]);
      const moved = await read(context, { from: day, through: day, module: "M04" });
      expect(moved.events).toHaveLength(1);
      const expected = {
        title: "Chuyến đi đêm", original_start_date: "2028-03-11", start_date: day, description: "Áp dụng toàn chuỗi",
      };
      expect(moved.events[0]).toMatchObject(expected);
      const detail = await context.request.get(origin + "/api/calendar/events/" + eventId + "?occurrence=2028-03-11");
      expect((await detail.json()).event).toMatchObject(expected);
    }
    expect((await read(context, { from: "2028-03-11", through: "2028-03-12" })).events).toEqual([]);
    await db.query("SELECT app_internal.unlink_calendar_source($1,$2,$3,1)", [hashes[0], randomUUID(), diaryLink.rows[0].link_id]);
    await db.query("SELECT app_internal.unlink_calendar_source($1,$2,$3,1)", [hashes[0], randomUUID(), sourceLink.rows[0].link_id]);
    await db.query("SELECT app_internal.unlink_calendar_source($1,$2,$3,1)", [hashes[0], randomUUID(), planLink.rows[0].link_id]);
    const unlinkedOutbox = await db.query<{ count: string }>(
      "SELECT count(*)::text AS count FROM app_internal.outbox WHERE source_module='M05' AND event_type='calendar.source.unlinked' AND source_id IN ($1,$2,$3)",
      [sourceLink.rows[0].link_id, diaryLink.rows[0].link_id, planLink.rows[0].link_id],
    );
    expect(unlinkedOutbox.rows[0].count).toBe("3");
    await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,1,true)",[hashes[0],randomUUID(),eventId,eventGrant]);
    expect((await read(partner, { creator: "partner" })).events).toEqual([]);
    const after = await partner.request.post(origin + "/api/calendar/search", { headers, data: { ...filters, query: "Chuyến" } });
    expect(await after.json()).toEqual({ events: [], anniversaries: [] });
  } finally {
    await partner.close();
    await db.end();
  }
});
