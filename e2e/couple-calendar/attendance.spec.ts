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
      "SELECT app_internal.register_calendar_event($1,$2,'RSVP dinner','couple_date','A shared dinner','confirmed',true,(now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date+1,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hashes[0], randomUUID()],
    );
    const eventId = created.rows[0].id;
    const path = `/api/calendar/events/${eventId}`;
    expect((await partner.request.get(`${origin}${path}`)).status()).toBe(403);
    const invitation = randomUUID(), space = randomUUID();
    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, accounts[0], randomBytes(32).toString("hex")]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, accounts[1]]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, ...accounts]);
    await db.query("INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Synthetic owner'),($2,'Synthetic partner')", accounts);
    await db.query("COMMIT");

    await page.goto(`/calendar/events/${eventId}`);
    await page.getByText("Chuyển sang lịch chung", { exact: true }).click();
    const viewer = page.getByRole("group", { name: /Cấp quyền Người xem/ });
    await expect(viewer).toBeVisible();
    await viewer.getByRole("button").click();
    expect((await partner.request.get(origin + path)).status()).toBe(403);
    await viewer.getByRole("checkbox").check();
    await viewer.getByRole("button").click();
    await expect(page.getByText("Lịch chung · Chủ sở hữu")).toBeVisible();
    const secondPage = await partner.newPage();
    await db.query("SELECT app_internal.register_anniversary($1,$2,'Only for owner','relationship','2024-02-29','Asia/Ho_Chi_Minh',true,'feb_28','elapsed')",
      [hashes[0], randomUUID()]);
    const upcoming = origin + "/api/calendar/upcoming";
    expect((await partner.request.get(upcoming)).status()).toBe(200);
    expect((await (await partner.request.get(upcoming)).json()).anniversaries).toEqual([]);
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
    await page.goto("/calendar/upcoming");
    await expect(page.getByRole("heading", { name: "Ngày mai" })).toBeVisible();
    await expect(page.getByRole("link", { name: "RSVP dinner" })).toBeVisible();
    await page.getByRole("button", { name: "Kỷ niệm" }).click();
    await expect(page.getByText("Only for owner")).toBeVisible();
    const date = (await (await context.request.get(origin + path)).json()).event.start_date;
    const configured = await context.request.post(origin + path + "/reminders?date=" + date, {
      headers: { origin }, data: { commandId: randomUUID(), enabled: true, offsets: [15] },
    });
    expect(configured.ok()).toBe(true);
    await page.reload();
    await page.getByRole("button", { name: "Lời nhắc của tôi" }).click();
    await expect(page.getByRole("link", { name: "RSVP dinner" })).toBeVisible();
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
    await page.goto("/calendar/events/" + eventId);
    await secondPage.goto("/calendar/upcoming");
    await secondPage.getByRole("button", { name: "Lời nhắc của tôi" }).click();
    await expect(secondPage.getByText("Chưa có lời nhắc sắp tới.")).toBeVisible();
    await secondPage.getByRole("button", { name: "Lời mời chưa trả lời" }).click();
    await secondPage.getByRole("link", { name: "RSVP dinner" }).click();
    await secondPage.getByRole("button", { name: "Sẽ tham gia", exact: true }).click();
    await expect(secondPage.getByText("Đã lưu phản hồi của bạn.")).toBeVisible();
    await secondPage.reload();
    await expect(secondPage.getByRole("button", { name: "Sẽ tham gia", exact: true })).toHaveAttribute("aria-pressed", "true");
    expect((await (await partner.request.get(upcoming)).json()).events[0].pending).toBe(false);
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
    await page.getByText("Quản lý lịch chung và thu hồi quyền", { exact: true }).click();
    const revoke = page.getByRole("group").filter({ hasText: "Tôi xác nhận thu hồi" });
    await revoke.getByRole("checkbox").check();
    await revoke.getByRole("button").click();
    await expect(page.getByText("Lịch cá nhân · Chủ sở hữu")).toBeVisible();
    expect((await partner.request.patch(`${origin}${path}/attendance`, { headers: { origin }, data: { response: "not_going" } })).status()).toBe(403);
    expect((await (await partner.request.get(upcoming)).json()).events).toEqual([]);
    await secondPage.getByRole("button", { name: "Có thể", exact: true }).click();
    await expect(secondPage.getByText("Bạn không có quyền xem sự kiện này.")).toBeVisible();
    await expect(secondPage.getByRole("heading", { name: "RSVP dinner", exact: true })).toHaveCount(0);
    await page.goto("/calendar");
    await page.getByRole("button", { name: "Tạo sự kiện ngày này" }).click();
    await page.getByLabel(/Tiêu đề/).fill("Visit the museum");
    await page.getByLabel("Ngày bắt đầu", { exact: true }).fill("2029-03-14");
    await page.getByLabel("Địa điểm").fill("Bảo tàng");
    await page.getByLabel("Lịch lưu sự kiện").selectOption("shared");
    await page.getByRole("button", { name: "Lưu và chọn quyền chia sẻ" }).click();
    await expect(page.getByText("Lịch cá nhân · Chủ sở hữu")).toBeVisible();
    const link = page.url().split("#")[0];
    const query = async () => {
      const result = await partner.request.post(origin + "/api/calendar/export", {
        headers: { origin }, data: { from: "2029-03-14", through: "2029-03-14", location: "BẢO" },
      });
      expect(result.status()).toBe(200);
      return (await result.json()).events;
    };
    expect(await query()).toEqual([]);
    const editor = page.getByRole("group", { name: /Cấp quyền Người chỉnh sửa/ });
    await editor.getByRole("checkbox").check();
    await editor.getByRole("button").click();
    await expect(page.getByText("Lịch chung · Chủ sở hữu")).toBeVisible();
    const [before] = await query();
    expect(before.location).toBe("Bảo tàng");
    await secondPage.goto(link);
    await expect(secondPage.getByText("Lịch chung · Người chỉnh sửa")).toBeVisible();
    await secondPage.getByRole("button", { name: "Chỉnh sửa sự kiện" }).click();
    await expect(secondPage.getByLabel("Trạng thái").locator("option[value=completed]")).toHaveCount(0);
    await secondPage.getByLabel("Địa điểm").fill("Bảo tàng mới");
    await secondPage.getByLabel("Trạng thái").selectOption("confirmed");
    await secondPage.getByLabel("Danh mục").selectOption("trip");
    await secondPage.getByRole("button", { name: "Lưu thay đổi" }).click();
    await expect(secondPage.getByText("Đã cập nhật sự kiện.")).toBeVisible();
    expect(await query()).toMatchObject([{ id: before.id, status: "confirmed", category: "trip", location: "Bảo tàng mới" }]);
    await revoke.getByRole("checkbox").check();
    await revoke.getByRole("button").click();
    await expect(page.getByText("Lịch cá nhân · Chủ sở hữu")).toBeVisible();
    expect(await query()).toEqual([]);
    await page.getByRole("button", { name: "Chỉnh sửa sự kiện" }).click();
    await page.getByLabel("Trạng thái").selectOption("completed");
    page.once("dialog", (dialog) => dialog.accept());
    await page.getByRole("button", { name: "Lưu thay đổi" }).click();
    await expect(page.getByText("Chuyến đi · Đã hoàn thành")).toBeVisible();
  } finally {
    await db.query("ROLLBACK");
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [sessions]);
    await partner.close();
    await db.end();
  }
});
