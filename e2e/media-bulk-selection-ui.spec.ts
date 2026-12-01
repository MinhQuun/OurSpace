import { test, expect } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("Gallery multi-select favorites report partial failures and retry only failed media", async ({
  page,
  context,
}) => {
  test.setTimeout(60_000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: "ourspace",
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
    await db.query("INSERT INTO m10.accounts(id,state) VALUES ($1,'active')", [
      user,
    ]);
    await db.query(
      "INSERT INTO m10.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [session, user, hash],
    );
    for (const suffix of ["first", "second"]) {
      const mediaId = (
        await db.query(
          "SELECT app_internal.register_media($1,gen_random_uuid(),$2,'image/png','media',gen_random_uuid(),3,repeat('a',64)) AS id",
          [hash, `Bulk fixture ${marker} ${suffix}`],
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
    await expect(cards).toHaveCount(2);
    await page.getByRole("button", { name: "Chọn nhiều", exact: true }).click();
    await page
      .getByRole("button", { name: "Chọn tất cả media đã tải", exact: true })
      .click();
    await expect(page.getByRole("status").filter({ hasText: "Đã chọn 2 ảnh/video" })).toBeVisible();

    let failOnce = true;
    await page.route(`**/api/media/detail/${mediaIds[0]}`, async (route) => {
      if (route.request().method() === "PATCH" && failOnce) {
        failOnce = false;
        await route.fulfill({
          status: 503,
          contentType: "application/json",
          body: JSON.stringify({ error: "unavailable" }),
        });
        return;
      }
      await route.continue();
    });

    await page
      .getByRole("button", { name: "Yêu thích đã chọn", exact: true })
      .click();
    await expect(page.getByRole("status").filter({ hasText: "Đã cập nhật 1 media; 1 media chưa cập nhật" })).toBeVisible();
    await expect(page.getByRole("status").filter({ hasText: "Đã chọn 1 ảnh/video" })).toBeVisible();
    const partial = await db.query(
      "SELECT id,(f.favorited IS TRUE) AS favorited FROM m02.media m LEFT JOIN m02.media_favorites f ON f.media_id=m.id AND f.account_id=$2 WHERE m.id=ANY($1::uuid[])",
      [mediaIds, user],
    );
    expect(partial.rows.filter((row) => row.favorited)).toHaveLength(1);
    expect(partial.rows.filter((row) => !row.favorited)).toHaveLength(1);

    await page
      .getByRole("button", { name: "Yêu thích đã chọn", exact: true })
      .click();
    await expect(page.getByRole("status").filter({ hasText: "Đã cập nhật yêu thích cho 1 media." })).toBeVisible();
    await expect(page.getByRole("button", { name: "Chọn nhiều", exact: true })).toBeVisible();
    const completed = await db.query(
      "SELECT count(*)::integer AS total FROM m02.media_favorites WHERE account_id=$1 AND media_id=ANY($2::uuid[]) AND favorited",
      [user, mediaIds],
    );
    expect(completed.rows[0].total).toBe(2);
  } finally {
    await db.query(
      "UPDATE m10.sessions SET revoked_at=clock_timestamp() WHERE id=$1",
      [session],
    );
    await db.end();
  }
});
