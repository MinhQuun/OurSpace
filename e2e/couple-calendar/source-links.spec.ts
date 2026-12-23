import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("M05 source links recheck each source ACL and unlink without deleting either record", async ({ browser, page, context }) => {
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
  let sourceId = "";
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", accounts);
    for (let index = 0; index < 2; index++) {
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [sessions[index], accounts[index], hashes[index]]);
      await [context, partner][index].addCookies([{
        name: "ourspace_session", value: `${sessions[index]}:${tokens[index]}`, url: origin,
        httpOnly: true, sameSite: "Lax",
      }]);
    }
    const event = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'Linked plan','personal',NULL,'confirmed',true,'2028-02-29'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hashes[0], randomUUID()],
    );
    eventId = event.rows[0].id;
    sourceId = randomUUID();
    await db.query("INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M03','date_plan',$2)", [sourceId, accounts[0]]);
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

    const eventPath = `/api/calendar/events/${eventId}`;
    const sourcePath = `${eventPath}/sources`;
    expect((await partner.request.get(`${origin}${eventPath}`)).status()).toBe(200);
    expect((await partner.request.get(`${origin}${sourcePath}`)).status()).toBe(200);
    expect(((await (await partner.request.get(`${origin}${sourcePath}`)).json()) as { sourceLinks: unknown[] }).sourceLinks).toHaveLength(0);

    const create = await page.request.post(`${origin}${sourcePath}`, {
      headers: { origin },
      data: { commandId: randomUUID(), sourceResourceId: sourceId, purpose: "calendar", scope: "event", eventVersion: 1, sourceVersion: 1 },
    });
    expect(create.status()).toBe(201);
    const { link } = await create.json() as { link: { linkId: string } };
    expect(link.linkId).toBeTruthy();
    expect(((await (await page.request.get(`${origin}${sourcePath}`)).json()) as { sourceLinks: unknown[] }).sourceLinks).toHaveLength(1);
    expect(((await (await partner.request.get(`${origin}${sourcePath}`)).json()) as { sourceLinks: unknown[] }).sourceLinks).toHaveLength(0);

    const sourceGrant = randomUUID();
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [sourceGrant, sourceId, ...accounts, space]);
    expect(((await (await partner.request.get(`${origin}${sourcePath}`)).json()) as { sourceLinks: unknown[] }).sourceLinks).toHaveLength(1);
    await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,1,true)", [hashes[0], randomUUID(), sourceId, sourceGrant]);
    expect(((await (await partner.request.get(`${origin}${sourcePath}`)).json()) as { sourceLinks: unknown[] }).sourceLinks).toHaveLength(0);

    const options = { headers: { origin }, data: { commandId: randomUUID(), expectedVersion: 1 } };
    expect((await partner.request.delete(`${origin}${sourcePath}/${link.linkId}`, options)).status()).toBe(403);
    expect((await page.request.delete(`${origin}/api/calendar/events/${randomUUID()}/sources/${link.linkId}`, options)).status()).toBe(403);
    const activity = randomUUID();
    await db.query("INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M04','activity',$2)", [activity, accounts[0]]);
    const activityLink = await page.request.post(`${origin}${sourcePath}`, {
      headers: { origin },
      data: { commandId: randomUUID(), sourceResourceId: activity, purpose: "calendar", scope: "event", eventVersion: 1, sourceVersion: 1 },
    });
    expect(activityLink.status()).toBe(201);
    await page.goto(`/calendar/events/${eventId}`);
    const planButton = page.getByRole("button", { name: "Gỡ liên kết Kế hoạch hẹn" });
    page.once("dialog", dialog => dialog.dismiss());
    await planButton.click();
    await expect(planButton).toBeVisible();
    for (const button of [planButton, page.getByRole("button", { name: "Gỡ liên kết Hoạt động" })]) {
      page.once("dialog", dialog => dialog.accept());
      const request = page.waitForRequest(req => req.method() === "DELETE" && req.url().includes(sourcePath));
      await button.click();
      const sent = await request;
      await expect(button).toHaveCount(0);
      expect((await page.request.delete(sent.url(), { headers: { origin }, data: sent.postDataJSON() })).status()).toBe(200);
    }
    expect((await db.query("SELECT id FROM account_platform.resources WHERE id=$1 AND version=1 AND deleted_at IS NULL", [activity])).rowCount).toBe(1);
    const saved = await db.query<{ eventExists: boolean; sourceExists: boolean }>(
      "SELECT EXISTS(SELECT FROM couple_calendar.events WHERE id=$1) AS \"eventExists\", EXISTS(SELECT FROM account_platform.resources WHERE id=$2) AS \"sourceExists\"",
      [eventId, sourceId],
    );
    expect(saved.rows[0]).toEqual({ eventExists: true, sourceExists: true });
    expect(((await (await page.request.get(`${origin}${sourcePath}`)).json()) as { sourceLinks: unknown[] }).sourceLinks).toHaveLength(0);

    // Reconnect the same Activity, then freeze the Space while an editor still has read access.
    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1", [eventGrant]);
    for (const id of [activity, eventId]) {
      await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')", [randomUUID(), id, ...accounts, space]);
    }
    const active = await partner.request.post(`${origin}${sourcePath}`, {
      headers: { origin },
      data: { commandId: randomUUID(), sourceResourceId: activity, purpose: "calendar", scope: "event", eventVersion: 1, sourceVersion: 1 },
    });
    expect(active.status()).toBe(201);
    const activeId = (await active.json()).link.linkId;
    const detail = async () => (await (await partner.request.get(`${origin}${eventPath}`)).json()).event;
    expect((await detail()).source_links[0].can_unlink).toBe(true);
    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ($1,$2)", [space, accounts[0]]);
    await db.query("UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id=$1", [space]);
    await db.query("UPDATE account_platform.couple_spaces SET state='frozen' WHERE id=$1", [space]);
    await db.query("COMMIT");
    const frozen = await detail();
    expect(frozen.can_manage).toBe(false);
    expect(frozen.source_links[0].can_unlink).toBe(false);
    for (const client of [page.request, partner.request]) {
      expect((await client.delete(`${origin}${sourcePath}/${activeId}`, options)).status()).toBe(403);
      expect((await client.post(`${origin}${eventPath}/cancel`, {
        headers: { origin }, data: { commandId: randomUUID(), expectedVersion: 1, scope: "event", confirmed: true },
      })).status()).toBe(403);
    }
    await page.reload();
    await expect(page.getByText("Hoạt động · sự kiện", { exact: true })).toBeVisible();
    await expect(page.getByRole("button", { name: "Gỡ liên kết Hoạt động" })).toHaveCount(0);
    expect((await detail()).status).toBe("confirmed");
  } finally {
    await partner.close();
    await db.end();
  }
});

