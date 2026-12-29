import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("Secret Surprise stays hidden in M05 views until reveal and follows current grant access", async ({ browser, page, context }) => {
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
  const recipientPage = await partner.newPage();
  const origin = "http://127.0.0.1:3103";
  let surpriseId = "";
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
      "SELECT app_internal.register_anniversary($1,$2,'Shared linked Anniversary','relationship','2028-05-01','Asia/Ho_Chi_Minh',true,'feb_28','elapsed') AS id",
      [hashes[0], randomUUID()],
    );
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), anniversary.rows[0].id, accounts[0], accounts[1], space]);

    const scheduled = await context.request.post(`${origin}/api/special-moments/surprises`, {
      headers: { origin },
      data: {
        commandId: randomUUID(), id: randomUUID(), recipientId: accounts[1],
        anniversaryId: anniversary.rows[0].id,
        title: "Private M08 Secret Surprise", content: "M08 protected reveal content",
        revealAt: "2099-05-01T15:30:00Z", timezone: "America/New_York", mode: "secret",
      },
    });
    expect(scheduled.status(), JSON.stringify(await scheduled.json())).toBe(201);
    surpriseId = ((await scheduled.json()) as { surprise: { id: string } }).surprise.id;
    const taskTitle="Private rehearsal";
    const goal = (await db.query("SELECT app_internal.write_bucket_list($1,$2,$3) id",[
      hashes[0],randomUUID(),{op:"goal.create",title:"Gift plan",method:"checklist"}
    ])).rows[0].id;
    await db.query("SELECT app_internal.write_bucket_list($1,$2,$3)",[
      hashes[0],randomUUID(),{op:"task.create",id:goal,version:1,title:taskTitle}
    ]);
    await db.query("SELECT app_internal.write_budget_savings($1,$2,$3)",[
      hashes[0],randomUUID(),{op:"expense.create",title:"Private ticket",currency:"VND",amount:"765432",spentOn:"2026-12-25",
        payments:[{accountId:accounts[0],amount:"765432"}],participants:[{accountId:accounts[0]}]}
    ]);
    await page.goto("/special-moments");
    await page.getByRole("button",{name:"Bất ngờ",exact:true}).click();
    const surpriseCard=page.locator("article",{hasText:"Private M08 Secret Surprise"});
    await surpriseCard.getByText("Chuẩn bị riêng").click();
    for(const [kind,label] of [["task",taskTitle],["expense","Private ticket"]]){
      await surpriseCard.getByLabel("Loại nguồn").selectOption(kind);
      await surpriseCard.getByRole("button",{name:"Tìm nguồn"}).click();
      await surpriseCard.getByRole("button",{name:"Gắn "+label}).click();
      await expect(surpriseCard.getByRole("link",{name:new RegExp(label)})).toBeVisible();
      const denied=await partner.request.get(origin+"/api/special-moments/sources?storyId="+surpriseId+"&kind="+kind);
      expect(denied.status()).toBe(403);
      expect(await denied.text()).not.toContain(label);
    }
    await expect(surpriseCard).not.toContainText("765432");
    expect((await db.query("SELECT count(*)::text AS count FROM account_platform.resource_grants WHERE resource_id=$1 AND revoked_at IS NULL", [anniversary.rows[0].id])).rows[0].count).toBe("1");

    expect((await partner.request.get(`${origin}/api/special-moments/surprises/${surpriseId}`)).status()).toBe(403);
    expect(((await (await partner.request.get(`${origin}/api/special-moments/surprises`)).json()) as { surprises: unknown[] }).surprises).toEqual([]);
    await recipientPage.goto(`/special-moments/surprises/${surpriseId}`);
    await expect(recipientPage.getByRole("heading", { name: "Khoảnh khắc hiện không khả dụng" })).toBeVisible();
    await expect(recipientPage.locator("body")).not.toContainText("Private M08 Secret Surprise");
    await expect(recipientPage.locator("body")).not.toContainText("M08 protected reveal content");
    for (const path of ["/", "/special-moments", "/account/notifications", "/calendar", "/calendar/week", "/calendar/day", "/calendar/agenda", "/calendar/upcoming"]) {
      await recipientPage.goto(path);
      await expect(recipientPage.locator("body")).not.toContainText("Private M08 Secret Surprise");
      await expect(recipientPage.locator("body")).not.toContainText("M08 protected reveal content");
      await expect(recipientPage.locator("body")).not.toContainText("2099");
      await expect(recipientPage.locator("body")).not.toContainText(taskTitle);
      await expect(recipientPage.locator("body")).not.toContainText("Private ticket");
      await expect(recipientPage.locator("body")).not.toContainText("765432");
    }
    // AC-M08-32 / AC-M08-35 / BR-M08-47 / BR-M08-60: indirect channels leak nothing before reveal.
    const noticeList = await partner.request.get(`${origin}/api/notifications/list?limit=50`);
    expect(noticeList.status()).toBe(200);
    const noticeBody = await noticeList.text();
    const noticeCount = await partner.request.get(`${origin}/api/notifications/count`);
    expect(noticeCount.status()).toBe(200);
    const historyResp = await partner.request.get(`${origin}/api/special-moments/export?history=1`);
    expect(historyResp.status()).toBe(200);
    const historyBody = await historyResp.text();
    const m08Search = await partner.request.get(`${origin}/api/special-moments/moments?search=${encodeURIComponent("Private M08 Secret Surprise")}`);
    expect(m08Search.status()).toBe(200);
    const m08SearchBody = await m08Search.text();
    expect(JSON.parse(m08SearchBody)).toEqual({ moments: [], next: null });
    for (const body of [noticeBody, historyBody, m08SearchBody]) {
      for (const secret of [surpriseId, "Private M08 Secret Surprise", "M08 protected reveal content", taskTitle, "Private ticket", "765432"]) {
        expect(body).not.toContain(secret);
      }
    }
    const calendarSearch = await partner.request.post(`${origin}/api/calendar/search`, {
      headers: { origin },
      data: { query: "Private M08 Secret Surprise", from: "2099-05-01", through: "2099-05-02" },
    });
    expect(calendarSearch.status()).toBe(200);
    const searchBody = JSON.stringify(await calendarSearch.json());
    expect(searchBody).not.toContain("Private M08 Secret Surprise");
    expect(searchBody).not.toContain("2099");

    await db.query("UPDATE special_moments.secret_surprises SET reveal_at=clock_timestamp()-interval '1 second' WHERE id=$1", [surpriseId]);
    const revealed = await partner.request.get(`${origin}/api/special-moments/surprises/${surpriseId}`);
    expect(revealed.status()).toBe(200);
    const listAfter = await partner.request.get(origin + "/api/special-moments/surprises");
    expect((await listAfter.json()).surprises).toMatchObject([{ id: surpriseId, sources: null }]);
    for (const hidden of [taskTitle, "Private ticket", "765432", goal]) {
      expect(searchBody).not.toContain(hidden);
      expect(await listAfter.text()).not.toContain(hidden);
      expect(await revealed.text()).not.toContain(hidden);
    }
    expect(await revealed.json()).toMatchObject({ surprise: {
      title: "Private M08 Secret Surprise", content: "M08 protected reveal content", opened: false,
      anniversary_date: "2028-05-01",
    } });
    await recipientPage.goto(`/special-moments/surprises/${surpriseId}`);
    await expect(recipientPage.getByRole("heading", { name: "Private M08 Secret Surprise" })).toBeVisible();
    await expect(recipientPage.getByText("M08 protected reveal content", { exact: true })).toBeVisible();
    await recipientPage.getByRole("button",{name:"Đánh dấu đã xem"}).click();
    await expect(recipientPage.getByRole("status")).toContainText("Đã xem bất ngờ.");
    const opened=await partner.request.get(origin+"/api/special-moments/surprises/"+surpriseId);
    expect((await opened.json()).surprise.opened).toBe(true);

    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND grantee_id=$2 AND revoked_at IS NULL",
      [anniversary.rows[0].id, accounts[1]]);
    const sourceRevoked = await partner.request.get(`${origin}/api/special-moments/surprises/${surpriseId}`);
    expect(sourceRevoked.status()).toBe(200);
    expect(await sourceRevoked.json()).toMatchObject({ surprise: {
      title: "Private M08 Secret Surprise", content: "M08 protected reveal content", anniversary_date: null,
    } });

    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND revoked_at IS NULL", [surpriseId]);
    const revoked = await partner.request.get(`${origin}/api/special-moments/surprises/${surpriseId}`);
    expect(revoked.status()).toBe(403);
    await recipientPage.goto(`/special-moments/surprises/${surpriseId}`);
    await expect(recipientPage.getByRole("heading", { name: "Khoảnh khắc hiện không khả dụng" })).toBeVisible();

    await page.goto("/special-moments");
    await page.getByRole("button",{name:"Bất ngờ",exact:true}).click();
    const title="Kế hoạch thử nghiệm";
    const hint="Để dành tối thứ bảy nhé";
    const inbox=async()=> (await (await partner.request.get(origin+"/api/special-moments/surprises")).json()).surprises;
    await page.getByLabel("Tên bất ngờ").fill(title);
    await expect(page.getByLabel("Trước khi tiết lộ")).toHaveValue("secret");
    await page.getByLabel("Ghi chú riêng của bạn").fill("Hidden note 321");
    await page.getByRole("button",{name:"Lưu nháp",exact:true}).click();
    const plan=page.locator("article",{hasText:title});
    await expect(plan).toContainText("Nháp");
    expect(await inbox()).toEqual([]);
    await plan.getByRole("button",{name:"Sửa kế hoạch"}).click();
    await page.getByLabel("Nội dung khi tiết lộ").fill("Protected gift");
    await page.getByLabel("Trước khi tiết lộ").selectOption("teaser");
    await page.getByLabel("Lời gợi ý công khai").fill(hint);
    await expect(page.locator("aside",{hasText:hint})).not.toContainText("Hidden note");
    await page.getByRole("button",{name:"Lưu kế hoạch"}).click();
    await expect(plan).toContainText("Đang chuẩn bị");
    expect(await inbox()).toEqual([]);
    await plan.getByRole("button",{name:"Sửa kế hoạch"}).click();
    await page.getByLabel("Thời điểm tiết lộ").fill("2099-07-01T11:00");
    await page.getByLabel("Múi giờ").fill("UTC");
    page.once("dialog",dialog=>dialog.accept());
    await page.getByRole("button",{name:"Hẹn tiết lộ"}).click();
    await expect(plan).toContainText("Đã hẹn");
    const result=await inbox();
    expect(result).toEqual([{id:expect.any(String),state:"scheduled",mode:"teaser",teaser_text:hint}]);
    const teaseUrl=origin+"/api/special-moments/surprises/"+result[0].id;
    expect((await (await partner.request.get(teaseUrl)).json()).surprise).toEqual({
      id:result[0].id,state:"scheduled",reveal_mode:"teaser",teaser_text:hint});
    page.once("dialog",dialog=>dialog.accept());
    await plan.getByRole("button",{name:"Hủy bất ngờ"}).click();
    await expect(plan).toContainText("Đã hủy");
    expect((await partner.request.get(teaseUrl)).status()).toBe(403);
    expect(await inbox()).toEqual([]);
    await plan.getByRole("button",{name:"Lưu trữ",exact:true}).click();
    await expect(plan).toHaveCount(0);
    await page.getByRole("button",{name:"Xem lưu trữ"}).click();
    await expect(plan).toContainText("Đã hủy");
  } finally {
    if (surpriseId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1 AND owner_id=$2", [surpriseId, accounts[0]]).catch(() => undefined);
    await recipientPage.close();
    await partner.close();
    await db.end();
  }
});
