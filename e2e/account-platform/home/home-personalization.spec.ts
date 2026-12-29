import { test, expect } from "@playwright/test";
import { randomUUID, randomBytes, createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("Home personalization persists per account, filters ACL/secrets, and links couple profile safely", async ({
  page,
  context,
  browser,
}) => {
  const owner = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const a = randomUUID(),
    b = randomUUID(),
    sessA = randomUUID(),
    sessB = randomUUID(),
    tokA = randomBytes(32).toString("base64url"),
    tokB = randomBytes(32).toString("base64url");
  const inv = randomUUID(),
    space = randomUUID();
  const evShared = randomUUID(),
    evPriv = randomUUID(),
    momentSecret = randomUUID(),
    diaryShared = randomUUID(),
    grantEv = randomUUID(),
    grantDiary = randomUUID(),
    anniv = randomUUID(),
    grantAnniv = randomUUID();

  try {
    await owner.query("BEGIN");
    await owner.query(
      "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')",
      [a, b],
    );
    await owner.query(
      "INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Home User A'),($2,'Home User B')",
      [a, b],
    );
    await owner.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [
        sessA,
        a,
        createHash("sha256").update(tokA).digest("hex"),
        sessB,
        b,
        createHash("sha256").update(tokB).digest("hex"),
      ],
    );
    await owner.query(
      "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [inv, a, createHash("sha256").update(randomUUID()).digest("hex")],
    );
    await owner.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [inv, b],
    );
    await owner.query(
      "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
      [inv],
    );
    await owner.query(
      "INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)",
      [space, inv],
    );
    await owner.query(
      "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
      [space, a, b],
    );
    await owner.query(
      `INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES
        ($1,'M05','event',$5,'standard'),
        ($2,'M05','event',$5,'standard'),
        ($3,'M08','moment',$5,'conditional'),
        ($4,'M01','diary_entry',$5,'standard'),
        ($6,'M05','anniversary',$5,'standard')`,
      [evShared, evPriv, momentSecret, diaryShared, a, anniv],
    );
    await owner.query(
      `INSERT INTO couple_calendar.events(id,owner_id,title,category,status,is_all_day,start_date)
       VALUES ($1,$3,'Buổi hẹn chung','couple_date','confirmed',true,current_date + 2),
              ($2,$3,'Sự kiện riêng A','personal','confirmed',true,current_date + 1)`,
      [evShared, evPriv, a],
    );
    await owner.query(
      `INSERT INTO special_moments.moments(id,owner_id,space_id,title,body,occurred_on,state)
       VALUES ($1,$2,$3,'Bí mật tuyệt đối','hidden',current_date,'published')`,
      [momentSecret, a, space],
    );
    await owner.query(
      `INSERT INTO photobooks.diary_entries(id,owner_id,event_date,title,body,status,published_at)
       VALUES ($1,$2,current_date,'Nhật ký chung Home','ok','published',clock_timestamp())`,
      [diaryShared, a],
    );
    await owner.query(
      `INSERT INTO couple_calendar.anniversaries(id,owner_id,name,anniversary_type,original_date,reference_timezone,yearly,feb_29_policy,counter_mode)
       VALUES ($1,$2,'Ngày 29/02','custom',DATE '2024-02-29','Asia/Ho_Chi_Minh',true,'feb_28','elapsed')`,
      [anniv, a],
    );
    await owner.query(
      `INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
       VALUES ($1,$2,$4,$5,$6,'viewer'),($3,$7,$4,$5,$6,'viewer')`,
      [grantEv, evShared, grantDiary, a, b, space, diaryShared],
    );
    await owner.query("COMMIT");

    // 1. User A links anniversary on Couple Profile & verifies live display on Home
    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${sessA}:${tokA}`,
        url: "http://127.0.0.1:3102",
        httpOnly: true,
        sameSite: "Strict",
      },
    ]);
    await page.goto("/account/couple");
    await page.getByLabel("Mã ngày kỷ niệm M05 (UUID)").fill(anniv);
    await page
      .getByRole("button", { name: "Lưu liên kết hồ sơ chung" })
      .click();
    await expect(
      page.getByText("Đã cập nhật liên kết ảnh bìa và kỷ niệm."),
    ).toBeVisible();
    await expect(page.getByText("Ngày 29/02")).toBeVisible();

    await page.goto("/");
    await expect(page.getByText("Buổi hẹn chung")).toBeVisible();
    await expect(page.getByText("Sự kiện riêng A")).toBeVisible();
    await expect(page.getByText("Bí mật tuyệt đối")).toHaveCount(0);
    await expect(page.getByText("29/02/2024")).toBeVisible();

    // 2. Customize Home layout for A via UI controls: disable recent_memories, move upcoming_events up
    await page.getByRole("button", { name: "Tùy chỉnh trang chủ" }).click();
    await page.getByRole("checkbox", { name: "Kỷ niệm gần đây" }).uncheck();
    await page.getByRole("button", { name: "Đưa Sự kiện sắp tới lên" }).click();
    await page.getByRole("button", { name: "Lưu tùy chỉnh" }).click();
    await expect(
      page.getByText("Đã lưu tùy chỉnh trang chủ."),
    ).toBeVisible();
    await expect(page.locator('[data-widget="recent_memories"]')).toHaveCount(
      0,
    );

    // Reload preserves order & hidden widget
    await page.reload();
    await expect(page.locator('[data-widget="recent_memories"]')).toHaveCount(
      0,
    );
    const firstWidget = await page
      .locator(".home-widget-list > article")
      .first()
      .getAttribute("data-widget");
    expect(firstWidget).toBe("upcoming_events");

    // 3. Partner B sees default layout, NO private A event, NO secret moment, NO ungranted anniversary
    const ctxB = await browser.newContext();
    await ctxB.addCookies([
      {
        name: "ourspace_session",
        value: `${sessB}:${tokB}`,
        url: "http://127.0.0.1:3102",
        httpOnly: true,
        sameSite: "Strict",
      },
    ]);
    const pageB = await ctxB.newPage();
    await pageB.goto("/");
    await expect(pageB.getByText("Buổi hẹn chung")).toBeVisible();
    await expect(pageB.getByText("Nhật ký chung Home")).toBeVisible();
    await expect(pageB.getByText("Sự kiện riêng A")).toHaveCount(0);
    await expect(pageB.getByText("Bí mật tuyệt đối")).toHaveCount(0);
    await expect(pageB.getByText("Ngày 29/02")).toHaveCount(0);
    expect(
      await pageB
        .locator(".home-widget-list > article")
        .first()
        .getAttribute("data-widget"),
    ).toBe("couple_summary");

    // Revoke diary grant -> disappears immediately on reload
    await owner.query(
      "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1",
      [grantDiary],
    );
    await pageB.reload();
    await expect(pageB.getByText("Nhật ký chung Home")).toHaveCount(0);

    // Grant anniversary to B -> shows live date cleanly on Couple Profile without raw ID leak
    await owner.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [grantAnniv, anniv, a, b, space],
    );
    await pageB.goto("/account/couple");
    await expect(pageB.getByText("Ngày 29/02")).toBeVisible();
    await expect(pageB.getByText("2024-02-29")).toBeVisible();

    await ctxB.close();
  } finally {
    await owner.query("ROLLBACK").catch(() => {});
    await owner.end();
  }
});
