import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("M05 cross-module ACL contracts expose only viewer/editor sharing and deny frozen or expired writes", async ({ browser, page, context }) => {
  const db = new Pool({
    host: "127.0.0.1", port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1,
  });
  const accounts = [randomUUID(), randomUUID(), randomUUID()];
  const sessions = [randomUUID(), randomUUID(), randomUUID()];
  const tokens = accounts.map(() => randomBytes(32).toString("base64url"));
  const hashes = tokens.map((token) => createHash("sha256").update(token).digest("hex"));
  const partner = await browser.newContext({ viewport: page.viewportSize()! });
  const outsider = await browser.newContext({ viewport: page.viewportSize()! });
  const origin = "http://127.0.0.1:3103";
  const headers = { origin };
  const synthetic: Record<string, string> = {};
  let eventId = "";
  let planId = "";
  try {
    await db.query(
      "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active'),($3,'active')",
      accounts,
    );
    for (let index = 0; index < 3; index++) {
      await db.query(
        "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
        [sessions[index], accounts[index], hashes[index]],
      );
      await [context, partner, outsider][index].addCookies([{
        name: "ourspace_session", value: `${sessions[index]}:${tokens[index]}`, url: origin,
        httpOnly: true, sameSite: "Lax",
      }]);
    }
    const event = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'Contract audit event','personal',NULL,'confirmed',true,'2028-02-29'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hashes[0], randomUUID()],
    );
    eventId = event.rows[0].id;
    planId = randomUUID();
    for (const [key, module, kind] of [
      ["m06", "M06", "wish"],
      ["m08", "M08", "capsule"],
      ["m09", "M09", "comment"],
      ["m02", "M02", "media"],
    ] as const) {
      synthetic[key] = randomUUID();
      await db.query(
        "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,$2,$3,$4)",
        [synthetic[key], module, kind, accounts[0]],
      );
    }
    await db.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M03','date_plan',$2)",
      [planId, accounts[0]],
    );
    await expect(
      db.query("INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M10','account',$2)", [randomUUID(), accounts[0]]),
    ).rejects.toThrow(/resources_module_check/);
    expect(Number((await db.query(
      "SELECT count(*) AS count FROM information_schema.tables WHERE (table_schema='bucket_list' AND table_name NOT IN ('items','memberships','history','goals','goal_wishes','contributor_scopes','milestones','tasks','task_assignees','goal_confirmations','achievements','goal_sources','calendar_links','pins','export_requests','trash_contents')) OR (table_schema='couple_interaction' AND table_name NOT IN ('reaction_types','target_settings','source_capabilities','reactions','comments','comment_revisions','comment_mentions','activity_events','notification_refs','audit_events','export_requests','backup_snapshots')) OR (table_schema='special_moments' AND table_name NOT IN ('secret_surprises','time_capsules','reconnect_consents','moments','moment_perspectives','collections','collection_memberships','milestones','love_letters','letter_revisions','letter_recipient_state','time_capsule_items','time_capsule_recipients','time_capsule_confirmations','time_capsule_cancel_confirmations','time_capsule_snapshots','backup_snapshots','export_requests','time_capsule_collaborators','story_links','deletion_requests'))",
    )).rows[0].count)).toBe(0);
    expect(Number((await db.query(
      "SELECT count(*) AS count FROM information_schema.tables WHERE table_schema='special_moments' AND table_name='secret_surprises'",
    )).rows[0].count)).toBe(1);
    expect((await db.query(
      "SELECT string_agg(DISTINCT role,',' ORDER BY role) AS roles FROM app_internal.resource_role_policies WHERE module='M05' AND kind='event'",
    )).rows[0].roles).toBe("editor,viewer");

    const eventPath = `${origin}/api/calendar/events/${eventId}`;
    const sourcePath = `${eventPath}/sources`;
    const rejectedCommands: string[] = [];
    for (const sourceId of Object.values(synthetic)) {
      const commandId = randomUUID();
      rejectedCommands.push(commandId);
      const denied = await page.request.post(sourcePath, {
        headers,
        data: { commandId, sourceResourceId: sourceId, purpose: "calendar", scope: "event", eventVersion: 1, sourceVersion: 1 },
      });
      expect(denied.status()).toBe(403);
    }
    expect(Number((await db.query(
      "SELECT count(*) AS count FROM couple_calendar.event_source_links WHERE event_id=$1",
      [eventId],
    )).rows[0].count)).toBe(0);
    expect(Number((await db.query(
      "SELECT count(*) AS count FROM account_platform.resource_grants WHERE resource_id=ANY($1::uuid[])",
      [Object.values(synthetic)],
    )).rows[0].count)).toBe(0);
    expect(Number((await db.query(
      "SELECT count(*) AS count FROM app_internal.command_receipts WHERE command_id=ANY($1::uuid[])",
      [rejectedCommands],
    )).rows[0].count)).toBe(0);
    expect(Number((await db.query(
      "SELECT count(*) AS count FROM account_platform.resources WHERE id=ANY($1::uuid[]) AND version=1 AND deleted_at IS NULL",
      [Object.values(synthetic)],
    )).rows[0].count)).toBe(Object.keys(synthetic).length);

    const link = await page.request.post(sourcePath, {
      headers,
      data: { commandId: randomUUID(), sourceResourceId: planId, purpose: "calendar", scope: "event", eventVersion: 1, sourceVersion: 1 },
    });
    expect(link.status()).toBe(201);
    expect((await link.json() as { link: { linkId: string } }).link.linkId).toBeTruthy();
    expect(((await (await page.request.get(sourcePath)).json()) as { sourceLinks: unknown[] }).sourceLinks).toHaveLength(1);

    const invitation = randomUUID(), space = randomUUID();
    await db.query("BEGIN");
    await db.query(
      "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [invitation, accounts[0], randomBytes(32).toString("hex")],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [invitation, accounts[1]],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
      [invitation],
    );
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await db.query(
      "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
      [space, accounts[0], accounts[1]],
    );
    await db.query(
      "INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Contract owner'),($2,'Contract partner'),($3,'Contract outsider')",
      accounts,
    );
    await db.query("COMMIT");

    const optionsUrl = `${origin}/api/permissions/options?resourceId=${eventId}`;
    const options = await (await page.request.get(optionsUrl)).json() as {
      options: Array<{ resource_version: string; space_id: string; recipient_id: string; role: string }>;
    };
    expect(options.options.map((option) => option.role).sort()).toEqual(["editor", "viewer"]);
    expect(options.options.every((option) =>
      option.resource_version === "1" && option.space_id === space && option.recipient_id === accounts[1],
    )).toBe(true);
    expect(await (await partner.request.get(optionsUrl)).json()).toEqual({ options: [] });
    expect(await (await outsider.request.get(optionsUrl)).json()).toEqual({ options: [] });

    const commenterCommand = randomUUID();
    const commenter = await page.request.post(`${origin}/api/permissions/grant`, {
      headers,
      data: {
        resourceId: eventId, commandId: commenterCommand, spaceId: space, recipientId: accounts[1],
        role: "commenter", version: 1, confirmed: true,
      },
    });
    expect(commenter.status()).toBe(403);
    expect(Number((await db.query(
      "SELECT count(*) AS count FROM account_platform.resource_grants WHERE resource_id=$1",
      [eventId],
    )).rows[0].count)).toBe(0);
    expect(Number((await db.query(
      "SELECT count(*) AS count FROM app_internal.command_receipts WHERE command_id=$1",
      [commenterCommand],
    )).rows[0].count)).toBe(0);

    const grantPayload = {
      resourceId: eventId, commandId: randomUUID(), spaceId: space, recipientId: accounts[1],
      role: "viewer", version: 1, confirmed: true,
    };
    const issued = await page.request.post(`${origin}/api/permissions/grant`, { headers, data: grantPayload });
    expect(issued.status()).toBe(200);
    const grant = await issued.json() as { grantId: string };
    expect(grant.grantId).toBeTruthy();
    expect(await (await page.request.post(`${origin}/api/permissions/grant`, { headers, data: grantPayload })).json()).toEqual(grant);
    expect((await (await page.request.get(`${origin}/api/permissions/grants?resourceId=${eventId}`)).json() as { grants: Array<{ role: string }> }).grants)
      .toHaveLength(1);
    expect(await (await page.request.get(optionsUrl)).json()).toEqual({ options: [] });
    expect(await (await partner.request.get(`${origin}/api/permissions/grants?resourceId=${eventId}`)).json()).toEqual({ grants: [] });

    expect((await partner.request.get(eventPath)).status()).toBe(200);
    expect((await partner.request.get(sourcePath)).status()).toBe(200);
    expect(((await (await partner.request.get(sourcePath)).json()) as { sourceLinks: unknown[] }).sourceLinks).toHaveLength(0);

    const planGrant = randomUUID();
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [planGrant, planId, accounts[0], accounts[1], space],
    );
    expect(((await (await partner.request.get(sourcePath)).json()) as { sourceLinks: unknown[] }).sourceLinks).toHaveLength(1);
    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1", [planGrant]);
    expect(((await (await partner.request.get(sourcePath)).json()) as { sourceLinks: unknown[] }).sourceLinks).toHaveLength(0);

    const revokePayload = {
      resourceId: eventId, commandId: randomUUID(), grantId: grant.grantId, version: 2, confirmed: true,
    };
    const revoked = await page.request.post(`${origin}/api/permissions/revoke`, { headers, data: revokePayload });
    expect(revoked.status()).toBe(200);
    expect(await revoked.json()).toEqual(grant);
    expect(await (await page.request.post(`${origin}/api/permissions/revoke`, { headers, data: revokePayload })).json()).toEqual(grant);
    expect((await partner.request.get(eventPath)).status()).toBe(403);
    expect((await partner.request.get(sourcePath)).status()).toBe(403);
    expect((await db.query<{ version: number }>(
      "SELECT version::int AS version FROM account_platform.resources WHERE id=$1",
      [eventId],
    )).rows[0].version).toBe(3);

    const regrant = await page.request.post(`${origin}/api/permissions/grant`, {
      headers,
      data: { ...grantPayload, commandId: randomUUID(), version: 3 },
    });
    expect(regrant.status()).toBe(200);
    expect((await partner.request.get(eventPath)).status()).toBe(200);

    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ($1,$2)", [space, accounts[0]]);
    await db.query("UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id=$1", [space]);
    await db.query("UPDATE account_platform.couple_spaces SET state='frozen' WHERE id=$1", [space]);
    await db.query("COMMIT");

    expect((await partner.request.get(eventPath).then(async (response) => (await response.json() as { event: { can_manage: boolean } }).event.can_manage))).toBe(false);
    expect((await page.request.post(`${origin}/api/permissions/grant`, {
      headers,
      data: { ...grantPayload, commandId: randomUUID(), role: "editor", version: 4 },
    })).status()).toBe(403);
    const partnerPage = await partner.newPage();
    await partnerPage.goto(`/calendar/events/${eventId}`);
    await expect(partnerPage.getByRole("heading", { name: "Contract audit event", exact: true })).toBeVisible();
    const frozenGrantId = (await regrant.json() as { grantId: string }).grantId;
    const frozenRevoke = await page.request.post(`${origin}/api/permissions/revoke`, {
      headers,
      data: { resourceId: eventId, commandId: randomUUID(), grantId: frozenGrantId, version: 4, confirmed: true },
    });
    expect(frozenRevoke.status()).toBe(200);
    expect(await frozenRevoke.json()).toEqual({ grantId: frozenGrantId });
    expect((await partner.request.get(eventPath)).status()).toBe(403);

    const invitation2 = randomUUID(), space2 = randomUUID();
    const event2 = await db.query<{ id: string }>(
      "SELECT app_internal.register_calendar_event($1,$2,'Expired contract event','personal',NULL,'confirmed',true,'2028-03-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hashes[0], randomUUID()],
    );
    const event2Id = event2.rows[0].id;
    await db.query("BEGIN");
    await db.query(
      "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [invitation2, accounts[0], randomBytes(32).toString("hex")],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [invitation2, accounts[1]],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
      [invitation2],
    );
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space2, invitation2]);
    await db.query(
      "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
      [space2, accounts[0], accounts[1]],
    );
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), event2Id, accounts[0], accounts[1], space2],
    );
    await db.query("COMMIT");
    expect((await partner.request.get(`${origin}/api/calendar/events/${event2Id}`)).status()).toBe(200);
    await db.query("BEGIN");
    await db.query(
      "INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at) VALUES ($1,$2,now()-interval '31 days')",
      [space2, accounts[0]],
    );
    await db.query("UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id=$1", [space2]);
    await db.query("UPDATE account_platform.couple_spaces SET state='frozen' WHERE id=$1", [space2]);
    await db.query("COMMIT");
    expect((await partner.request.get(`${origin}/api/calendar/events/${event2Id}`)).status()).toBe(403);

    const detailJson = JSON.stringify(await (await page.request.get(eventPath)).json());
    const sourcesJson = JSON.stringify(await (await page.request.get(sourcePath)).json());
    for (const hidden of [...Object.values(synthetic), "M06", "M08", "M09", "M10"]) {
      expect(detailJson).not.toContain(hidden);
      expect(sourcesJson).not.toContain(hidden);
    }
    await page.goto(`/calendar/events/${eventId}`);
    await expect(page.getByRole("heading", { name: "Contract audit event", exact: true })).toBeVisible();
    expect(await page.locator("body").innerText()).not.toMatch(/\bM0[689]\b|\bM10\b/);
    const html = await page.content();
    for (const hidden of Object.values(synthetic)) expect(html).not.toContain(hidden);
    expect(Number((await db.query(
      "SELECT count(*) AS count FROM couple_calendar.event_source_links WHERE source_module NOT IN ('M01','M03','M04')",
    )).rows[0].count)).toBe(0);
    expect(Number((await db.query(
      "SELECT count(*) AS count FROM account_platform.resources WHERE module='M10'",
    )).rows[0].count)).toBe(0);
  } finally {
    await partner.close();
    await outsider.close();
    await db.end();
  }
});
