import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import { moveClock } from "./clock";

test("Special Moments workspace supports shared moments, letters, sealed capsule and D35 explicit reconnect", async ({ browser, page, context }) => {
  test.setTimeout(150000);
  const db = new Pool({
    host: "127.0.0.1", port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 2,
  });
  const accounts = [randomUUID(), randomUUID()];
  const sessions = [randomUUID(), randomUUID()];
  const tokens = accounts.map(() => randomBytes(32).toString("base64url"));
  const hashes = tokens.map((token) => createHash("sha256").update(token).digest("hex"));
  const partner = await browser.newContext({ viewport: page.viewportSize()!, baseURL: "http://127.0.0.1:3103" });
  const partnerPage = await partner.newPage();
  const origin = "http://127.0.0.1:3103";
  const suffix = randomUUID().slice(0, 8);
  const momentTitle = `Khoảnh khắc E2E ${suffix}`;
  const collectionTitle = `Bộ sưu tập E2E ${suffix}`;
  const milestoneTitle = `Dấu mốc E2E ${suffix}`;
  const letterTitle = `Thư E2E ${suffix}`;
  const letterBody = `Nội dung thư riêng tư ${suffix}`;
  const capsuleTitle = `Hộp thời gian E2E ${suffix}`;
  const capsuleItem = `Ghi chú tương lai ${suffix}`;
  const invitation = randomUUID(), space = randomUUID();
  let capsuleId = "";
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", accounts);
    for (let index = 0; index < 2; index++) {
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
        [sessions[index], accounts[index], hashes[index]]);
      await [context, partner][index].addCookies([{
        name: "ourspace_session", value: `${sessions[index]}:${tokens[index]}`, url: origin,
        httpOnly: true, sameSite: "Lax",
      }]);
    }
    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [invitation, accounts[0], randomBytes(32).toString("hex")]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [invitation, accounts[1]]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, ...accounts]);
    await db.query("COMMIT");

    // Shared Moment + perspective from both accounts.
    await page.goto("/special-moments");
    await expect(page.getByRole("heading", { name: "Khoảnh khắc của chúng mình" })).toBeVisible();
    await expect(page.getByRole("navigation", { name: "Mục Special Moments" })).toBeVisible();
    await page.getByLabel("Tiêu đề").fill(momentTitle);
    await page.getByLabel("Nội dung").fill("Một kỷ niệm dùng chung trong E2E.");
    await page.getByLabel("Chia sẻ với người ấy").check();
    await page.getByRole("button", { name: "Lưu khoảnh khắc" }).click();
    await expect(page.getByRole("status")).toContainText("Đã lưu khoảnh khắc.");
    await expect(page.locator("article", { hasText: momentTitle }).first()).toBeVisible();
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);

    await partnerPage.goto("/special-moments");
    const partnerMoment = partnerPage.locator("article", { hasText: momentTitle }).first();
    await expect(partnerMoment).toBeVisible();
    await partnerMoment.getByRole("button", { name: "Góc nhìn" }).click();
    await partnerMoment.getByLabel("Góc nhìn của tôi").fill("Cảm nhận của người ấy.");
    await partnerMoment.getByRole("button", { name: "Lưu góc nhìn" }).click();
    await expect(partnerMoment.getByText("Góc nhìn (1)")).toBeVisible();
    await expect(partnerMoment.getByText("Cảm nhận của người ấy.")).toBeVisible();

    await page.reload();
    const authorMoment = page.locator("article", { hasText: momentTitle }).first();
    await authorMoment.getByRole("button", { name: "Góc nhìn" }).click();
    await expect(authorMoment.getByText("Cảm nhận của người ấy.")).toBeVisible();
    const momentId = (await db.query<{ id: string }>("SELECT id FROM special_moments.moments WHERE owner_id=$1 AND title=$2",
      [accounts[0], momentTitle])).rows[0].id;

    // Collection membership only shows moments the viewer can read.
    await page.getByRole("button", { name: "Bộ sưu tập" }).click();
    await page.getByLabel("Tên").fill(collectionTitle);
    await page.getByLabel("Mô tả").fill("Những chuyến đi của hai đứa.");
    await page.getByLabel("Chia sẻ", { exact: true }).check();
    await page.getByRole("button", { name: "Tạo bộ sưu tập" }).click();
    const collectionArticle = page.locator("article", { hasText: collectionTitle }).first();
    await expect(collectionArticle).toBeVisible();
    await collectionArticle.getByRole("button", { name: "Xem" }).click();
    await collectionArticle.getByLabel("Chọn khoảnh khắc").selectOption(momentId);
    await collectionArticle.getByRole("button", { name: "Thêm", exact: true }).click();
    await expect(collectionArticle.locator("p", { hasText: momentTitle })).toBeVisible();

    await page.getByRole("button", { name: "Dấu mốc" }).click();
    await page.getByLabel("Tên", { exact: true }).fill(milestoneTitle);
    await page.getByLabel("Chia sẻ", { exact: true }).check();
    await page.getByRole("button", { name: "Lưu dấu mốc" }).click();
    await expect(page.getByRole("status")).toContainText("Đã lưu dấu mốc.");
    await expect(page.locator("article", { hasText: milestoneTitle }).first()).toBeVisible();

    // Scheduled Letter stays unread until delivery, then recipient opens it.
    await page.getByRole("button", { name: "Thư tình" }).click();
    await page.getByLabel("Tiêu đề").fill(letterTitle);
    await page.getByLabel("Nội dung").fill(letterBody);
    await page.getByRole("button", { name: "Lưu nháp" }).click();
    const draftArticle = page.locator("article", { hasText: letterTitle }).first();
    await expect(draftArticle).toBeVisible();
    await draftArticle.getByRole("button", { name: "Sửa nháp" }).click();
    await page.getByLabel("Người nhận thư").selectOption(accounts[1]);
    await page.getByLabel("Múi giờ gửi").fill("America/New_York");
    await page.getByLabel("Ngày giờ gửi").fill("2030-03-10T02:15");
    await expect(page.getByRole("button", { name: "Lên lịch", exact: true })).toBeDisabled();
    await page.getByLabel("Ngày giờ gửi").fill("2030-11-03T01:15");
    await page.getByLabel(/Chọn độ lệch UTC/).selectOption("-300");
    await page.getByLabel("Múi giờ gửi").fill("UTC");
    await page.getByLabel("Ngày giờ gửi").fill(new Date(Date.now()+3600000).toISOString().slice(0,16));
    page.once("dialog", dialog => dialog.accept());
    await page.getByRole("button", { name: "Lên lịch", exact: true }).click();
    await expect(page.getByRole("status")).toContainText("Đã lên lịch gửi thư.");
    page.once("dialog", dialog => dialog.accept());
    await draftArticle.getByRole("button",{name:"Chuyển về nháp"}).click();
    await expect(page.getByRole("status")).toContainText("Đã dừng lịch cũ");
    await draftArticle.getByRole("button",{name:"Sửa nháp"}).click();
    await page.getByText("Thêm chữ ký vào nội dung",{exact:true}).click();
    await page.getByLabel("Chữ ký",{exact:true}).fill("A");
    await page.getByRole("button",{name:"Chèn chữ ký"}).click();
    await expect(page.getByLabel("Nội dung")).toHaveValue(letterBody+"\n\nA");
    await page.getByRole("button",{name:"Lưu thay đổi"}).click();
    await expect(page.getByRole("status")).toContainText("Đã cập nhật thư");
    await draftArticle.getByRole("button",{name:"Sửa nháp"}).click();
    await page.getByLabel("Người nhận thư").selectOption(accounts[1]);
    await page.getByLabel("Múi giờ gửi").fill("UTC");
    await page.getByLabel("Ngày giờ gửi").fill(new Date(Date.now()+5400000).toISOString().slice(0,16));
    page.once("dialog", dialog => dialog.accept());
    await page.getByRole("button", { name: "Lên lịch", exact: true }).click();
    await expect(page.getByRole("status")).toContainText("Đã lên lịch gửi thư.");
    const pendingLetters = await partner.request.get(`${origin}/api/special-moments/letters`);
    expect(pendingLetters.status()).toBe(200);
    expect(JSON.stringify(await pendingLetters.json())).not.toContain(letterTitle);
    expect(JSON.stringify(await pendingLetters.json())).not.toContain(letterBody);
    const letterId = (await db.query<{ id: string }>("SELECT id FROM special_moments.love_letters WHERE author_id=$1 AND title=$2",
      [accounts[0], letterTitle])).rows[0].id;
    const mail = origin + "/api/special-moments/letters";
    const early = await partner.request.post(mail, {headers:{origin}, data:{action:"open",id:letterId,commandId:randomUUID()}});
    expect(early.status()).toBe(403);
    expect(await early.text()).not.toContain(letterTitle);
    const direct = await partner.newPage();
    await direct.goto("/special-moments/letters/" + letterId);
    await direct.getByRole("button", {name:"Mở thư"}).click();
    await expect(direct.getByRole("main").getByRole("alert")).toContainText("Không thể mở");
    await expect(direct.getByRole("main")).not.toContainText(letterTitle);
    await expect(direct.getByRole("main")).not.toContainText(letterBody);
    await moveClock(db,"after");
    const processed = await context.request.post(`${origin}/api/special-moments/letters`, { headers: { origin }, data: { action: "process" } });
    await moveClock(db,"reset");
    expect(processed.status()).toBe(200);
    await partnerPage.reload();
    await partnerPage.getByRole("button", { name: "Thư tình" }).click();
    const deliveredArticle = partnerPage.locator("article", { hasText: letterTitle }).first();
    await expect(deliveredArticle).toBeVisible();
    await partnerPage.getByLabel("Lọc hộp thư").selectOption("unread");
    await deliveredArticle.getByRole("button", { name: "Mở thư" }).click();
    await expect(partnerPage.getByRole("status")).toContainText("Đã mở thư.");
    await expect(deliveredArticle.getByText(letterBody+"\n\nA", { exact: true })).toBeVisible();
    await direct.reload();
    await direct.getByRole("button", {name:"Mở thư"}).click();
    await expect(direct.getByText(letterBody+"\n\nA",{exact:true})).toBeVisible();
    await direct.close();
    await expect(partnerPage.getByLabel("Lọc hộp thư")).toHaveValue("recipient");
    await expect(deliveredArticle.getByText(letterBody+"\n\nA",{exact:true})).toBeVisible();
    await deliveredArticle.getByRole("button", {name:"Lưu trữ"}).click();
    await expect(deliveredArticle).toHaveCount(0);
    await partnerPage.getByRole("button", {name:"Xem thư lưu trữ"}).click();
    await expect(deliveredArticle).toContainText("Đã mở");
    await page.reload();
    await page.getByRole("button", { name: "Thư tình" }).click();
    await expect(draftArticle).not.toContainText("Đã mở");
    await draftArticle.getByRole("button", { name: "Viết thư đính chính" }).click();
    const correction = "Đính chính " + suffix;
    await page.getByLabel("Tiêu đề").fill(correction);
    await page.getByLabel("Nội dung").fill("Bản đính chính riêng");
    await page.getByRole("button", {name:"Lưu nháp"}).click();
    const nextLetter=page.locator("article",{hasText:correction});
    await nextLetter.getByRole("button",{name:"Sửa nháp"}).click();
    await page.getByLabel("Người nhận thư").selectOption(accounts[1]);
    const ids:string[]=[];
    await page.route(mail, async route=>{
      if(route.request().method()!=="POST") return route.continue();
      ids.push(route.request().postDataJSON().commandId);
      if(ids.length>1) return route.continue();
      const response=await route.fetch();
      expect(response.status()).toBe(200);
      await route.abort("connectionreset");
    });
    const send=page.getByRole("button",{name:"Gửi ngay"});
    page.once("dialog", dialog=>dialog.accept());
    await send.click();
    await expect(page.getByRole("main").getByRole("alert")).toContainText("Chưa xác nhận");
    page.once("dialog", dialog=>dialog.accept());
    await send.click();
    await expect(page.getByRole("status")).toContainText("Đã trao thư.");
    expect(ids).toHaveLength(2);
    expect(ids[0]).toBe(ids[1]);
    await page.unroute(mail);
    const letterInbox=(await (await partner.request.get(mail)).json()).letters;
    expect(letterInbox).toContainEqual(expect.objectContaining({previous_id:letterId,opened_at:null,body:null,title:correction}));
    expect(letterInbox).toHaveLength(2);
    expect((await db.query("SELECT count(*)::int AS n FROM app_internal.audit_events WHERE action='letter.deliver' AND resource_id IN (SELECT id FROM special_moments.love_letters WHERE previous_id=$1)", [letterId])).rows[0].n).toBe(1);

    // Capsule builder: draft, item, recipients, confirm, seal snapshot.
    const unlockAt = new Date(Date.now() + 3600000).toISOString();
    await page.getByRole("button", { name: "Hộp thời gian" }).click();
    await page.getByLabel("Tiêu đề").fill(capsuleTitle);
    await page.getByRole("button", { name: "Tạo bản nháp" }).click();
    const capsuleCard = page.locator("article", { hasText: capsuleTitle }).first();
    await expect(capsuleCard).toBeVisible();
    await capsuleCard.getByRole("button", { name: "Quản lý" }).click();
    await expect(page.getByRole("button",{name:"Niêm phong"})).toBeDisabled();
    await page.getByRole("button",{name:"Sửa tiêu đề và giờ mở"}).click();
    await page.getByLabel("Múi giờ",{exact:true}).fill("America/New_York");
    await page.getByLabel("Mở lúc").fill("2099-03-08T02:30");
    await expect(page.getByRole("button",{name:"Lưu thay đổi"})).toBeDisabled();
    await page.getByLabel("Mở lúc").fill("2099-11-01T01:30");
    await expect(page.getByLabel(/Giờ này lặp/)).toBeVisible();
    await expect(page.getByRole("button",{name:"Lưu thay đổi"})).toBeDisabled();
    await page.getByLabel("Múi giờ",{exact:true}).fill("UTC");
    await page.getByLabel("Mở lúc").fill(unlockAt.slice(0,16));
    await page.getByLabel("Trước giờ mở").selectOption("countdown");
    await page.getByRole("button",{name:"Lưu thay đổi"}).click();
    await expect(page.getByRole("status")).toContainText("Đã cập nhật bản nháp.");
    await page.getByLabel("Nội dung mục hộp thời gian").fill(capsuleItem);
    await page.getByRole("button", { name: "Thêm mục", exact: true }).click();
    await expect(page.getByText(capsuleItem, { exact: true })).toBeVisible();
    await page.getByRole("button",{name:"Đêm sao",exact:true}).click();
    await expect(page.getByRole("status")).toContainText("Đã đổi bìa.");
    const firstNote="Open me first "+suffix;
    await page.getByLabel("Nội dung mục hộp thời gian").fill(firstNote);
    await page.getByRole("button", {name:"Thêm mục",exact:true}).click();
    await page.getByRole("button",{name:"Chuyển mục 2 lên"}).click();
    await expect(page.getByRole("status")).toContainText("Đã đổi thứ tự.");
    await page.getByRole("checkbox",{name:"Tôi",exact:true}).check();
    await page.getByRole("checkbox",{name:"Người ấy",exact:true}).check();
    await page.getByRole("button", { name: /Đặt người nhận/ }).click();
    await expect(page.getByRole("status")).toContainText("Đã đặt người nhận.");
    await expect(page.getByRole("button", {name:"Xác nhận phiên bản"})).toBeDisabled();
    await page.getByRole("button",{name:"Xem lại trước khi ký"}).click();
    const summary=page.getByRole("region",{name:"Nội dung đã lưu"});
    await expect(summary).toContainText("Bìa Đêm sao");
    await expect(summary.getByRole("listitem")).toHaveText([firstNote,capsuleItem]);
    await page.getByRole("button", { name: "Xác nhận phiên bản" }).click();
    await expect(page.getByRole("status")).toContainText("Đã xác nhận phiên bản hiện tại.");
    await page.getByLabel(/Tôi hiểu rằng/).check();
    const builder = origin+"/api/special-moments/capsule-builder";
    const seals:string[]=[];
    await page.route(builder,async route=>{
      const request=route.request();
      if(request.method()!=="POST" || request.postDataJSON().action!=="seal") return route.continue();
      seals.push(request.postDataJSON().commandId);
      if(seals.length>1) return route.continue();
      const sealed=await route.fetch();
      expect(sealed.ok(),await sealed.text()).toBeTruthy();
      await route.abort("connectionreset");
    });
    await page.getByRole("button", { name: "Niêm phong" }).click();
    await expect(page.getByRole("main").getByRole("alert")).toContainText("Chưa xác nhận được kết quả");
    await page.getByRole("button", { name: "Niêm phong" }).click();
    await expect(page.getByRole("status")).toContainText("Đã niêm phong hộp thời gian.");
    await expect(page.getByRole("heading", { name: new RegExp(`${capsuleTitle}.*sealed`) })).toBeVisible();
    expect(seals).toHaveLength(2);
    expect(seals[1]).toBe(seals[0]);
    await page.unroute(builder);
    capsuleId = (await db.query<{ id: string }>("SELECT id FROM special_moments.time_capsules WHERE owner_id=$1 AND title=$2",
      [accounts[0], capsuleTitle])).rows[0].id;
    expect((await db.query("SELECT count(*)::int AS count FROM special_moments.time_capsule_snapshots WHERE capsule_id=$1 AND length(sha256)=64",
      [capsuleId])).rows[0].count).toBe(1);
    expect((await (await partner.request.get(`${origin}/api/special-moments/capsules`)).json())).toEqual({ capsules: [] });

    const inbox=builder+"?inbox=1";
    const inboxBefore=await partner.request.get(inbox);
    expect(inboxBefore.headers()["cache-control"]).toContain("no-store");
    const countdown=(await inboxBefore.json()).cards;
    expect(countdown).toHaveLength(1);
    expect(Object.keys(countdown[0]).sort()).toEqual(["seconds","status","unlock_at"]);
    expect(countdown[0].status).toBe("countdown");
    expect(countdown[0].seconds).toBeGreaterThan(0);
    await partnerPage.clock.setFixedTime(new Date("2100-01-01T00:00:00Z"));
    const gallery=async()=>{
      await partnerPage.goto("/special-moments");
      await partnerPage.getByRole("button",{name:"Hộp thời gian",exact:true}).click();
      await partnerPage.getByRole("button",{name:"Đã nhận",exact:true}).press("Enter");
    };
    await gallery();
    await expect(partnerPage.getByRole("heading",{name:"Hộp đang đếm ngược"})).toBeVisible();
    await expect(partnerPage.getByText(/^Còn .*:/)).toBeVisible();
    await expect(partnerPage.getByText(capsuleTitle,{exact:true})).toHaveCount(0);
    await expect(partnerPage.locator('a[href*="/special-moments/capsules/"]')).toHaveCount(0);
    const notices=async()=>{
      const response=await partner.request.get(origin+"/api/notifications/list?limit=50");
      expect(response.status()).toBe(200);
      return (await response.json()).notifications.filter((row:{source_id:string})=>row.source_id===capsuleId);
    };
    const notify=()=>db.query("SELECT app_internal.m08_capsule_notices()");
    await notify();
    expect(await notices()).toEqual([]);
    // D35: a new pair and explicit approval are required to resume this solo draft.
    await db.query("UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id=$1", [space]);
    await db.query("INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ($1,$2)", [space, accounts[0]]);
    await db.query("UPDATE account_platform.couple_spaces SET state='frozen' WHERE id=$1", [space]);
    await moveClock(db, "after");
    await notify();
    expect(await notices()).toEqual([]);
    expect((await (await partner.request.get(`${origin}/api/special-moments/capsules`)).json())).toEqual({ capsules: [] });
    expect(await (await partner.request.get(inbox)).json()).toEqual({cards:[]});
    await partnerPage.getByRole("button",{name:"Kiểm tra lại",exact:true}).click();
    await expect(partnerPage.getByText("Chưa có hộp nào trong mục này.")).toBeVisible();
    await partnerPage.goto(`/special-moments/capsules/${capsuleId}`);
    await expect(partnerPage.getByRole("heading", { name: "Khoảnh khắc hiện không khả dụng" })).toBeVisible();

    // The M10 pairing creates a fresh Space. It grants no M08 entitlement.
    const nextSpace = randomUUID(), nextInvitation = randomUUID();
    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [nextInvitation, accounts[0], randomBytes(32).toString("hex")]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [nextInvitation, accounts[1]]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [nextInvitation]);
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [nextSpace, nextInvitation]);
    await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [nextSpace, ...accounts]);
    await db.query("COMMIT");
    const reconnect = origin + "/api/special-moments/reconnect";
    expect((await (await partner.request.get(reconnect)).json()).pending).toEqual([]);
    expect(await (await partner.request.get(origin + "/api/special-moments/capsules")).json()).toEqual({ capsules: [] });
    const pending = (await (await context.request.get(reconnect)).json()).pending;
    expect(pending).toMatchObject([{ id: capsuleId, target_space: nextSpace, confirmed: false }]);
    const consent = {
      action: "consent", commandId: randomUUID(), id: capsuleId,
      revision: Number(pending[0].revision), spaceId: nextSpace, confirmed: true,
    };
    const forbidden = await partner.request.post(reconnect, {
      headers: { origin }, data: consent,
    });
    expect(forbidden.status()).toBe(403);
    expect((await (await partner.request.get(origin + "/api/special-moments/capsules")).json()).capsules).toHaveLength(0);
    await notify();
    expect(await notices()).toEqual([]);
    const accepted = await context.request.post(reconnect, { headers: { origin }, data: consent });
    expect(accepted.status(), await accepted.text()).toBe(200);
    expect(await accepted.json()).toMatchObject({ reconnect: { recorded: true, resumed: true } });
    expect((await db.query("SELECT state FROM account_platform.couple_spaces WHERE id=$1", [space])).rows[0].state).toBe("frozen");
    expect(await (await partner.request.get(`${origin}/api/special-moments/capsules`)).json()).toEqual({
      capsules: [{ id: capsuleId, anniversary_id: null, opened: false }],
    });

    await notify();
    await notify();
    const deliveredNotices=await notices();
    expect(deliveredNotices).toHaveLength(1);
    expect(deliveredNotices[0]).toMatchObject({notification_type:"m08_capsule_ready",space_id:nextSpace,
      link_href:"/special-moments/capsules/"+capsuleId});
    expect(JSON.stringify(deliveredNotices)).not.toContain(capsuleItem);
    expect(JSON.stringify(deliveredNotices)).not.toContain(capsuleTitle);
    await partnerPage.goto("/account/notifications");
    await expect(partnerPage.getByText("Có hộp thời gian đến hẹn",{exact:true})).toBeVisible();
    await partnerPage
      .locator("li", { hasText: "Có hộp thời gian đến hẹn" })
      .getByRole("button", { name: "Mở", exact: true })
      .click();
    await expect(partnerPage).toHaveURL(`/special-moments/capsules/${capsuleId}`);
    await expect(partnerPage.getByRole("button", { name: "Mở hộp thời gian" })).toBeVisible();
    expect((await (await partner.request.get(origin+"/api/special-moments/capsules/"+capsuleId)).json()).capsule.opened).toBe(false);
    const openingUrl=origin+"/api/special-moments/capsules/"+capsuleId;
    const isOpened=async()=> (await (await partner.request.get(openingUrl)).json()).capsule.opened;
    // BR-M08-46 / EX-M08-50: a 503 state-load failure fails closed and never unlocks or marks Opened.
    await partnerPage.route(openingUrl, async route => {
      if (route.request().method() !== "GET") return route.continue();
      return route.fulfill({ status: 503, contentType: "application/json", body: JSON.stringify({ error: "unavailable" }) });
    });
    await partnerPage.reload();
    await expect(partnerPage.getByRole("heading", { name: "Chưa tải được nội dung" })).toBeVisible();
    await expect(partnerPage.getByRole("button", { name: "Mở hộp thời gian" })).toHaveCount(0);
    await expect(partnerPage.getByText(capsuleItem, { exact: true })).toHaveCount(0);
    expect(await isOpened()).toBe(false);
    await partnerPage.unroute(openingUrl);
    await partnerPage.getByRole("button", { name: "Thử tải lại" }).click();
    await expect(partnerPage.getByRole("button", { name: "Mở hộp thời gian" })).toBeVisible();
    for(const interrupted of ["prepare","open"]){
      await partnerPage.route(openingUrl,async route=>{
        if(route.request().method()!=="POST"||route.request().postDataJSON().action!==interrupted)
          return route.continue();
        const result=await route.fetch();
        expect(result.ok(),await result.text()).toBeTruthy();
        await route.abort("connectionreset");
      });
      await partnerPage.getByRole("button", { name: "Mở hộp thời gian" }).click();
      await expect(partnerPage.getByRole("heading",{name:"Chưa tải được nội dung"})).toBeVisible();
      await expect(partnerPage.getByText(capsuleItem,{exact:true})).toHaveCount(0);
      expect(await isOpened()).toBe(interrupted==="open");
      await partnerPage.unroute(openingUrl);
      await partnerPage.getByRole("button",{name:"Thử tải lại"}).click();
    }
    await partnerPage.getByRole("button", { name: "Mở hộp thời gian" }).click();
    await expect(partnerPage.getByRole("heading", { name: capsuleTitle })).toBeVisible();
    await expect(partnerPage.getByText(capsuleItem, { exact: true })).toBeVisible();
    expect(await (await partner.request.get(`${origin}/api/special-moments/capsules`)).json()).toEqual({
      capsules: [{ id: capsuleId, anniversary_id: null, opened: true }],
    });
    expect(await (await context.request.get(`${origin}/api/special-moments/capsules`)).json()).toEqual({
      capsules: [{ id: capsuleId, anniversary_id: null, opened: false }],
    });
    const authorOpen = await context.request.post(`${origin}/api/special-moments/capsules/${capsuleId}`, {
      headers: { origin }, data: { action: "open", confirmed: true },
    });
    expect(authorOpen.status()).toBe(200);
    expect(await authorOpen.json()).toMatchObject({ opened: true, title: capsuleTitle, items: [{ text: firstNote }, { text: capsuleItem }] });
    const replayOpen = await partner.request.post(`${origin}/api/special-moments/capsules/${capsuleId}`, {
      headers: { origin }, data: { action: "open", confirmed: true },
    });
    expect(replayOpen.status()).toBe(200);
    expect(await replayOpen.json()).toMatchObject({ opened: true, title: capsuleTitle });
    expect((await db.query("SELECT count(*)::int AS count FROM app_internal.audit_events WHERE action='capsule.open' AND resource_id=$1",
      [capsuleId])).rows[0].count).toBe(2);

    await gallery();
    await partnerPage.getByRole("button",{name:"Đã mở",exact:true}).click();
    await expect(partnerPage.getByRole("heading",{name:capsuleTitle})).toBeVisible();
    await partnerPage.getByRole("button",{name:"Lưu trữ cho riêng tôi"}).click();
    await expect(partnerPage.getByText("Chưa có hộp nào trong mục này.")).toBeVisible();
    await partnerPage.getByRole("button",{name:"Đã lưu trữ",exact:true}).click();
    await expect(partnerPage.getByRole("link",{name:"Xem lại hộp"})).toHaveAttribute("href","/special-moments/capsules/"+capsuleId);
    expect((await (await context.request.get(inbox)).json()).cards).toMatchObject([{id:capsuleId,status:"opened"}]);

    // Trash/Restore and Export/Backup workspace panels.
    await page.reload();
    await page.getByRole("button", { name: "Khoảnh khắc", exact: true }).click();
    const trashMoment = page.locator("article", { hasText: momentTitle }).first();
    await trashMoment.getByRole("button", { name: "Xóa", exact: true }).click();
    await expect(page.getByRole("status")).toContainText("Đã chuyển vào thùng rác.");
    await expect(page.locator("article", { hasText: momentTitle })).toHaveCount(0);
    await page.getByRole("button", { name: "Thùng rác" }).click();
    const trashed = page.locator("article", { hasText: momentTitle }).first();
    await expect(trashed).toBeVisible();
    await trashed.getByRole("button", { name: "Khôi phục" }).click();
    await expect(page.getByRole("status")).toContainText("Đã khôi phục.");
    await page.getByRole("button", { name: "Khoảnh khắc", exact: true }).click();
    await expect(page.locator("article", { hasText: momentTitle }).first()).toBeVisible();

    await page.getByRole("button", { name: "Xuất / Sao lưu" }).click();
    await page.getByRole("button", { name: "Tạo bản xuất" }).click();
    await expect(page.getByRole("status")).toContainText("Đã tạo bản xuất.");
    const exportCard = page.locator("div.rounded", { hasText: "personal" }).first();
    await exportCard.getByRole("button", { name: "Xem" }).click();
    await expect(page.locator("pre")).toContainText(momentTitle);
    await expect(page.locator("pre")).toContainText(capsuleItem);
    const downloaded=page.waitForEvent("download");
    await exportCard.getByRole("button",{name:"Tải JSON"}).click();
    const file=await downloaded;
    expect(file.suggestedFilename()).toBe("ourspace-moments.json");
    const parts:Buffer[]=[];
    for await (const part of await file.createReadStream()) parts.push(part);
    const archive=JSON.parse(Buffer.concat(parts).toString("utf8"));
    expect(archive.capsules).toMatchObject([{title:capsuleTitle}]);
    expect(JSON.stringify(archive)).toContain(momentTitle);
    await file.delete();
    await page.getByRole("button",{name:"Xem lịch sử cá nhân"}).click();
    const history=page.getByRole("region",{name:"Lịch sử cá nhân"});
    await expect(history.getByText("Tạo bản xuất",{exact:true})).toBeVisible();
    await expect(history).not.toContainText(capsuleTitle);
    await expect(history).not.toContainText(momentTitle);
    await expect(history).not.toContainText(capsuleId);
    await page.getByRole("button", { name: "Tạo bản sao lưu" }).click();
    await expect(page.getByRole("status")).toContainText("Đã tạo bản sao lưu.");
    await page.getByRole("button", { name: "Khôi phục" }).first().click();
    await expect(page.getByRole("status")).toContainText("Không có mục nào đủ điều kiện khôi phục.");
  } finally {
    await moveClock(db, "reset").catch(() => {});
    await partnerPage.close().catch(() => {});
    await partner.close().catch(() => {});
    await db.end().catch(() => {});
  }
});
