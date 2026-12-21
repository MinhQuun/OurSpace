import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("M05 explicit invitations and independent RSVP survive reload and deny revoked access", async ({ browser, page, context }) => {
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
      "SELECT app_internal.register_calendar_event($1,$2,'RSVP dinner','couple_date','A shared dinner','confirmed',true,'2028-02-29'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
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
    await secondPage.goto(`/calendar/events/${eventId}`);
    await expect(secondPage.getByText("Bạn chưa được mời tham gia sự kiện này.")).toBeVisible();
    await expect(secondPage.getByRole("button", { name: "Sẽ tham gia", exact: true })).toBeDisabled();
    expect((await partner.request.patch(`${origin}${path}/attendance`, { headers: { origin }, data: { response: "going" } })).status()).toBe(403);

    await page.goto(`/calendar/events/${eventId}`);
    await expect(page.getByRole("heading", { name: "RSVP dinner", exact: true })).toBeVisible();
    await page.getByRole("button", { name: "Thêm tôi vào người tham gia" }).click();
    await expect(page.getByText("Đã thêm người tham gia. Phản hồi ban đầu là Chưa phản hồi.")).toBeVisible();
    await page.getByRole("button", { name: "Mời người được chia sẻ tham gia" }).click();
    await expect(page.getByRole("button", { name: "Mời người được chia sẻ tham gia" })).toHaveCount(0);
    const privateNameDetail = await (await page.request.get(`${origin}${path}`)).json() as {
      event: { attendees: Array<{ participant_id: string; display_name: string | null }> };
    };
    expect(privateNameDetail.event.attendees.find((attendee) => attendee.participant_id === accounts[1])?.display_name).toBeNull();
    await page.getByRole("button", { name: "Có thể", exact: true }).click();
    await expect(page.getByText("Đã lưu phản hồi của bạn.")).toBeVisible();
    await secondPage.reload();
    await secondPage.getByRole("button", { name: "Sẽ tham gia", exact: true }).click();
    await expect(secondPage.getByText("Đã lưu phản hồi của bạn.")).toBeVisible();
    await secondPage.reload();
    await expect(secondPage.getByRole("button", { name: "Sẽ tham gia", exact: true })).toHaveAttribute("aria-pressed", "true");
    const profileGrant = await db.query<{ id: string }>(
      "SELECT app_internal.issue_profile_field_grant($1,$2,$3,$4,$5,'display_name',1,true) AS id",
      [hashes[1], randomUUID(), accounts[1], space, accounts[0]],
    );
    const grantedNameDetail = await (await page.request.get(`${origin}${path}`)).json() as {
      event: { attendees: Array<{ participant_id: string; display_name: string | null }> };
    };
    expect(grantedNameDetail.event.attendees.find((attendee) => attendee.participant_id === accounts[1])?.display_name).toBe("Synthetic partner");
    const responses = await db.query("SELECT participant_id,response FROM couple_calendar.event_attendance WHERE event_id=$1", [eventId]);
    expect(responses.rows).toEqual(expect.arrayContaining([
      { participant_id: accounts[0], response: "maybe" },
      { participant_id: accounts[1], response: "going" },
    ]));
    await secondPage.getByRole("button", { name: "Không tham gia", exact: true }).click();
    await expect(secondPage.getByText("Đã lưu phản hồi của bạn.")).toBeVisible();
    await page.reload();
    await expect(page.getByRole("listitem").filter({ hasText: "Synthetic partner" })).toContainText("Không tham gia");
    await expect(page.getByRole("button", { name: "Có thể", exact: true })).toHaveAttribute("aria-pressed", "true");
    const afterDecline = await db.query("SELECT status FROM couple_calendar.events WHERE id=$1", [eventId]);
    expect(afterDecline.rows).toEqual([{ status: "confirmed" }]);
    await db.query(
      "SELECT app_internal.revoke_profile_field_grant($1,$2,$3,$4,2,true)",
      [hashes[1], randomUUID(), accounts[1], profileGrant.rows[0].id],
    );
    const revokedNameDetail = await (await page.request.get(`${origin}${path}`)).json() as {
      event: { attendees: Array<{ participant_id: string; display_name: string | null; response: string }> };
    };
    const revokedNameAttendee = revokedNameDetail.event.attendees.find((attendee) => attendee.participant_id === accounts[1]);
    expect(revokedNameAttendee).toMatchObject({ display_name: null, response: "not_going" });
    await page.reload();
    await expect(page.getByRole("listitem").filter({ hasText: "Người được mời" })).toContainText("Không tham gia");
    expect((await partner.request.post(`${origin}${path}/participants`, { headers: { origin }, data: { participantId: accounts[0], confirmed: true } })).status()).toBe(403);
    await expect(page.locator("html")).toHaveJSProperty("scrollWidth", await page.locator("html").evaluate((node) => node.clientWidth));
    await db.query("SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,1,true)", [hashes[0], randomUUID(), eventId, grant]);
    expect((await partner.request.patch(`${origin}${path}/attendance`, { headers: { origin }, data: { response: "not_going" } })).status()).toBe(403);
    await secondPage.getByRole("button", { name: "Có thể", exact: true }).click();
    await expect(secondPage.getByText("Bạn không có quyền xem sự kiện này.")).toBeVisible();
    await expect(secondPage.getByRole("heading", { name: "RSVP dinner", exact: true })).toHaveCount(0);
  } finally {
    await db.query("ROLLBACK");
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [sessions]);
    await partner.close();
    await db.end();
  }
});
