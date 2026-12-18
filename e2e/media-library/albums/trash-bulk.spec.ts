import { test, expect } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("Gallery trashes all pages and retries only a stale media command", async ({
  page,
  context,
}) => {
  test.setTimeout(60_000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const user = randomUUID();
  const session = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const hash = createHash("sha256").update(token).digest("hex");
  const marker = randomUUID();
  const mediaIds: string[] = [];
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [
      user,
    ]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [session, user, hash],
    );
    for (let i = 0; i < 51; i++) {
      const mediaId = (
        await db.query(
          "SELECT app_internal.register_media($1,gen_random_uuid(),$2,'image/png','media',gen_random_uuid(),3,repeat('a',64)) AS id",
          [hash, `Trash gallery ${marker} ${i}`],
        )
      ).rows[0].id as string;
      mediaIds.push(mediaId);
    }
    await context.addCookies([
      {
        name: "ourspace_session",
        value: session + ":" + token,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    await page.goto("/media");
    const gallery = page.locator('section[aria-label="Thư viện media"]');
    const cards = gallery.locator("li");
    await expect(cards).toHaveCount(50, { timeout: 15_000 });
    await page.getByRole("button", { name: "Chọn nhiều", exact: true }).click();
    await page.getByRole("button", { name: "Chọn toàn bộ kết quả" }).click();
    await expect(
      page.getByRole("status").filter({ hasText: "Đã chọn 51 ảnh/video" }),
    ).toBeVisible({ timeout: 20_000 });
    await page.getByLabel("Xác nhận chuyển media vào Thùng rác").check();

    let injectStaleVersion = true;
    let staleMediaId = "";
    const trashCommandIds = new Map<string, string[]>();
    await page.route("**/api/media/trash", async (route) => {
      if (route.request().method() === "POST") {
        const body = JSON.parse(route.request().postData() ?? "{}") as {
          items: Array<{ commandId: string; mediaId: string; version: string }>;
        };
        for (const item of body.items) {
          trashCommandIds.set(item.mediaId, [
            ...(trashCommandIds.get(item.mediaId) ?? []),
            item.commandId,
          ]);
        }
        if (injectStaleVersion) {
          injectStaleVersion = false;
          staleMediaId = body.items[0].mediaId;
          body.items[0].version = "999";
          await route.continue({ postData: JSON.stringify(body) });
          return;
        }
      }
      await route.continue();
    });

    await page
      .getByRole("button", { name: "Chuyển media đã chọn vào Thùng rác" })
      .click();
    await expect(
      page
        .getByRole("status")
        .filter({ hasText: "Đã chuyển 50 media vào Thùng rác; 1 media chưa chuyển" }),
    ).toBeVisible({ timeout: 15_000 });
    const partial = await db.query(
      "SELECT count(*)::integer AS trashed FROM account_platform.resources WHERE id=ANY($1::uuid[]) AND deleted_at IS NOT NULL",
      [mediaIds],
    );
    expect(partial.rows[0].trashed).toBe(50);
    await expect(cards).toHaveCount(1);

    await page.getByLabel("Xác nhận chuyển media vào Thùng rác").check();
    await page
      .getByRole("button", {
        name: "Chuyển media đã chọn vào Thùng rác",
      })
      .click();
    await expect(
      page
        .getByRole("status")
        .filter({ hasText: "Đã chuyển 1 media vào Thùng rác." }),
    ).toBeVisible({ timeout: 15_000 });
    expect(staleMediaId).toBeTruthy();
    const staleCommands = trashCommandIds.get(staleMediaId) ?? [];
    expect(staleCommands).toHaveLength(2);
    expect(staleCommands[0]).not.toBe(staleCommands[1]);
    const complete = await db.query(
      "SELECT count(*)::integer AS trashed FROM account_platform.resources WHERE id=ANY($1::uuid[]) AND deleted_at IS NOT NULL",
      [mediaIds],
    );
    expect(complete.rows[0].trashed).toBe(51);
    const entries = await db.query(
      "SELECT count(*)::integer AS total FROM account_platform.trashed_items WHERE source_module='M02' AND source_type='media' AND source_id=ANY($1::uuid[]) AND state='trashed'",
      [mediaIds],
    );
    expect(entries.rows[0].total).toBe(51);
    await expect(cards).toHaveCount(0);

    await page.goto("/account/trash");
    const trashedMedia = page
      .locator("li")
      .filter({ hasText: `Trash gallery ${marker} 0` });
    await expect(trashedMedia).toBeVisible();
    await expect(trashedMedia.getByText("Thư viện phương tiện")).toBeVisible();
    await trashedMedia.getByRole("button", { name: "Khôi phục" }).click();
    await expect(
      page.getByRole("status").filter({ hasText: "Đã khôi phục nội dung." }),
    ).toBeVisible();
    const restored = await db.query(
      "SELECT deleted_at FROM account_platform.resources WHERE id=$1",
      [mediaIds[0]],
    );
    expect(restored.rows[0].deleted_at).toBeNull();
  } finally {
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=$1",
      [user],
    );
    await db.end();
  }
});
