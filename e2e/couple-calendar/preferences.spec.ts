import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("M05 calendar display preferences persist per account on each device", async ({ page, context }) => {
  const db = new Pool({
    host: "127.0.0.1", port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1,
  });
  const account = randomUUID(), session = randomUUID(), token = randomBytes(32).toString("base64url");
  const hash = createHash("sha256").update(token).digest("hex");
  const origin = "http://127.0.0.1:3103";
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [account]);
    await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [session,account,hash]);
    await context.addCookies([{name:"ourspace_session",value:`${session}:${token}`,url:origin,httpOnly:true,sameSite:"Lax"}]);
    await page.goto("/calendar/settings");
    await expect(page.getByRole("heading",{name:"Cài đặt lịch cá nhân"})).toBeVisible();
    await page.getByLabel("Tuần bắt đầu").selectOption("sunday");
    await page.getByLabel("Chế độ xem mặc định").selectOption("agenda");
    await page.getByLabel("Hiện Lịch chung").uncheck();
    await page.getByLabel("Hiện bộ đếm ngày kỷ niệm").uncheck();
    await page.getByLabel("Trước 1 giờ").check();
    const saveResponse = page.waitForResponse((response) => response.url().endsWith("/api/calendar/preferences") && response.request().method() === "PATCH");
    await page.getByRole("button",{name:"Lưu cài đặt"}).click();
    const saved = await saveResponse;
    if (!saved.ok()) throw new Error(`preferences PATCH ${saved.status()}`);
    await expect(page.getByText("Đã lưu cài đặt lịch trên tài khoản của bạn.")).toBeVisible();
    const stored = await (await page.request.get(origin+"/api/calendar/preferences")).json();
    expect(stored).toMatchObject({week_start:"sunday",default_view:"agenda",show_shared:false,show_counter:false,default_reminder_offsets:[60]});
    await page.reload();
    await expect(page.getByLabel("Tuần bắt đầu")).toHaveValue("sunday");
    const event = await db.query<{id:string}>(
      "SELECT app_internal.register_calendar_event($1,$2,'Personal reminder default','personal',NULL,'confirmed',true,(current_date+1)::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS id",
      [hash,randomUUID()],
    );
    await page.goto("/calendar/events/"+event.rows[0].id);
    await page.getByRole("button",{name:"Nhắc tôi"}).click();
    await expect(page.getByRole("button",{name:"Trước 1 giờ"})).toHaveAttribute("aria-pressed","true");
    expect((await db.query("SELECT count(*) FROM couple_calendar.event_reminder_configs WHERE event_id=$1",[event.rows[0].id])).rows[0].count).toBe("0");
    await page.getByRole("button",{name:"Lưu lời nhắc"}).click();
    await expect(page.getByText("Đã lưu lời nhắc của bạn.")).toBeVisible();
    await page.getByRole("button",{name:"Trước 1 giờ"}).click();
    await page.getByRole("button",{name:"Lưu lời nhắc"}).click();
    await expect(page.getByText("Đã tắt lời nhắc.")).toBeVisible();
    await page.getByRole("button",{name:"Tải lại lời nhắc"}).click();
    await expect(page.getByRole("button",{name:"Trước 1 giờ"})).toHaveAttribute("aria-pressed","false");
    await page.goto("/calendar");
    await expect(page).toHaveURL(/\/calendar\/agenda$/);
    await expect(page.getByRole("heading",{name:"Lịch"})).toBeVisible();
  } finally {
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1",[session]);
    await db.end();
  }
});