test("M05 media attachments remain references and recheck the M02 ACL", async ({ browser, page, context }) => {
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
  let mediaId = "";
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", accounts);
    for (let index = 0; index < 2; index++) {
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [sessions[index], accounts[index], hashes[index]]);
      await [context, partner][index].addCookies([{
        name: "ourspace_session", value: `${sessions[index]}:${tokens[index]}`, url: origin,
        httpOnly: true, sameSite: "Lax",
      }]);
    }
    const event = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'M05 media link','personal',NULL,'confirmed',true,'2028-02-29'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hashes[0], randomUUID()],
    );
    eventId = event.rows[0].id;
    const media = await db.query<{ id: string }>(
      "SELECT app_internal.register_media($1,$2,'Trip photo','image/jpeg','media',$3,3,$4) AS id",
      [hashes[0], randomUUID(), randomUUID(), "a".repeat(64)],
    );
    mediaId = media.rows[0].id;
    const invitation = randomUUID(), space = randomUUID(), eventGrant = randomUUID();
    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, accounts[0], randomBytes(32).toString("hex")]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, accounts[1]]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, ...accounts]);
    await db.query("INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Media owner'),($2,'Media partner')", accounts);
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [eventGrant, eventId, ...accounts, space]);
    await db.query("COMMIT");

    const mediaPath = `${origin}/api/calendar/events/${eventId}/media`;
    expect(((await (await partner.request.get(mediaPath)).json()) as { attachments: unknown[] }).attachments).toHaveLength(0);
    await page.goto(`/calendar/events/${eventId}`);
    await page.getByRole("button", { name: "Chọn ảnh từ thư viện" }).click();
    await expect(page.getByText("Trip photo", { exact: true })).toBeVisible();
    await page.getByRole("button", { name: "Liên kết ảnh", exact: true }).click();
    await expect(page.getByText("Trip photo", { exact: true })).toBeVisible();
    expect(((await (await partner.request.get(mediaPath)).json()) as { attachments: unknown[] }).attachments).toHaveLength(0);

    const mediaGrant = randomUUID();
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [mediaGrant, mediaId, ...accounts, space]);
    expect(((await (await partner.request.get(mediaPath)).json()) as { attachments: Array<{ title: string }> }).attachments.map(item => item.title)).toEqual(["Trip photo"]);
    await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,1,true)", [hashes[0], randomUUID(), mediaId, mediaGrant]);
    expect(((await (await partner.request.get(mediaPath)).json()) as { attachments: unknown[] }).attachments).toHaveLength(0);

    await page.getByRole("button", { name: "Gỡ liên kết" }).click();
    await expect(page.getByText("Chưa có ảnh nào bạn được phép xem.")).toBeVisible();
    const sourcesRemain = await db.query<{ count: number }>(
      "SELECT count(*)::int AS count FROM account_platform.resources WHERE id=ANY($1::uuid[])",
      [[eventId, mediaId]],
    );
    expect(sourcesRemain.rows[0].count).toBe(2);
    await expect(page.getByText("Ảnh được liên kết. Mỗi người chỉ thấy ảnh họ có quyền đọc.")).toHaveCount(0);
  } finally {
    await partner.close();
    await db.end();
  }
});

