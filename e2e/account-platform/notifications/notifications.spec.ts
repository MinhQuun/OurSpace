import { test, expect } from "@playwright/test";
import { randomUUID, randomBytes, createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("Notification Center enforces live ACL on open/read_all, protects essential security alerts, and isolates Quiet Hours", async ({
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
    space = randomUUID(),
    diary = randomUUID(),
    grantDiary = randomUUID(),
    nDiary = randomUUID(),
    nSec = randomUUID();

  try {
    await owner.query("BEGIN");
    await owner.query(
      "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')",
      [a, b],
    );
    await owner.query(
      "INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Notif A'),($2,'Notif B')",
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
      "INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES ($1,'M01','diary_entry',$2,'standard')",
      [diary, a],
    );
    await owner.query(
      "INSERT INTO photobooks.diary_entries(id,owner_id,event_date,title,body,status,published_at) VALUES ($1,$2,current_date,'Shared Diary','ok','published',clock_timestamp())",
      [diary, a],
    );
    await owner.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [grantDiary, diary, a, b, space],
    );
    await owner.query(
      `INSERT INTO account_platform.notifications(id,recipient_id,space_id,notification_type,source_module,source_id,title_key,link_href,is_essential,dedup_key)
       VALUES ($1,$3,$4,'space','M01',$5,'Nhật ký mới','/diary',false,$6),
              ($2,$3,NULL,'security','M10',NULL,'security.password_changed','/account/security-activity',true,$7)`,
      [nDiary, nSec, b, space, diary, `e2e:d:${nDiary}`, `e2e:s:${nSec}`],
    );
    await owner.query("COMMIT");

    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${sessB}:${tokB}`,
        url: "http://127.0.0.1:3102",
        httpOnly: true,
        sameSite: "Strict",
      },
    ]);
    await page.goto("/account/notifications");
    await expect(page.getByText("Nhật ký mới")).toBeVisible();
    await expect(
      page.getByText("Cảnh báo bảo mật: Mật khẩu đã thay đổi"),
    ).toBeVisible();
    await expect(page.getByText("Bảo mật thiết yếu")).toBeVisible();

    // Revoke diary grant while B still has stale inbox loaded, then click "Mở"
    await owner.query(
      "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1",
      [grantDiary],
    );
    const diaryRow = page.locator("li", { hasText: "Nhật ký mới" });
    await diaryRow.getByRole("button", { name: "Mở" }).click();
    await expect(
      page.getByText(
        "Nội dung liên quan không còn khả dụng hoặc bạn đã bị thu hồi quyền.",
      ),
    ).toBeVisible();
    await expect(page.getByText("Nhật ký mới")).toHaveCount(0);

    // Preferences tab: security checkbox is locked checked/disabled, Quiet Hours saves for B only
    await page.getByRole("button", { name: "Tùy chọn và Quiet Hours" }).click();
    const secCheckbox = page.getByRole("checkbox", { name: /Bảo mật/ });
    await expect(secCheckbox).toBeChecked();
    await expect(secCheckbox).toBeDisabled();
    await page.getByLabel("Bật Quiet Hours").selectOption("on");
    await page.getByRole("button", { name: "Lưu tùy chọn" }).click();
    await expect(page.getByText("Đã lưu cài đặt thông báo.")).toBeVisible();

    // A's Quiet Hours stays OFF
    const ctxA = await browser.newContext();
    await ctxA.addCookies([
      {
        name: "ourspace_session",
        value: `${sessA}:${tokA}`,
        url: "http://127.0.0.1:3102",
        httpOnly: true,
        sameSite: "Strict",
      },
    ]);
    const pageA = await ctxA.newPage();
    await pageA.goto("/account/notifications");
    await pageA.getByRole("button", { name: "Tùy chọn và Quiet Hours" }).click();
    await expect(pageA.getByLabel("Bật Quiet Hours")).toHaveValue("off");
    await ctxA.close();
  } finally {
    await owner.query("ROLLBACK").catch(() => {});
    await owner.end();
  }
});