test("M05 Diary references use the live M01 projection and hide revoked links", async ({ browser, page, context }) => {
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
  let entryId = "";
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", accounts);
    for (let index = 0; index < 2; index++) {
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [sessions[index], accounts[index], hashes[index]]);
      await [context, partner][index].addCookies([{
        name: "ourspace_session", value: `${sessions[index]}:${tokens[index]}`, url: origin,
        httpOnly: true, sameSite: "Lax",
      }]);
    }
    const event = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'M05 Diary link','personal',NULL,'confirmed',true,'2028-02-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hashes[0], randomUUID()],
    );
    eventId = event.rows[0].id;
    const entry = await db.query<{ id: string }>(
      "SELECT app_internal.create_diary_entry_with_metadata($1,$2,'2028-02-01'::date,'Private diary title','Private body',NULL,ARRAY[]::text[]) AS id",
      [hashes[0], randomUUID()],
    );
    entryId = entry.rows[0].id;
    const invitation = randomUUID(), space = randomUUID(), eventGrant = randomUUID();
    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, accounts[0], randomBytes(32).toString("hex")]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, accounts[1]]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, ...accounts]);
    await db.query("INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Diary owner'),($2,'Diary partner')", accounts);
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [eventGrant, eventId, ...accounts, space]);
    await db.query("COMMIT");

    const diaryPath = `${origin}/api/calendar/events/${eventId}/diary-references`;
    await page.goto(`/calendar/events/${eventId}`);
    await expect(page.getByRole("combobox", { name: "Liên kết mục Nhật ký" })).toBeVisible();
    await page.getByLabel("Liên kết mục Nhật ký").selectOption(entryId);
    await expect(page.getByText("Private diary title · 2028-02-01", { exact: true })).toBeVisible();
    expect(((await (await partner.request.get(diaryPath)).json()) as { links: unknown[] }).links).toHaveLength(0);

    const diaryGrant = randomUUID();
    await db.query("BEGIN");
    await db.query("UPDATE photobooks.diary_entries SET status='published',published_at=clock_timestamp(),version=version+1 WHERE id=$1", [entryId]);
    await db.query("UPDATE account_platform.resources SET version=version+1 WHERE id=$1", [entryId]);
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [diaryGrant, entryId, ...accounts, space]);
    await db.query("COMMIT");
    expect(((await (await partner.request.get(diaryPath)).json()) as { links: Array<{ title: string | null }> }).links.map(item => item.title)).toEqual(["Private diary title"]);
    const diaryVersion = await db.query<{ version: string }>("SELECT version::text FROM account_platform.resources WHERE id=$1", [entryId]);
    await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,$5,true)", [hashes[0], randomUUID(), entryId, diaryGrant, Number(diaryVersion.rows[0].version)]);
    expect(((await (await partner.request.get(diaryPath)).json()) as { links: unknown[] }).links).toHaveLength(0);

    await page.getByRole("button", { name: "Gỡ liên kết", exact: true }).click();
    await expect(page.getByText("Không có mục Nhật ký khả dụng để hiển thị.")).toBeVisible();
    await page.getByLabel("Liên kết mục Nhật ký").selectOption(entryId);
    await expect(page.getByText("Private diary title · 2028-02-01", { exact: true })).toBeVisible();
    const item = await db.query<{ id: string }>(
      "SELECT app_internal.trash_calendar_event($1,$2,$3,1,'event',true) AS id",
      [hashes[0], randomUUID(), eventId],
    );
    const replacement = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'Replacement','personal',NULL,'confirmed',true,'2028-02-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hashes[0], randomUUID()],
    );
    const nextId = replacement.rows[0].id;
    const choices = await page.request.get(`${origin}/api/calendar/events/${nextId}/diary-references`);
    expect((await choices.json()).entries).toHaveLength(0);
    await db.query("SELECT app_internal.purge_trashed_item($1,$2,$3)", [hashes[0], randomUUID(), item.rows[0].id]);
    await page.goto(`/calendar/events/${nextId}`);
    await page.getByLabel("Liên kết mục Nhật ký").selectOption(entryId);
    await expect(page.getByText("Private diary title · 2028-02-01", { exact: true })).toBeVisible();
    const sourcesRemain = await db.query<{ count: number }>(
      "SELECT count(*)::int AS count FROM account_platform.resources WHERE id=ANY($1::uuid[])",
      [[eventId, entryId]],
    );
    expect(sourcesRemain.rows[0].count).toBe(2);
  } finally {
    await partner.close();
    await db.end();
  }
});
